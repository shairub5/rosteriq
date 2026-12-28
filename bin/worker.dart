// Scheduled worker (GitHub Actions, every 30 min): pulls ESPN stats + injuries,
// diffs against the previous snapshot, sends Telegram alerts, writes the new
// snapshot for the next run and for the app.
//
//   dart run bin/worker.dart [snapshot.json] [--dry-run]
//
// Env: TELEGRAM_TOKEN, TELEGRAM_CHAT_ID (without them, alerts are only printed),
// LAST_COMMIT_AT (ISO date of main's last commit, for the keep-alive reminder).
import 'dart:convert';
import 'dart:io';

import 'package:rosteriq/engine/ranking_engine.dart';
import 'package:rosteriq/models/league_config.dart';
import 'package:rosteriq/models/player.dart';
import 'package:rosteriq/models/ranking_result.dart';
import 'package:rosteriq/worker/alerts.dart';
import 'package:rosteriq/worker/espn.dart';
import 'package:rosteriq/worker/league_bot.dart';
import 'package:rosteriq/worker/telegram.dart';
import 'package:rosteriq/worker/watch.dart';
import 'package:rosteriq/worker/yahoo.dart';


Future<void> main(List<String> args) async {
  final dryRun = args.contains('--dry-run');
  final snapshotFile = File(args.firstWhere((a) => !a.startsWith('--'), orElse: () => 'state/snapshot.json'));

  final prevJson = snapshotFile.existsSync()
      ? jsonDecode(snapshotFile.readAsStringSync()) as Map<String, dynamic>
      : null;
  final prevInjuries = {
    for (final j in (prevJson?['injuries'] as List? ?? const []))
      (j['playerId'] as String): InjuryEntry.fromJson(j as Map<String, dynamic>),
  };

  final stats = await fetchStats(currentSeason(DateTime.now()));
  final injuries = {for (final i in await fetchInjuries()) i.playerId: i};

  final ranked = _rank(stats.players);
  final totalZById = {for (final r in ranked) r.playerId: r.totalZ};
  final now = DateTime.now().toUtc();
  final prevLeagues = [
    (prevJson?['league'] as Map<String, dynamic>?) ?? <String, dynamic>{},
    ...((prevJson?['leagues'] as List?) ?? const []).cast<Map<String, dynamic>>(),
  ];
  final players = [
    for (final p in stats.players) (name: p.name, id: p.id),
    for (final i in injuries.values) (name: i.name, id: i.playerId),
    // Bundled ids for anyone ESPN lists nowhere (no games, not injured); the app keeps them as-is.
    for (final p in _bundledPlayers()) (name: p.name, id: p.id),
  ];
  // Who owns whom in each league, by name (roster ids are ESPN or bundled ids).
  final nameById = {
    for (final p in _bundledPlayers()) p.id: p.name,
    for (final i in injuries.values) i.playerId: i.name,
    for (final p in stats.players) p.id: p.name,
  };
  final autoWatched = [
    for (final id in stashCandidates(injuries, totalZById, leagueViews(prevLeagues, nameById, isMyTeamName))) injuries[id]!.name,
  ]..sort();
  final synced = dryRun
      ? prevLeagues
      : await syncLeaguesFromTelegram(
          leagues: prevLeagues,
          players: players,
          token: Platform.environment['TELEGRAM_TOKEN'],
          chatId: Platform.environment['TELEGRAM_CHAT_ID'],
          apiKey: Platform.environment['ANTHROPIC_API_KEY'],
          // An unset repo secret arrives as an empty string.
          cookieKey: switch (Platform.environment['COOKIE_KEY']) { '' => null, final k => k },
          now: now,
          injuries: injuries,
          autoWatched: autoWatched,
        );
  // What the Mac last fetched from Yahoo (primary league), when the workflow found one.
  final yahooFile = File('${snapshotFile.parent.path}/yahoo.json');
  final leagues = [
    yahooFile.existsSync()
        ? applyYahooData(synced.first, jsonDecode(yahooFile.readAsStringSync()) as Map<String, dynamic>, players, now)
        : synced.first,
    ...synced.skip(1),
  ];
  // /sync_fantrax from this run: scrape.yml starts fantrax.yml once the snapshot is saved.
  if (leagues.any((l) => l[fantraxSyncRequestedKey] == now.toIso8601String())) {
    File('${snapshotFile.parent.path}/fantrax_requested').createSync(recursive: true);
  }

  final views = leagueViews(leagues, nameById, isMyTeamName);
  // Watched players get every update from bin/injury_watch.dart (5 min), so they're skipped here.
  final watchedIds = {
    for (final w in watchlistOf(leagues.first)) w['id'] as String,
    ...stashCandidates(injuries, totalZById, views),
  };

  final alerts = prevJson == null
      ? ['RosterIQ alerts are live - tracking ${injuries.length} injuries across the league.']
      : injuryAlerts(
          prev: prevInjuries,
          now: injuries,
          pool: stats.players,
          totalZById: totalZById,
          minutes: stats.minutes,
          leagues: views,
          skipIds: watchedIds,
          gamesNote: _gamesNote(now, [...?(prevJson['league'] as Map<String, dynamic>?)?['weekEnds'] as List?].cast<String>()),
        );

  final nights = await _nights(
    now,
    prevLast: prevJson?['lastNight'] as Map<String, dynamic>?,
    prevPlayed: (prevJson?['played'] as Map?)?.cast<String, dynamic>() ?? const {},
  );

  final reminder = keepAliveReminder(
    now: now,
    lastCommit: DateTime.tryParse(Platform.environment['LAST_COMMIT_AT'] ?? ''),
    lastReminder: DateTime.tryParse(prevJson?['lastReminderAt'] as String? ?? ''),
  );
  if (reminder != null) alerts.add(reminder);

  for (final a in alerts) {
    stdout.writeln('$a\n');
  }
  if (!dryRun) {
    await sendTelegram(alerts, token: Platform.environment['TELEGRAM_TOKEN'], chatId: Platform.environment['TELEGRAM_CHAT_ID']);
  }

  snapshotFile.parent.createSync(recursive: true);
  snapshotFile.writeAsStringSync(jsonEncode({
    'updatedAt': now.toIso8601String(),
    'lastReminderAt': reminder != null ? now.toIso8601String() : prevJson?['lastReminderAt'],
    'injuries': injuries.values.map((i) => i.toJson()).toList(),
    'players': [
      for (final p in stats.players) {...p.toJson(), 'minutes': stats.minutes[p.id], 'totalZ': totalZById[p.id]},
    ],
    'alerts': alerts,
    if (nights.last != null) 'lastNight': nights.last,
    'played': nights.played,
    'league': leagues.first,
    'leagues': leagues.skip(1).toList(),
  }));
  stdout.writeln('${alerts.length} alerts, ${stats.players.length} players, ${injuries.length} injuries -> ${snapshotFile.path}');
}

