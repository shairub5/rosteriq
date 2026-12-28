// Injury watch (GitHub Actions, every 5 min): one ESPN injury-report request, compared with
// what the last check saw for each watched player, alerts on any change.
//
//   dart run bin/injury_watch.dart [state dir] [--dry-run]
//
// Reads <state>/snapshot.json (the data branch: watchlist, players, rosters) and never writes it,
// so it can't collide with scrape.yml / fantrax.yml. Its own memory is <state>/watch.json,
// kept on the `watch` branch. Telegram commands (/watch ...) are read by the 30-min worker.
//
// Env: TELEGRAM_TOKEN, TELEGRAM_CHAT_ID (without them, alerts are only printed).
import 'dart:convert';
import 'dart:io';

import 'package:rosteriq/worker/alerts.dart';
import 'package:rosteriq/worker/espn.dart';
import 'package:rosteriq/worker/league_bot.dart';
import 'package:rosteriq/worker/telegram.dart';
import 'package:rosteriq/worker/watch.dart';

Future<void> main(List<String> args) async {
  final dryRun = args.contains('--dry-run');
  final dir = args.firstWhere((a) => !a.startsWith('--'), orElse: () => 'state');
  final snapFile = File('$dir/snapshot.json');
  final stateFile = File('$dir/watch.json');
  if (!snapFile.existsSync()) {
    stderr.writeln('no snapshot yet - nothing to watch');
    return;
  }
  final snap = jsonDecode(snapFile.readAsStringSync()) as Map<String, dynamic>;
  final state = stateFile.existsSync() ? jsonDecode(stateFile.readAsStringSync()) as Map<String, dynamic> : null;

  final injuries = {for (final i in await fetchInjuries()) i.playerId: i};

  final snapPlayers = ((snap['players'] as List?) ?? const []).cast<Map<String, dynamic>>();
  final totalZById = {
    for (final p in snapPlayers)
      if (p['totalZ'] case final num z) p['id'] as String: z.toDouble(),
  };
  final nameById = {
    for (final p in _bundled()) p.id: p.name,
    for (final p in snapPlayers) p['id'] as String: p['name'] as String,
    for (final i in injuries.values) i.playerId: i.name,
  };
  final leagues = [
    if (snap['league'] case final Map<String, dynamic> l) l,
    ...((snap['leagues'] as List?) ?? const []).cast<Map<String, dynamic>>(),
  ];
  final views = leagueViews(leagues, nameById, isMyTeamName);

  final auto = stashCandidates(injuries, totalZById, views);
  final watched = <String, String>{
    for (final id in auto) id: injuries[id]!.name,
    if (leagues.isNotEmpty)
      for (final w in watchlistOf(leagues.first)) w['id'] as String: w['name'] as String,
  };

  final seen = ((state?['seen'] as Map?) ?? const {}).cast<String, dynamic>();
  final prev = <String, InjuryEntry?>{
    for (final MapEntry(:key, :value) in seen.entries)
      key: value == null ? null : InjuryEntry.fromJson((value as Map).cast<String, dynamic>()),
  };
  final manual = {if (leagues.isNotEmpty) for (final w in watchlistOf(leagues.first)) w['id'] as String};
  final alerts = watchAlerts(prev: prev, now: injuries, watched: watched, leagues: views, auto: auto.difference(manual));
  stdout.writeln('auto-watched: ${[for (final id in auto) injuries[id]!.name].join(', ')}');

  for (final a in alerts) {
    stdout.writeln('${a.loud ? '[loud]' : '[silent]'} ${a.text}\n');
  }
  if (!dryRun) {
    final token = Platform.environment['TELEGRAM_TOKEN'], chatId = Platform.environment['TELEGRAM_CHAT_ID'];
    await sendTelegram([for (final a in alerts) if (a.loud) a.text], token: token, chatId: chatId);
    await sendTelegram([for (final a in alerts) if (!a.loud) a.text], token: token, chatId: chatId, silent: true);
  }

  stateFile.writeAsStringSync(jsonEncode({
    'checkedAt': DateTime.now().toUtc().toIso8601String(),
    'seen': {for (final id in watched.keys) id: injuries[id]?.toJson()},
  }));
  stdout.writeln('${watched.length} watched (${auto.length} auto), ${alerts.length} alerts -> ${stateFile.path}');
}

List<({String id, String name})> _bundled() {
  final f = File('assets/data/players.json');
  if (!f.existsSync()) return const [];
  return [
    for (final j in (jsonDecode(f.readAsStringSync()) as List).cast<Map<String, dynamic>>())
      (id: '${j['id']}', name: j['name'] as String),
  ];
}
