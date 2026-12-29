// Fantrax sync (GitHub Actions, on request): calendar, rosters, daily lineups and live scoring, all from
// the logged-in API with the cookie sent to the bot. A cookie that stopped working is flagged and
// alerted once.
//
//   dart run bin/fantrax_sync.dart [snapshot.json] [--dump <dir>]
//
// Env: COOKIE_KEY (decrypts the stored cookie), TELEGRAM_TOKEN, TELEGRAM_CHAT_ID.
// --dump writes the raw live-scoring response there (for building/refreshing test fixtures).
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:rosteriq/models/player.dart';
import 'package:rosteriq/worker/cookies.dart';
import 'package:rosteriq/worker/fantrax.dart';
import 'package:rosteriq/worker/espn.dart' show normalizeName;
import 'package:rosteriq/worker/league_bot.dart';
import 'package:rosteriq/worker/telegram.dart';
import 'package:rosteriq/worker/yahoo.dart' show mergeLineups;

Future<void> main(List<String> args) async {
  final di = args.indexOf('--dump');
  final dumpDir = di >= 0 ? args[di + 1] : null;
  final rest = [...args]..removeRange(di >= 0 ? di : 0, di >= 0 ? di + 2 : 0);
  final file = File(rest.isEmpty ? 'state/snapshot.json' : rest.first);
  final snap = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
  final env = Platform.environment;
  final now = DateTime.now().toUtc();

  // Same name -> id pool as bin/set_team.dart: snapshot players, injured players, bundled players.
  final players = [
    for (final p in (snap['players'] as List).cast<Map<String, dynamic>>()) (name: p['name'] as String, id: p['id'] as String),
    for (final i in (snap['injuries'] as List).cast<Map<String, dynamic>>()) (name: i['name'] as String, id: i['playerId'] as String),
    for (final p in (jsonDecode(File('assets/data/players.json').readAsStringSync()) as List)
        .map((j) => Player.fromJson(j as Map<String, dynamic>)))
      (name: p.name, id: p.id),
  ];

  final alerts = <String>[];
  final leagues = [snap['league'] as Map<String, dynamic>, ...((snap['leagues'] as List?) ?? const []).cast<Map<String, dynamic>>()];
  for (final (i, l) in leagues.indexed) {
    final id = l['fantraxLeagueId'] as String?;
    if (id == null) continue;
    var league = l;
    final entry = league['fantraxCookie'] as Map<String, dynamic>?;
    final key = env['COOKIE_KEY'];
    if (entry == null || entry['expiredAt'] != null || key == null || key.isEmpty) {
      stderr.writeln('${league['name']}: no working Fantrax cookie, nothing synced (Fantrax needs a login for everything now)');
      continue;
    }
    try {
      final cookie = await decryptCookie(entry['sealed'] as String, key);
      Future<void> pause() => Future<void>.delayed(Duration(milliseconds: 800 + Random().nextInt(1200)));
      final us = now.subtract(const Duration(hours: 5)); // games are dated by US (Eastern) day
      final today = DateTime(us.year, us.month, us.day);
      // Any week's live scoring carries the calendar; week 1 always exists.
      final cal = parseFantraxCalendar(await fetchFantraxLiveScoring(id, cookie, 1), today);
      final current = await fetchFantraxLiveScoring(id, cookie, cal.current);
      league = {...league, 'weekEnds': fantraxWeekEnds(cal)};
      // Real teams only: the list also has the *Bye* (-1) and *TBD* (-2) placeholders.
      final teamNames = {
        for (final t in (current['fantasyTeams'] as List))
          if (!(t['id'] as String).startsWith('-')) t['id'] as String: t['name'] as String,
      };
      final myName = normalizeName(league['myName'] as String? ?? '');
      final myId = teamNames.entries.where((e) => normalizeName(e.value) == myName).firstOrNull?.key;

      // Today's rosters, one call per team.
      final rosters = <({String team, List<String> names})>[];
      for (final MapEntry(key: teamId, value: name) in teamNames.entries) {
        await pause();
        final rows = parseFantraxRosterInfo(await fetchFantraxRosterInfo(id, cookie, teamId));
        rosters.add((team: name, names: [for (final r in rows) r['name'] as String]));
      }
      league = applyFantraxRosters(league, rosters, players, now);
      stdout.writeln('${league['name']}: ${rosters.length} rosters');

      // Week totals, plus who was active vs. on the bench each past day for me and my opponent, so
      // bench games don't count as played. Days of a finished week are fetched once.
      final stored = (league['lineups'] as Map<String, dynamic>?) ?? const {};
      final fresh = <String, Map<String, dynamic>>{};
      var lineupDays = 0;
      for (final (:week, :isFinal) in fantraxWeeksToSync(cal, today)) {
        final live = week == cal.current ? current : await fetchFantraxLiveScoring(id, cookie, week);
        if (dumpDir != null) File('$dumpDir/fantrax_live_$week.json').writeAsStringSync(jsonEncode(live));
        var matchups = [...((league['matchups'] as List?) ?? const []).cast<Map<String, dynamic>>()];
        final pairs = parseFantraxLiveScoring(live, isFinal: isFinal);
        for (final sides in pairs) {
          matchups = upsertMatchup(matchups, matchupEntry(sides, week, now));
        }
        league = {...league, 'matchups': matchups};
        stdout.writeln('${league['name']}: week $week${isFinal ? ' (final)' : ''}, ${pairs.length} matchups');

        final pair = (live['matchups'] as List).cast<String>().map((m) => m.split('_')).where((p) => p.contains(myId)).firstOrNull;
        if (dumpDir != null && myId != null) {
          await pause();
          File('$dumpDir/fantrax_roster_$myId.json').writeAsStringSync(jsonEncode(await fetchFantraxRosterInfo(id, cookie, myId)));
        }
        for (final teamId in pair ?? const <String>[]) {
          final name = teamNames[teamId] ?? teamId;
          for (final MapEntry(key: period, value: ymd) in fantraxLineupDays(cal, week, today).entries) {
            if (isFinal && (stored[name] as Map?)?[ymd] != null) continue;
            await pause();
            (fresh[name] ??= {})[ymd] = parseFantraxRosterInfo(await fetchFantraxRosterInfo(id, cookie, teamId, period: period));
            lineupDays++;
          }
        }
      }
      league = {...league, 'lineups': mergeLineups(league['lineups'] as Map<String, dynamic>?, fresh, players, now)};
      stdout.writeln('${league['name']}: $lineupDays team-days of lineups');
    } on FantraxLoggedOut {
      league = {...league, 'fantraxCookie': {...entry, 'expiredAt': now.toIso8601String()}};
      alerts.add('⚠️ ${league['name']}: the Fantrax cookie expired, so Fantrax stopped syncing '
          '(rosters and matchups).\n\n$fantraxCookieHowTo');
    } catch (e) {
      stderr.writeln('${league['name']}: Fantrax sync failed: $e');
    }

    if (i == 0) {
      snap['league'] = league;
    } else {
      (snap['leagues'] as List)[i - 1] = league;
    }
  }

  file.writeAsStringSync(jsonEncode(snap));
  for (final a in alerts) {
    stdout.writeln(a);
  }
  await sendTelegram(alerts, token: env['TELEGRAM_TOKEN'], chatId: env['TELEGRAM_CHAT_ID']);
}