/// "YYYYMMDD" of a US date.
String _ymd(DateTime d) => '${d.year}${'${d.month}'.padLeft(2, '0')}${'${d.day}'.padLeft(2, '0')}';

/// Box scores of finished US game nights since last week's Monday:
/// - `played`: date -> {complete, ids} of everyone who got minutes (ESPN ids), so the app counts the
///   games each player really played this week and last, not just the scheduled ones;
/// - `last`: the latest night's full lines and who sat out hurt, for the "hot last night" list.
/// A complete night is kept from the previous snapshot, so each night is fetched about once.
/// A failed fetch keeps what the previous snapshot had rather than failing the run.
Future<({Map<String, dynamic>? last, Map<String, dynamic> played})> _nights(
  DateTime nowUtc, {
  required Map<String, dynamic>? prevLast,
  required Map<String, dynamic> prevPlayed,
}) async {
  final usToday = nowUtc.subtract(const Duration(hours: 5));
  final today = DateTime.utc(usToday.year, usToday.month, usToday.day);
  final from = today.subtract(Duration(days: today.weekday - 1 + 7)); // last week's Monday
  final played = <String, dynamic>{};
  Map<String, dynamic>? last = prevLast;
  for (var d = from; d.isBefore(today); d = d.add(const Duration(days: 1))) {
    final date = _ymd(d);
    final isLast = d == today.subtract(const Duration(days: 1));
    final kept = prevPlayed[date] as Map?;
    if (kept?['complete'] == true && (!isLast || prevLast?['date'] == date)) {
      played[date] = kept;
      continue;
    }
    try {
      final n = await fetchNight(date);
      played[date] = {'complete': n.complete, 'ids': [for (final l in n.lines) if (l.min > 0) l.id]};
      if (isLast) {
        last = {
          'date': date,
          'complete': n.complete,
          'players': n.lines.map(nightLineToJson).toList(),
          'outByTeam': {for (final e in n.outByTeam.entries) e.key: e.value.toList()},
        };
      }
    } catch (e) {
      stderr.writeln('box scores $date: $e');
      if (kept != null) played[date] = kept;
    }
  }
  return (last: last, played: played);
}

List<RankingResult> _rank(List<Player> pool) => computeRankings(
      availablePool: pool,
      myRoster: const [],
      puntedCategories: const {},
      slotConfig: LeagueRosterConfig.defaultConfig,
    );

List<Player> _bundledPlayers() => (jsonDecode(File('assets/data/players.json').readAsStringSync()) as List)
    .map((j) => Player.fromJson(j as Map<String, dynamic>))
    .toList();

/// "3 games left this week (next: Wed Oct 28)" for an ESPN team code, from the bundled
/// schedule (dates only). The week ends on the main league's matchup end ([weekEnds], "YYYY-MM-DD"
/// last days), else Sunday; "today" is the US date.
String? Function(String team) _gamesNote(DateTime nowUtc, List<String> weekEnds) {
  final teams = (jsonDecode(File('assets/data/nba_schedule.json').readAsStringSync())['teams'] as Map<String, dynamic>);
  final us = nowUtc.subtract(const Duration(hours: 5));
  final today = DateTime.utc(us.year, us.month, us.day);
  final sunday =
      weekEnds.map((d) => DateTime.parse('${d}T00:00:00Z')).where((d) => !d.isBefore(today)).firstOrNull ??
      today.add(Duration(days: 7 - today.weekday));
  const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  return (team) {
    final games = ((teams[espnTeams[team] ?? team] as Map?)?['games'] as List?)
        ?.map((d) => DateTime.parse(d as String))
        .map((d) => DateTime.utc(d.year, d.month, d.day))
        .where((d) => !d.isBefore(today))
        .toList()
      ?..sort();
    if (games == null || games.isEmpty) return null;
    final left = games.where((d) => !d.isAfter(sunday)).length;
    final next = games.first;
    return '${left == 0 ? 'no' : left} game${left == 1 ? '' : 's'} left this week '
        '(next: ${days[next.weekday - 1]} ${months[next.month - 1]} ${next.day})';
  };
}
