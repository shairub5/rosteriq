import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'assistant_screen.dart';
import 'league_screen.dart';
import 'matchup_screen.dart';
import 'my_team_screen.dart';
import 'settings_screen.dart';
import 'trade_evaluator_screen.dart';
import 'vs_all_screen.dart';
import 'waiver_wire_screen.dart';

/// Selected bottom tab; screens set it to send the user to another tab (e.g. League -> My Team).
final shellTabProvider = StateProvider<int>((ref) => 0);

/// Tab indexes, so callers don't hard-code numbers.
abstract final class ShellTab {
  static const matchup = 0;
  static const vsAll = 1;
  static const addDrop = 2;
  static const myTeam = 3;
  static const more = 4;
}

/// Season-long main shell on live data. The four daily screens are tabs; the rest live under More.
class InSeasonShell extends ConsumerWidget {
  const InSeasonShell({super.key});

  static const _screens = [
    MatchupScreen(),
    VsAllScreen(),
    WaiverWireScreen(),
    MyTeamScreen(),
    MoreScreen(),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final index = ref.watch(shellTabProvider);
    return Scaffold(
      body: IndexedStack(index: index, children: _screens),
      bottomNavigationBar: DecoratedBox(
        decoration: BoxDecoration(border: Border(top: BorderSide(color: Theme.of(context).colorScheme.outlineVariant))),
        child: NavigationBar(
          selectedIndex: index,
          onDestinationSelected: (i) => ref.read(shellTabProvider.notifier).state = i,
          destinations: const [
            NavigationDestination(icon: Icon(Icons.sports_basketball_outlined), selectedIcon: Icon(Icons.sports_basketball), label: 'Matchup'),
            NavigationDestination(icon: Icon(Icons.table_chart_outlined), selectedIcon: Icon(Icons.table_chart), label: 'Vs All'),
            NavigationDestination(icon: Icon(Icons.person_add_alt_outlined), selectedIcon: Icon(Icons.person_add_alt_1), label: 'Add/Drop'),
            NavigationDestination(icon: Icon(Icons.groups_outlined), selectedIcon: Icon(Icons.groups), label: 'My Team'),
            NavigationDestination(icon: Icon(Icons.more_horiz_rounded), selectedIcon: Icon(Icons.more_horiz_rounded), label: 'More'),
          ],
        ),
      ),
    );
  }
}

/// Everything that isn't a daily check: trades, league rosters, the assistant, settings.
class MoreScreen extends StatelessWidget {
  const MoreScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = theme.colorScheme;
    void open(Widget screen) => Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen));
    Widget tile(IconData icon, String title, String subtitle, Widget screen, {Color? tint}) => ListTile(
          minVerticalPadding: 14,
          leading: Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(color: (tint ?? c.primary).withValues(alpha: .14), borderRadius: BorderRadius.circular(12)),
            child: Icon(icon, color: tint ?? c.primary, size: 22),
          ),
          title: Text(title, style: theme.textTheme.titleMedium),
          subtitle: Text(subtitle),
          trailing: Icon(Icons.chevron_right_rounded, color: c.onSurfaceVariant),
          onTap: () => open(screen),
        );
    return Scaffold(
      appBar: AppBar(title: const Text('More')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: [
          Card(
            clipBehavior: Clip.antiAlias,
            child: Column(children: [
              tile(Icons.swap_horiz_rounded, 'Trade evaluator', 'See what a trade does to your categories', const TradeEvaluatorScreen()),
              const Divider(indent: 72),
              tile(Icons.emoji_events_outlined, 'League', 'Every team\'s roster and standings', const LeagueScreen(), tint: c.tertiary),
            ]),
          ),
          const SizedBox(height: 16),
          Card(
            clipBehavior: Clip.antiAlias,
            child: Column(children: [
              tile(Icons.auto_awesome_rounded, 'Ask Fantasy Analyzer', 'Questions about your team, in plain words', const AssistantScreen()),
              const Divider(indent: 72),
              tile(Icons.settings_outlined, 'Settings', 'Data status, punted categories, weights', const SettingsScreen(), tint: c.secondary),
            ]),
          ),
        ],
      ),
    );
  }
}
