import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:rosteriq/worker/cookies.dart';
import 'package:rosteriq/worker/fantrax.dart';

void main() {
  final now = DateTime.utc(2026, 10, 27, 12);

  test('applyFantraxRosters stores my team as My Team and stamps the sync', () {
    final l = applyFantraxRosters(
      {'myName': 'Shaide', 'teams': []},
      [
        (team: 'Shaide', names: ['Tyrese Maxey']),
        (team: 'Lior', names: ['Jaren Jackson']),
      ],
      [(id: '1', name: 'Tyrese Maxey'), (id: '2', name: 'Jaren Jackson Jr.')],
      now,
    );
    expect([for (final t in l['teams']) '${t['name']}: ${t['playerIds']}'], ['My Team: [1]', 'Lior: [2]']);
    expect(l['fantraxSyncedAt'], now.toIso8601String());
  });

  test('parseFantraxLiveScoring reads week totals (real week-2 response, Monday = screenshots)', () {
    final data = jsonDecode(File('test/fixtures/fantrax_live_week2.json').readAsStringSync()) as Map<String, dynamic>;
    final pairs = parseFantraxLiveScoring(data);
    expect(pairs, hasLength(6));
    final shaide = pairs.expand((p) => p).firstWhere((s) => s.name == 'Shaide');
    expect(shaide.stats, {
      'fgPct': 0.45, 'threePM': 12, 'ftPct': 0.7931, 'pts': 125, 'reb': 54, 'ast': 27, 'stl': 9, 'blk': 8, 'to': 17, //
    });
    expect(pairs.firstWhere((p) => p.any((s) => s.name == 'Shaide')).map((s) => s.name), ['nivoscohen', 'Shaide']);
    expect(parseFantraxLiveScoring(data, isFinal: true).first.first.stats['remaining'], 0);
  });

  test('isFantraxLoggedOut spots the not-logged-in answer', () {
    expect(isFantraxLoggedOut({'pageError': {'code': 'WARNING_NOT_LOGGED_IN'}}), isTrue);
    expect(isFantraxLoggedOut({'responses': []}), isFalse);
  });

  test('cookies round-trip through AES-GCM and never store the plain text', () async {
    final key = base64.encode(List.generate(32, (i) => i));
    final sealed = await encryptCookie('JSESSIONID=abc; FX_RM=xyz', key);
    expect(sealed, isNot(contains('JSESSIONID')));
    expect(await decryptCookie(sealed, key), 'JSESSIONID=abc; FX_RM=xyz');
    expect(cookieState(null), 'missing');
    expect(cookieState(cookieEntry(sealed, now)), 'ok');
    expect(cookieState({...cookieEntry(sealed, now), 'expiredAt': now.toIso8601String()}), 'expired');
  });

  final live = {
    'dates': [
      {'object2': 'Tue Oct 20', 'object1': '2026-10-20'},
      {'object2': 'Wed Oct 21', 'object1': '2026-10-21'},
    ],
    'periods': [
      {'object2': '1 (Oct 20 - Oct 25)', 'object1': 1},
      {'object2': '8 (Dec 14 - Dec 20)', 'object1': 8},
      {'object2': '7 (Nov 30 - Dec 13)', 'object1': 7},
      {'object2': '9 (Dec 21 - Dec 27)', 'object1': 9},
      {'object2': '10 (Dec 28 - Jan 3)', 'object1': 10},
    ],
    'displayedSelections': {'period': 1, 'date': '2026-10-20'},
  };

  test('parseFantraxCalendar: week dates from the labels, the year rolling over in January', () {
    final cal = parseFantraxCalendar(live, DateTime(2026, 12, 16));
    expect(cal.seasonStart, DateTime.utc(2026, 10, 20));
    expect(cal.current, 8);
    expect(cal.weeks.map((w) => w.week), [1, 7, 8, 9, 10]);
    expect(fantraxWeekEnds(cal), ['2026-10-25', '2026-12-13', '2026-12-20', '2026-12-27', '2027-01-03']);
    expect(parseFantraxCalendar(live, DateTime(2027, 6)).current, 1); // off-season: the week Fantrax shows
  });

  test('fantraxWeeksToSync: last week while it is recent, the current week, the next from the day before', () {
    final cal = parseFantraxCalendar(live, DateTime(2026, 12, 16));
    expect(fantraxWeeksToSync(cal, DateTime(2026, 12, 16)), [(week: 7, isFinal: true), (week: 8, isFinal: false)]);
    expect(fantraxWeeksToSync(cal, DateTime(2026, 12, 20)), [(week: 7, isFinal: true), (week: 8, isFinal: false), (week: 9, isFinal: false)]);
    expect(fantraxWeeksToSync(cal, DateTime(2026, 12, 22)), [(week: 8, isFinal: false)]); // week 7 ended 9 days ago
  });

  test('fantraxLineupDays: the week\'s past days, numbered from the season\'s first day', () {
    final cal = parseFantraxCalendar(live, DateTime(2026, 12, 16));
    expect(fantraxLineupDays(cal, 8, DateTime(2026, 12, 16)), {56: '20261214', 57: '20261215'});
    expect(fantraxLineupDays(cal, 8, DateTime(2026, 12, 14)), isEmpty);
    expect(fantraxLineupDays(cal, 10, DateTime(2027, 1, 2)).values, ['20261228', '20261229', '20261230', '20261231', '20270101']);
    expect(fantraxLineupDays(cal, 99, DateTime(2026, 12, 16)), isEmpty);
  });

  test('parseFantraxRosterInfo: active is ACT, bench BN, injured reserve IL', () {
    final rows = parseFantraxRosterInfo({
      'tables': [
        {
          'rows': [
            {'scorer': {'name': 'Trae Young'}, 'statusId': '1'},
            {'scorer': {'name': 'Buddy Hield'}, 'statusId': '2'},
            {'scorer': {'name': "De'Aaron Fox"}, 'statusId': '3'},
            {'statusId': '1'}, // an empty slot
          ],
        },
      ],
    });
    expect(rows, [
      {'name': 'Trae Young', 'slot': 'ACT', 'min': null},
      {'name': 'Buddy Hield', 'slot': 'BN', 'min': null},
      {'name': "De'Aaron Fox", 'slot': 'IL', 'min': null},
    ]);
  });
}
