import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/stat_category.dart';
import '../state/current_league_provider.dart';
import '../state/league_data_provider.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/league_switcher.dart';
import 'matchup_screen.dart';
import 'settings_screen.dart';

/// Week number, [_season], or null for the latest week.
final _vsWeekProvider = StateProvider<int?>((ref) => null);
const _season = 0;

/// Team being viewed (null = me).
final _vsTeamProvider = StateProvider<String?>((ref) => null);
final _vsProjectedProvider = StateProvider<bool>((ref) => false);

/// "Vs All": one team against every other team at once. Each row is an opponent; each cell
/// is a category, the viewed team's number on top and the opponent's below, tinted win / loss / tie.
class VsAllScreen extends ConsumerWidget {
  const VsAllScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      appBar: AppBar(title: const LeagueTitle('Vs All'), actions: const [SettingsButton()]),
      body: AsyncBody(
        value: ref.watch(leagueDataProvider),
        builder: (_) {
          final current = ref.watch(currentLeagueProvider);
          final all = current.matchups;
          if (all.isEmpty) {
            return const EmptyState(
              icon: Icons.compare_arrows_rounded,
              title: 'No matchups yet',
              body: 'Once this league syncs, every team\'s categories show up here side by side.',
            );
          }
          final weeks = {for (final m in all) m.week}.toList()..sort();
          final picked = ref.watch(_vsWeekProvider);
          // Default: the latest week with games played (a new week starts as all zeros).
          bool played(int w) => all.where((m) => m.week == w).any((m) => [m.a, m.b].any((t) => t.stats.values.any((v) => v != 0)));
          final fallback = weeks.lastWhere(played, orElse: () => weeks.last);
          final week = picked == _season || weeks.contains(picked) ? picked! : fallback;
          final season = week == _season;
          final period = season ? all : all.where((m) => m.week == week).toList();
          final live = !season && week == weeks.last && !period.every(isFinal);

          // Each team's line for the period: real totals for a week, the weekly average for the season.
          final rows = allPlay(period);
          final names = rows.map((r) => r.name).toList();
          final myName = current.myName;
          final pickedTeam = ref.watch(_vsTeamProvider);
          final viewing = names.contains(pickedTeam) ? pickedTeam! : (names.contains(myName) ? myName! : names.first);

          var lines = {for (final r in rows) r.name: r.avg};
          final projected = live && ref.watch(_vsProjectedProvider);
          var projectedCount = 0;
          if (projected) {
            for (final m in period) {
              for (final t in [m.a, m.b]) {
                final p = projectTeam(ref, t, rosterOfTeam(ref, t.name, myName), week);
                if (p != null) {
                  lines[t.name] = p.stats;
                  projectedCount++;
                }
              }
            }
            lines = {...lines};
          }
          final realOpp = season ? null : period.map((m) => sideOf(m, viewing)).nonNulls.firstOrNull?.opp.name;

          return RefreshIndicator(
            onRefresh: () => ref.refresh(leagueDataProvider.future),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    PickerChip(
                      icon: Icons.calendar_today_rounded,
                      value: season ? 'Season' : 'Week $week${live ? ' · live' : ''}',
                      onTap: () async {
                        final v = await showPickerSheet<int>(
                          context,
                          title: 'Period',
                          selected: week,
                          options: [
                            for (final w in weeks.reversed)
                              (
                                value: w,
                                label: 'Week $w',
                                subtitle: w == weeks.last && !all.where((m) => m.week == w).every(isFinal) ? 'In progress' : 'Final',
                              ),
                            (value: _season, label: 'Season', subtitle: 'Weekly averages, every week so far'),
                          ],
                        );
                        if (v != null) ref.read(_vsWeekProvider.notifier).state = v;
                      },
                    ),
                    PickerChip(
                      label: 'Viewing',
                      value: viewing == myName ? '$viewing (me)' : viewing,
                      emphasized: true,
                      onTap: () async {
                        final v = await showPickerSheet<String>(
                          context,
                          title: 'View team',
                          selected: viewing,
                          options: [
                            if (myName != null && names.contains(myName)) (value: myName, label: myName, subtitle: 'Me'),
                            for (final n in names.where((n) => n != myName).toList()..sort()) (value: n, label: n, subtitle: null),
                          ],
                        );
                        if (v != null) ref.read(_vsTeamProvider.notifier).state = v;
                      },
                    ),
                  ],
                ),
                if (live) ...[
                  const SizedBox(height: 12),
                  SegmentedButton<bool>(
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(value: false, label: Text('Now')),
                      ButtonSegment(value: true, label: Text('Projected final')),
                    ],
                    selected: {projected},
                    onSelectionChanged: (v) => ref.read(_vsProjectedProvider.notifier).state = v.first,
                  ),
                  if (projected && projectedCount == 0)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text('Can\'t project yet: rosters need to be in League.', style: Theme.of(context).textTheme.bodySmall),
                    ),
                ],
                const SizedBox(height: 16),
                _Summary(lines: lines, viewing: viewing, season: season, projected: projected),
                const SizedBox(height: 16),
                Card(
                  clipBehavior: Clip.antiAlias,
                  child: _VsTable(lines: lines, viewing: viewing, realOpp: realOpp, live: live),
                ),
                const SizedBox(height: 10),
                Text(
                  season
                      ? 'Weekly averages. Each cell: ${viewing == myName ? 'you' : viewing} on top, the opponent below.'
                      : 'Each cell: ${viewing == myName ? 'you' : viewing} on top, the opponent below. Green = win, red = loss, grey = tie.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

typedef _Lines = Map<String, Map<StatCategory, double>>;

Score _vs(Map<StatCategory, double> a, Map<StatCategory, double> b) {
  var w = 0, l = 0, t = 0;
  for (final c in allStatCategories) {
    switch (categoryOutcome(c, a[c]!, b[c]!)) {
      case CategoryOutcome.win:
        w++;
      case CategoryOutcome.loss:
        l++;
      case CategoryOutcome.tie:
        t++;
    }
  }
  return (w: w, l: l, t: t);
}

/// Rank of [name] in category [c] among all teams' lines (1 = best; TO counts low as best).
int _rank(_Lines lines, String name, StatCategory c) {
  final v = lines[name]![c]!;
  return lines.values.where((o) => c.lowerIsBetter ? o[c]! < v : o[c]! > v).length + 1;
}

class _Summary extends StatelessWidget {
  final _Lines lines;
  final String viewing;
  final bool season;
  final bool projected;

  const _Summary({required this.lines, required this.viewing, required this.season, required this.projected});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = theme.colorScheme;
    final me = lines[viewing]!;
    var won = 0, lost = 0, tied = 0;
    for (final e in lines.entries.where((e) => e.key != viewing)) {
      final s = _vs(me, e.value);
      if (s.w > s.l) {
        won++;
      } else if (s.l > s.w) {
        lost++;
      } else {
        tied++;
      }
    }
    final n = lines.length;
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(width: 4, height: 28, decoration: BoxDecoration(color: c.primary, borderRadius: BorderRadius.circular(4))),
                const SizedBox(width: 10),
                Text('All-play', style: theme.textTheme.titleLarge),
                const Spacer(),
                Text('$won-$lost-$tied',
                    style: theme.textTheme.headlineMedium?.copyWith(
                        color: won > lost ? context.stat.win : won < lost ? context.stat.loss : c.onSurfaceVariant)),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              '${season ? 'Weekly average' : projected ? 'Projected final' : 'Stats so far'} vs every team: '
              'would beat $won of ${n - 1}',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 14),
            Text('Rank in the league (of $n)', style: theme.textTheme.labelMedium?.copyWith(color: c.onSurfaceVariant)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final cat in allStatCategories)
                  () {
                    final r = _rank(lines, viewing, cat);
                    final allTied = lines.values.every((o) => o[cat] == lines[viewing]![cat]);
                    final (bg, fg) = allTied
                        ? (c.surfaceContainerHigh, c.onSurfaceVariant)
                        : r <= (n / 3).ceil()
                        ? (context.stat.win.withValues(alpha: .16), context.stat.win)
                        : r > n - (n / 3).ceil()
                            ? (context.stat.loss.withValues(alpha: .16), context.stat.loss)
                            : (c.surfaceContainerHigh, c.onSurfaceVariant);
                    return Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(99)),
                      child: Text.rich(TextSpan(children: [
                        TextSpan(text: '${cat.label} ', style: TextStyle(color: c.onSurface, fontWeight: FontWeight.w600)),
                        TextSpan(text: '#$r', style: TextStyle(color: fg, fontWeight: FontWeight.w800)),
                      ]), style: theme.textTheme.labelMedium),
                    );
                  }(),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _VsTable extends StatelessWidget {
  final _Lines lines;
  final String viewing;
  final String? realOpp;
  final bool live;

  const _VsTable({required this.lines, required this.viewing, required this.realOpp, required this.live});

  static const _nameW = 132.0;
  static const _cellW = 66.0;
  static const _rowH = 60.0;
  static const _headH = 40.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = theme.colorScheme;
    final me = lines[viewing]!;
    final opps = [
      for (final e in lines.entries.where((e) => e.key != viewing)) (name: e.key, line: e.value, s: _vs(me, e.value)),
    ]..sort((a, b) {
        final d = (b.s.w - b.s.l).compareTo(a.s.w - a.s.l);
        return d != 0 ? d : b.s.w.compareTo(a.s.w);
      });
    final head = theme.textTheme.labelMedium?.copyWith(color: c.onSurfaceVariant, fontWeight: FontWeight.w700, letterSpacing: .4);

    Widget nameCell(({String name, Map<StatCategory, double> line, Score s}) o) {
      final win = o.s.w > o.s.l, loss = o.s.l > o.s.w;
      return Container(
        height: _rowH,
        width: _nameW,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        alignment: Alignment.centerLeft,
        decoration: BoxDecoration(border: Border(top: BorderSide(color: c.outlineVariant))),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(o.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleSmall),
            const SizedBox(height: 2),
            Text.rich(
              TextSpan(children: [
                TextSpan(
                  text: '${o.s.w}-${o.s.l}-${o.s.t}',
                  style: TextStyle(
                    color: win ? context.stat.win : loss ? context.stat.loss : c.onSurfaceVariant,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                if (o.name == realOpp) TextSpan(text: live ? '  THIS WEEK' : '  H2H', style: TextStyle(color: c.primary, fontWeight: FontWeight.w800)),
              ]),
              style: theme.textTheme.labelSmall,
            ),
          ],
        ),
      );
    }

    Widget statCell(StatCategory cat, double mine, double theirs) {
      final (bg, fg) = switch (categoryOutcome(cat, mine, theirs)) {
        CategoryOutcome.win => (context.stat.win.withValues(alpha: .18), context.stat.win),
        CategoryOutcome.loss => (context.stat.loss.withValues(alpha: .18), context.stat.loss),
        CategoryOutcome.tie => (c.surfaceContainerHigh, c.onSurfaceVariant),
      };
      return Container(
        width: _cellW,
        height: _rowH,
        decoration: BoxDecoration(border: Border(top: BorderSide(color: c.outlineVariant))),
        padding: const EdgeInsets.all(3),
        child: DecoratedBox(
          decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(8)),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(formatStat(cat, mine), style: theme.textTheme.labelLarge?.copyWith(color: fg, fontWeight: FontWeight.w800)),
              Text(formatStat(cat, theirs), style: theme.textTheme.labelSmall?.copyWith(color: c.onSurfaceVariant)),
            ],
          ),
        ),
      );
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Opponent names stay put while the categories scroll sideways.
        Column(
          children: [
            Container(
              height: _headH,
              width: _nameW,
              color: c.surfaceContainer,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              alignment: Alignment.centerLeft,
              child: Text('OPPONENT', style: head),
            ),
            for (final o in opps) nameCell(o),
          ],
        ),
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Column(
              children: [
                Container(
                  height: _headH,
                  color: c.surfaceContainer,
                  child: Row(children: [
                    for (final cat in allStatCategories)
                      SizedBox(width: _cellW, child: Center(child: Text(cat.label, style: head))),
                  ]),
                ),
                for (final o in opps)
                  Row(children: [for (final cat in allStatCategories) statCell(cat, me[cat]!, o.line[cat]!)]),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
