import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:rosteriq/worker/cookies.dart';
import 'package:rosteriq/worker/fantrax.dart';

void main() {
  final now = DateTime.utc(2026, 10, 27, 12);

  test('parseFantraxRosters flips "Last, First" and skips unknown ids', () {
    final r = parseFantraxRosters({
      'rosters': {
        't1': {
          'teamName': 'Shaide',
          'rosterItems': [
            {'id': 'a'},
            {'id': 'zz'},
          ],
        },
      },
    }, {
      'a': {'name': 'Maxey, Tyrese'},
    });
    expect(r.single.team, 'Shaide');
    expect(r.single.names, ['Tyrese Maxey']);
  });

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

  test('currentScoringPeriod reads Fantrax offsets without a colon', () {
    final info = {
      'scoringPeriods': [
        {'number': 1, 'startDate': '2026-10-20T15:00:00.0-0400', 'endDate': '2026-10-26T18:59:59.0-0400'},
        {'number': 2, 'startDate': '2026-10-26T19:00:00.0-0400', 'endDate': '2026-11-02T18:59:59.0-0500'},
      ],
    };
    expect(currentScoringPeriod(info, DateTime.utc(2026, 10, 26, 22)), 1); // 18:00 ET Mon
    expect(currentScoringPeriod(info, DateTime.utc(2026, 10, 27)), 2);
    expect(currentScoringPeriod(info, DateTime.utc(2026, 12)), isNull);
  });

  test('fantraxWeekEnds: last day is the day before each period ends, long weeks included', () {
    final info = {
      'scoringPeriods': [
        {'number': 7, 'startDate': '2026-11-30T19:00:00.0-0500', 'endDate': '2026-12-14T18:59:59.0-0500'},
        {'number': 1, 'startDate': '2026-10-20T15:00:00.0-0400', 'endDate': '2026-10-26T18:59:59.0-0400'},
      ],
    };
    expect(fantraxWeekEnds(info), ['2026-10-25', '2026-12-13']);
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

  test('justEndedScoringPeriod: only within a week of the week ending', () {
    final info = {
      'scoringPeriods': [
        {'number': 1, 'startDate': '2026-10-20T15:00:00.0-0400', 'endDate': '2026-10-26T18:59:59.0-0400'},
      ],
    };
    expect(justEndedScoringPeriod(info, DateTime.utc(2026, 10, 26, 22)), isNull);
    expect(justEndedScoringPeriod(info, DateTime.utc(2026, 10, 27, 5)), 1);
    expect(justEndedScoringPeriod(info, DateTime.utc(2026, 11, 1, 5)), 1);
    expect(justEndedScoringPeriod(info, DateTime.utc(2026, 11, 3, 5)), isNull);
  });

  test('upcomingScoringPeriod: the next week, within a day of its start', () {
    final info = {
      'scoringPeriods': [
        {'number': 4, 'startDate': '2026-11-09T19:00:00.0-0500', 'endDate': '2026-11-16T18:59:59.0-0500'},
        {'number': 5, 'startDate': '2026-11-16T19:00:00.0-0500', 'endDate': '2026-11-23T18:59:59.0-0500'},
      ],
    };
    expect(upcomingScoringPeriod(info, DateTime.utc(2026, 11, 15, 9)), isNull); // Sunday
    expect(upcomingScoringPeriod(info, DateTime.utc(2026, 11, 16, 9)), 5); // Monday 09:00 UTC
    expect(upcomingScoringPeriod(info, DateTime.utc(2026, 11, 17, 7)), isNull); // week 5 is current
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

  test('parseFantraxLineup: active keeps the position, reserve is BN, injured reserve IL', () {
    final l = parseFantraxLineup({
      'period': 56,
      'rosters': {
        't1': {
          'teamName': 'Shaide',
          'rosterItems': [
            {'id': 'a', 'position': 'SG', 'status': 'ACTIVE'},
            {'id': 'b', 'position': 'G', 'status': 'RESERVE'},
            {'id': 'c', 'position': 'PG', 'status': 'INJURED_RESERVE'},
            {'id': 'zz', 'position': 'C', 'status': 'ACTIVE'},
          ],
        },
      },
    }, {
      'a': {'name': 'Maxey, Tyrese'},
      'b': {'name': 'Hield, Buddy'},
      'c': {'name': "Fox, De'Aaron"},
    });
    expect(l, {
      'Shaide': [
        {'name': 'Tyrese Maxey', 'slot': 'SG', 'min': null},
        {'name': 'Buddy Hield', 'slot': 'BN', 'min': null},
        {'name': "De'Aaron Fox", 'slot': 'IL', 'min': null},
      ],
    });
  });

  test('fantraxLineupDays: the week\'s roster periods that have started, by game date', () {
    final info = {
      'scoringPeriods': [
        {'number': 8, 'startDate': '2026-12-14T19:00:00.0-0500', 'endDate': '2026-12-21T18:59:59.0-0500'},
      ],
      'rosterPeriods': [
        {'number': 55, 'startDate': '2026-12-13T15:30:00.0-0500', 'endDate': '2026-12-14T18:59:59.0-0500'},
        {'number': 56, 'startDate': '2026-12-14T19:00:00.0-0500', 'endDate': '2026-12-15T19:59:59.0-0500'},
        {'number': 57, 'startDate': '2026-12-15T20:00:00.0-0500', 'endDate': '2026-12-16T18:59:59.0-0500'},
      ],
    };
    expect(fantraxLineupDays(info, 8, DateTime.utc(2026, 12, 15, 8)), {56: '20261214'});
    expect(fantraxLineupDays(info, 8, DateTime.utc(2026, 12, 16, 2)), {56: '20261214', 57: '20261215'});
    expect(fantraxLineupDays(info, 9, DateTime.utc(2026, 12, 16)), isEmpty);
  });
}
