import 'alerts.dart';
import 'espn.dart';
import 'league_bot.dart';

/// Injury watchlist: players whose every ESPN injury update (new blurb, return date, status,
/// off the report) is sent right away by bin/injury_watch.dart, every 5 minutes.
///
/// Watched = the ones added with /watch (stored on the primary league as
/// `watchlist: [{id, name, addedAt}]`) plus "stash candidates" picked automatically.
const watchlistKey = 'watchlist';

List<Map<String, dynamic>> watchlistOf(Map<String, dynamic> league) =>
    ((league[watchlistKey] as List?) ?? const []).cast<Map<String, dynamic>>();

/// The player a "/watch" argument means: a full name ("Myles Turner", "M. Turner") or, when only
/// one player fits, just the surname ("Turner"). Among several surname matches, the injured
/// ones win. [options] lists the names to pick from when it's still ambiguous.
({({String id, String name})? player, List<String> options}) resolvePlayer(
  String query,
  List<({String id, String name})> players, {
  Set<String> injuredIds = const {},
}) {
  final byId = {for (final p in players) p.id: p};
  final exact = matchRosterNames([query], players).ids;
  if (exact.isNotEmpty) return (player: byId[exact.single], options: const []);
  final q = normalizeName(query);
  if (q.isEmpty) return (player: null, options: const []);
  final hits = <String, ({String id, String name})>{
    for (final p in players)
      if (normalizeName(p.name) case final n when n == q || n.endsWith(' $q') || n.startsWith('$q ')) p.id: p,
  };
  final injured = hits.values.where((p) => injuredIds.contains(p.id)).toList();
  final pick = hits.length == 1 ? hits.values.single : (injured.length == 1 ? injured.single : null);
  return (player: pick, options: pick == null ? [for (final p in hits.values) p.name].take(6).toList() : const []);
}

/// Players worth stashing before they return: Out, worth at least [minZ] (this season's total
/// z-score), and a free agent in at least one of my leagues that has rosters.
Set<String> stashCandidates(
  Map<String, InjuryEntry> injuries,
  Map<String, double> totalZById,
  List<LeagueView> leagues, {
  double minZ = 3,
}) =>
    {
      for (final i in injuries.values)
        if (i.status == 'Out' &&
            (totalZById[i.playerId] ?? double.negativeInfinity) >= minZ &&
            leagues.any((l) => l.hasRosters && l.ownerOf(i.name) == null))
          i.playerId,
    };

/// Words in a blurb that mean a return is getting close: these alerts make a sound.
const _returnWords = [
  'practice', 'practiced', 'cleared', 'upgraded', 'probable', 'questionable', 'expected to play',
  'expected to return', 'will return', 'return to action', 'set to return', 'available', 'activated',
  'will play', 'game-time', 'game time', 'targeting', 'nearing', 'ramp', 'contact', 'scrimmage', 'g league',
];

bool isReturnNews(String? text) {
  final t = (text ?? '').toLowerCase();
  return _returnWords.any(t.contains);
}

typedef WatchAlert = ({String text, bool loud});

/// One alert per watched player whose injury entry changed since the last check.
/// [prev] is what the last check saw for each watched player (null = not on the report);
/// a player missing from [prev] was just added to the watch, so he is only recorded.
/// Loud (with sound) when it smells like a return: off the report, a better status,
/// an earlier return date, or return words in the blurb. Everything else arrives silently.
List<WatchAlert> watchAlerts({
  required Map<String, InjuryEntry?> prev,
  required Map<String, InjuryEntry> now,
  required Map<String, String> watched,
  List<LeagueView> leagues = const [],
  Set<String> auto = const {},
}) {
  final alerts = <WatchAlert>[];
  for (final MapEntry(key: id, value: name) in watched.entries) {
    if (!prev.containsKey(id)) continue;
    final p = prev[id], n = now[id];
    if (p == null && n == null) continue;

    final lines = <String>[];
    var loud = false;
    if (n == null) {
      lines.add('✅ BACK: $name (${p!.team}) is off the injury report');
      loud = true;
    } else {
      final statusChanged = p == null || p.status != n.status;
      final dateChanged = p != null && p.returnDate != n.returnDate;
      final newsChanged = p == null || p.newsAt != n.newsAt || p.news != n.news;
      if (!statusChanged && !dateChanged && !newsChanged) continue;
      final better = p != null && _rank(n.status) < _rank(p.status);
      final was = p?.returnDate;
      final earlier = dateChanged && was != null && n.returnDate != null && n.returnDate!.compareTo(was) < 0;
      loud = better || earlier || (newsChanged && isReturnNews(n.news));
      final status = p == null
          ? 'back on the injury report: ${n.status}'
          : statusChanged
              ? '${p.status} → ${n.status}'
              : n.status;
      final back = n.returnDate == null
          ? ''
          : ', est. return ${n.returnDate}${dateChanged && was != null ? ' (was $was)' : ''}';
      lines.add('${loud ? '🔥' : '👀'} ${n.name} (${n.team}, ${n.position}): $status$back');
      if (n.detail.isNotEmpty) lines.add('🩹 ${n.detail}');
      if (newsChanged && n.news != null) lines.add('📰 ${n.news}');
    }
    for (final l in leagues) {
      if (l.hasRosters) lines.add('🏀 ${l.name}: ${l.ownerOf(name) ?? 'free agent'}');
    }
    if (auto.contains(id)) lines.add('(auto-watched: out and a free agent in one of your leagues)');
    alerts.add((text: lines.join('\n'), loud: loud));
  }
  return alerts;
}

/// Lower = healthier.
int _rank(String status) => switch (status.toLowerCase()) {
      'out' => 3,
      'doubtful' => 2,
      'questionable' || 'day-to-day' => 1,
      _ => 0,
    };
