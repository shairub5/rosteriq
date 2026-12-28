import 'package:flutter_test/flutter_test.dart';
import 'package:rosteriq/worker/alerts.dart';
import 'package:rosteriq/worker/espn.dart';
import 'package:rosteriq/worker/watch.dart';

InjuryEntry _inj(String status, {String? back, String? news, String? at}) => InjuryEntry(
      playerId: '7',
      name: 'Myles Turner',
      team: 'MIL',
      position: 'C',
      status: status,
      detail: 'Knee Sprain',
      returnDate: back,
      news: news,
      newsAt: at,
    );

void main() {
  final leagues = <LeagueView>[
    (name: 'Jerusalem', ownerOf: (n) => null, hasRosters: true),
    (name: 'Fantrax', ownerOf: (n) => n == 'Myles Turner' ? 'Lior' : null, hasRosters: true),
  ];
  const watched = {'7': 'Myles Turner'};
  List<WatchAlert> run(Map<String, InjuryEntry?> prev, Map<String, InjuryEntry> now) =>
      watchAlerts(prev: prev, now: now, watched: watched, leagues: leagues);

  group('watchAlerts', () {
    final base = _inj('Out', back: '2027-01-12', news: 'Re-evaluated in six weeks.', at: '2026-11-30T19:18Z');

    test('nothing new, nothing sent', () {
      expect(run({'7': base}, {'7': base}), isEmpty);
    });

    test('a just-watched player is only recorded', () {
      expect(run({}, {'7': base}), isEmpty);
    });

    test('a new blurb alerts even with the same status; return words make it loud', () {
      final quiet = run({'7': base}, {'7': _inj('Out', back: '2027-01-12', news: 'Still in a brace.', at: '2026-12-20T10:00Z')});
      expect(quiet.single.loud, isFalse);
      expect(quiet.single.text, contains('📰 Still in a brace.'));
      final loud = run({'7': base}, {'7': _inj('Out', back: '2027-01-12', news: 'Turner practiced Monday.', at: '2026-12-29T10:00Z')});
      expect(loud.single.loud, isTrue);
      expect(loud.single.text, startsWith('🔥 Myles Turner'));
    });

    test('an earlier return date is loud and shows the old one', () {
      final a = run({'7': base}, {'7': _inj('Out', back: '2027-01-05', news: base.news, at: base.newsAt)}).single;
      expect(a.loud, isTrue);
      expect(a.text, contains('est. return 2027-01-05 (was 2027-01-12)'));
    });

    test('Out -> Day-To-Day and off the report are loud; owners per league', () {
      final a = run({'7': base}, {'7': _inj('Day-To-Day', back: '2027-01-12', news: base.news, at: base.newsAt)}).single;
      expect(a.loud, isTrue);
      expect(a.text, contains('Out → Day-To-Day'));
      expect(a.text, contains('🏀 Jerusalem: free agent'));
      expect(a.text, contains('🏀 Fantrax: Lior'));
      final back = run({'7': base}, {}).single;
      expect(back.loud, isTrue);
      expect(back.text, contains('✅ BACK: Myles Turner'));
    });
  });

  test('stashCandidates: out, valuable, and free in at least one league', () {
    final inj = {
      '7': _inj('Out'),
      '8': InjuryEntry(playerId: '8', name: 'Owned Star', team: 'X', position: 'G', status: 'Out', detail: ''),
      '9': InjuryEntry(playerId: '9', name: 'Bench Guy', team: 'X', position: 'G', status: 'Out', detail: ''),
    };
    final owned = <LeagueView>[(name: 'L', ownerOf: (n) => n == 'Owned Star' ? 'Team' : null, hasRosters: true)];
    expect(stashCandidates(inj, {'7': 4.5, '8': 9.0, '9': 0.5}, owned), {'7'});
  });

  test('resolvePlayer: full name, surname, injured wins a tie, ambiguity lists options', () {
    final players = [(id: '7', name: 'Myles Turner'), (id: '8', name: 'Evan Turner'), (id: '9', name: 'Jimmy Butler III')];
    expect(resolvePlayer('Myles Turner', players).player?.id, '7');
    expect(resolvePlayer('butler', players).player?.id, '9');
    expect(resolvePlayer('Turner', players, injuredIds: {'7'}).player?.id, '7');
    final r = resolvePlayer('Turner', players);
    expect(r.player, isNull);
    expect(r.options, containsAll(['Myles Turner', 'Evan Turner']));
  });

  test('parseInjuries keeps the latest blurb and when it was posted', () {
    final i = parseInjuries({
      'injuries': [
        {
          'injuries': [
            {
              'status': 'Out',
              'shortComment': 'Butler could be cleared for practice soon.',
              'date': '2026-12-11T01:02Z',
              'athlete': {
                'displayName': 'Jimmy Butler III',
                'links': [{'href': 'https://www.espn.com/nba/player/_/id/6430/jimmy-butler-iii'}],
                'team': {'abbreviation': 'GS'},
                'position': {'abbreviation': 'F'},
              },
              'details': {'type': 'Knee', 'detail': 'Surgery', 'returnDate': '2027-01-15'},
            },
          ],
        },
      ],
    }).single;
    expect(i.news, 'Butler could be cleared for practice soon.');
    expect(i.newsAt, '2026-12-11T01:02Z');
    expect(InjuryEntry.fromJson(i.toJson()).news, i.news);
  });
}
