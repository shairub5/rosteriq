// Fantrax sync (bin/fantrax_sync.dart) for any league with `fantraxLeagueId` in the snapshot.
// Everything (calendar, rosters, daily lineups, live scoring) comes from the logged-in fxpa API with
// the user's cookie (sent to the bot with /fantrax_cookie); without it fxpa answers NOT_LOGGED_IN.
// The public fxea API needs an API key since 2026-12-16.
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'espn.dart';
import 'league_bot.dart';

const _userAgent = 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) '
    'Chrome/130.0.0.0 Safari/537.36';

/// The cookie no longer logs in (expired or signed out).
class FantraxLoggedOut implements Exception {
  @override
  String toString() => 'Fantrax cookie is not logged in';
}

/// Replaces the league's teams with the Fantrax rosters; `myName` becomes "My Team".
Map<String, dynamic> applyFantraxRosters(
  Map<String, dynamic> league,
  List<({String team, List<String> names})> rosters,
  List<({String id, String name})> players,
  DateTime now,
) {
  var teams = [...((league['teams'] as List?) ?? const []).cast<Map<String, dynamic>>()];
  final myName = normalizeName(league['myName'] as String? ?? '');
  for (final r in rosters) {
    final name = normalizeName(r.team) == myName ? 'My Team' : r.team;
    teams = upsertTeam(teams, name, matchRosterNames(r.names, players).ids, now);
  }
  return {...league, 'teams': teams, 'fantraxSyncedAt': now.toIso8601String()};
}

/// The season calendar, read from any live-scoring response: day 1 of the season, each matchup
/// week's first and last US date, and the current week. (Fantrax's public API
/// started demanding an API key on 2026-12-16, so everything comes from the logged-in fxpa calls.)
typedef FantraxCalendar = ({DateTime seasonStart, List<({int week, DateTime start, DateTime end})> weeks, int current});

const _months = {'Jan': 1, 'Feb': 2, 'Mar': 3, 'Apr': 4, 'May': 5, 'Jun': 6, 'Jul': 7, 'Aug': 8, 'Sep': 9, 'Oct': 10, 'Nov': 11, 'Dec': 12};

FantraxCalendar parseFantraxCalendar(Map<String, dynamic> live, DateTime today) {
  final first = ((live['dates'] as List).first as Map)['object1'] as String; // "2026-10-20"
  final start = DateTime.utc(int.parse(first.substring(0, 4)), int.parse(first.substring(5, 7)), int.parse(first.substring(8, 10)));
  // Labels have no year: months before the season's first month are in the next calendar year.
  DateTime day(String mon, String d) {
    final m = _months[mon]!;
    return DateTime.utc(m < start.month ? start.year + 1 : start.year, m, int.parse(d));
  }

  final re = RegExp(r'\((\w{3}) (\d+) - (\w{3}) (\d+)\)');
  final weeks = [
    for (final p in (live['periods'] as List).cast<Map<String, dynamic>>())
      if (re.firstMatch(p['object2'] as String) case final m?)
        (week: p['object1'] as int, start: day(m[1]!, m[2]!), end: day(m[3]!, m[4]!)),
  ]..sort((a, b) => a.week.compareTo(b.week));
  // The current week is the one containing today; between weeks or off-season, the one Fantrax shows.
  final t = DateTime.utc(today.year, today.month, today.day);
  final current = weeks.where((w) => !t.isBefore(w.start) && !t.isAfter(w.end)).firstOrNull?.week ??
      (live['displayedSelections'] as Map)['period'] as int;
  return (seasonStart: start, weeks: weeks, current: current);
}

String _ymd(DateTime d, [String sep = '-']) =>
    '${d.year}$sep${'${d.month}'.padLeft(2, '0')}$sep${'${d.day}'.padLeft(2, '0')}';

/// Last US date of each week ("YYYY-MM-DD", index 0 = week 1).
List<String> fantraxWeekEnds(FantraxCalendar cal) => [for (final w in cal.weeks) _ymd(w.end)];

/// Weeks to sync on US date [today]: the week that ended within the last week (final totals), the
/// current one, and the next one when it starts today or tomorrow (pairings on Monday morning).
List<({int week, bool isFinal})> fantraxWeeksToSync(FantraxCalendar cal, DateTime today) {
  final t = DateTime.utc(today.year, today.month, today.day);
  return [
    for (final w in cal.weeks)
      if (w.week == cal.current)
        (week: w.week, isFinal: false)
      else if (w.end.isBefore(t) && t.difference(w.end).inDays <= 7)
        (week: w.week, isFinal: true)
      else if (!w.start.isBefore(t) && w.start.difference(t).inDays <= 1)
        (week: w.week, isFinal: false),
  ];
}

/// Daily lineup periods of [week] before US date [today]: period number -> "YYYYMMDD". Fantrax
/// numbers lineup days consecutively from the season's first day (period 1).
Map<int, String> fantraxLineupDays(FantraxCalendar cal, int week, DateTime today) {
  final w = cal.weeks.where((x) => x.week == week).firstOrNull;
  if (w == null) return const {};
  final t = DateTime.utc(today.year, today.month, today.day);
  return {
    for (var d = w.start; !d.isAfter(w.end) && d.isBefore(t); d = d.add(const Duration(days: 1)))
      d.difference(cal.seasonStart).inDays + 1: _ymd(d, ''),
  };
}

/// getTeamRosterInfo (one team, one day) -> its players and their slot: active players get ACT,
/// bench becomes BN and injured reserve IL (their games don't count). In the shape
/// [mergeLineups] takes; Fantrax gives no minutes, so the app checks box scores instead.
List<Map<String, dynamic>> parseFantraxRosterInfo(Map<String, dynamic> data) => [
      for (final t in (data['tables'] as List).cast<Map<String, dynamic>>())
        for (final r in ((t['rows'] as List?) ?? const []).cast<Map<String, dynamic>>())
          if (r['scorer'] case final Map s)
            {
              'name': s['name'] as String,
              'slot': switch ('${r['statusId']}') { '1' => 'ACT', '3' => 'IL', _ => 'BN' },
              'min': null,
            },
    ];


/// One team's roster on lineup day [period] (today when null).
Future<Map<String, dynamic>> fetchFantraxRosterInfo(String leagueId, String cookie, String teamId, {int? period}) =>
    fantraxRequest(leagueId, cookie, 'getTeamRosterInfo', {'teamId': teamId, if (period != null) 'period': '$period'});

/// Session cookies Fantrax sets during a run (JSESSIONID etc.), sent back on later calls like a
/// browser would: some calls (getTeamRosterInfo) fail on a fresh session per request.
final _session = <String, String>{};

String _withSession(String cookie) {
  if (_session.isEmpty) return cookie;
  final base = {
    for (final part in cookie.split(';'))
      if (part.trim().split('=') case [final k, ...final v] when k.isNotEmpty) k.trim(): v.join('='),
  }..addAll(_session);
  return base.entries.map((e) => '${e.key}=${e.value}').join('; ');
}

void _keepSession(String? setCookie) {
  if (setCookie == null) return;
  // Several Set-Cookie headers arrive comma-joined; Expires dates contain commas too.
  for (final c in setCookie.split(RegExp(r',(?=\s*[A-Za-z0-9_.\-]+=)'))) {
    final nv = c.split(';').first.trim();
    final i = nv.indexOf('=');
    if (i > 0) _session[nv.substring(0, i)] = nv.substring(i + 1);
  }
}

/// Loads the league's roster page once, like opening it in a browser, so Fantrax starts a server
/// session (its Set-Cookie is kept for the run's fxpa calls). Returns the cookie names it set.
Future<List<String>> fantraxStartSession(String leagueId, String cookie) async {
  final before = {..._session.keys};
  final client = http.Client();
  try {
    var url = Uri.parse('https://www.fantrax.com/fantasy/league/$leagueId/team/roster');
    for (var hop = 0; hop < 5; hop++) {
      final req = http.Request('GET', url)
        ..followRedirects = false
        ..headers.addAll({'Cookie': _withSession(cookie), 'User-Agent': _userAgent, 'Accept': 'text/html'});
      final res = await client.send(req);
      _keepSession(res.headers['set-cookie']);
      await res.stream.drain<void>();
      final loc = res.headers['location'];
      if (res.isRedirect && loc != null) {
        url = url.resolve(loc);
      } else {
        break;
      }
    }
  } finally {
    client.close();
  }
  return [for (final k in _session.keys) if (!before.contains(k)) k];
}

/// One logged-in fxpa call; returns the first response's `data`. Throws [FantraxLoggedOut].
Future<Map<String, dynamic>> fantraxRequest(
  String leagueId,
  String cookie,
  String method,
  Map<String, dynamic> data,
) async {
  final res = await http.post(
    Uri.parse('https://www.fantrax.com/fxpa/req?leagueId=$leagueId'),
    headers: {
      'Content-Type': 'application/json',
      'Cookie': _withSession(cookie),
      'User-Agent': _userAgent,
      'Origin': 'https://www.fantrax.com',
      'Referer': 'https://www.fantrax.com/fantasy/league/$leagueId/team/roster',
    },
    // The same envelope the Fantrax web app sends.
    body: jsonEncode({
      'msgs': [
        {'method': method, 'data': {'leagueId': leagueId, ...data}},
      ],
      'uiv': 3,
      'refUrl': 'https://www.fantrax.com/fantasy/league/$leagueId/team/roster',
      'dt': 0,
      'at': 0,
      'tz': 'America/New_York',
    }),
  );
  _keepSession(res.headers['set-cookie']);
  if (res.statusCode == 401 || res.statusCode == 403) throw FantraxLoggedOut();
  if (res.statusCode != 200) throw Exception('Fantrax $method -> ${res.statusCode}');
  final j = jsonDecode(res.body) as Map<String, dynamic>;
  final first = (j['responses'] as List?)?.firstOrNull as Map<String, dynamic>?;
  if (isFantraxLoggedOut(j) || (first?['pageError'] as Map?)?['code'] == 'WARNING_NOT_LOGGED_IN') throw FantraxLoggedOut();
  if (first?['data'] == null) {
    // Not a login problem: say what Fantrax answered (never the cookie).
    final err = (first?['pageError'] ?? j['pageError'] ?? first?.keys.toList() ?? j.keys.toList()).toString();
    final names = _withSession(cookie).split(';').map((p) => p.split('=').first.trim()).join(',');
    throw Exception('Fantrax $method: no data (${err.length > 200 ? err.substring(0, 200) : err}) cookies: $names');
  }
  return first!['data'] as Map<String, dynamic>;
}

bool isFantraxLoggedOut(Map<String, dynamic> response) =>
    (response['pageError'] as Map?)?['code'] == 'WARNING_NOT_LOGGED_IN';

/// Live category totals for one scoring period (the whole matchup week).
Future<Map<String, dynamic>> fetchFantraxLiveScoring(String leagueId, String cookie, int period) =>
    fantraxRequest(leagueId, cookie, 'getLiveScoringStats', {
      'newView': true,
      'period': '$period',
      'playerViewType': '1',
      'sppId': '-1',
      'viewType': '2', // Period (the whole matchup week); '1' is a single day
    });

/// Fantrax scoring-category ids -> the app's stat keys (`statKeys`).
const _fantraxCats = {
  '1520': 'fgPct',
  '1550': 'ftPct',
  '1435': 'threePM',
  '1390': 'pts',
  '1400': 'reb',
  '1250': 'ast',
  '1410': 'stl',
  '1260': 'blk',
  '1460': 'to',
};

/// Period-view live scoring -> each matchup's two sides with the 9 category totals.
/// A team's totals are the `_3010` (player group) row of its ACTIVE stats. [isFinal] adds
/// remaining = 0 so the app shows the week as Won/Lost; while it's live, remaining is left out
/// (Fantrax doesn't give games left), which the app treats as "in progress".
List<List<MatchupSide>> parseFantraxLiveScoring(Map<String, dynamic> data, {bool isFinal = false}) {
  final names = {for (final t in (data['fantasyTeams'] as List)) t['id'] as String: t['name'] as String};
  final teams = (data['statsPerTeam'] as Map)['allTeamsStats'] as Map<String, dynamic>;
  MatchupSide side(String id) {
    final row = (((teams[id] as Map)['ACTIVE'] as Map)['statsMap'] as Map)['_3010'] as Map;
    return (
      name: names[id] ?? id,
      stats: {
        // Every category, 0 before the week's first game (Fantrax then sends no rows).
        for (final k in _fantraxCats.values) k: 0,
        for (final c in (row['object2'] as List).cast<Map<String, dynamic>>())
          ?_fantraxCats[(c['scipId'] as String).split('#')[1]]: c['av'] as num,
        if (isFinal) 'remaining': 0,
      },
    );
  }

  return [
    for (final m in (data['matchups'] as List).cast<String>())
      if (m.split('_') case [final away, final home]) [side(away), side(home)],
  ];
}

/// True when [cookie] gets live scoring for the current week.
Future<bool> fantraxCookieWorks(String leagueId, String cookie) async {
  try {
    await fetchFantraxLiveScoring(leagueId, cookie, 1);
    return true;
  } on FantraxLoggedOut {
    return false;
  }
}
