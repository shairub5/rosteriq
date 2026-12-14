import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Small uppercase label above a group of content.
class SectionHeader extends StatelessWidget {
  final String title;
  final Widget? trailing;

  const SectionHeader(this.title, {super.key, this.trailing});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 8, 4, 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title.toUpperCase(),
              style: theme.textTheme.labelMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.8,
              ),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

/// Centered icon + title + explanation + optional action, for empty screens.
class EmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String body;
  final Widget? action;

  const EmptyState({super.key, required this.icon, required this.title, required this.body, this.action});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(color: theme.colorScheme.primaryContainer, shape: BoxShape.circle),
              child: Icon(icon, size: 40, color: theme.colorScheme.onPrimaryContainer),
            ),
            const SizedBox(height: 20),
            Text(title, style: theme.textTheme.titleLarge, textAlign: TextAlign.center),
            const SizedBox(height: 8),
            Text(
              body,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant, height: 1.45),
            ),
            if (action != null) ...[const SizedBox(height: 24), action!],
          ],
        ),
      ),
    );
  }
}

/// Loading / error wrapper used by every tab for the player data.
class AsyncBody<T> extends StatelessWidget {
  final AsyncValue<T> value;
  final Widget Function(T data) builder;

  const AsyncBody({super.key, required this.value, required this.builder});

  @override
  Widget build(BuildContext context) => value.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => EmptyState(
          icon: Icons.cloud_off,
          title: 'Couldn\'t load players',
          body: '$e',
        ),
        data: builder,
      );
}

/// One choice in [showPickerSheet].
typedef PickerOption<T> = ({T value, String label, String? subtitle});

/// Bottom-sheet list of options with the current one checked; returns the pick (null if dismissed).
Future<T?> showPickerSheet<T>(BuildContext context, {required String title, required List<PickerOption<T>> options, T? selected}) {
  final theme = Theme.of(context);
  return showModalBottomSheet<T>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    builder: (ctx) => ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.7),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
            child: Text(title, style: theme.textTheme.titleLarge),
          ),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.only(bottom: 16),
              children: [
                for (final o in options)
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 24),
                    title: Text(o.label, style: theme.textTheme.bodyLarge?.copyWith(fontWeight: o.value == selected ? FontWeight.w700 : null)),
                    subtitle: o.subtitle == null ? null : Text(o.subtitle!),
                    trailing: o.value == selected ? Icon(Icons.check_rounded, color: theme.colorScheme.primary) : null,
                    onTap: () => Navigator.of(ctx).pop(o.value),
                  ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

/// Compact rounded "label: value ▾" button that opens a picker; the modern stand-in for a form dropdown.
class PickerChip extends StatelessWidget {
  final String? label;
  final String value;
  final IconData? icon;
  final VoidCallback onTap;
  final bool emphasized;

  const PickerChip({super.key, this.label, required this.value, this.icon, required this.onTap, this.emphasized = false});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = theme.colorScheme;
    final fg = emphasized ? c.primary : c.onSurface;
    return Material(
      color: emphasized ? c.primaryContainer : c.surfaceContainerLowest,
      shape: StadiumBorder(side: BorderSide(color: emphasized ? Colors.transparent : c.outlineVariant)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 8, 10, 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null) ...[Icon(icon, size: 18, color: fg), const SizedBox(width: 8)],
                if (label != null)
                  Text('$label  ', style: theme.textTheme.labelLarge?.copyWith(color: c.onSurfaceVariant, fontWeight: FontWeight.w500)),
                Flexible(
                  child: Text(value,
                      overflow: TextOverflow.ellipsis, style: theme.textTheme.labelLarge?.copyWith(color: fg, fontWeight: FontWeight.w700)),
                ),
                const SizedBox(width: 2),
                Icon(Icons.expand_more_rounded, size: 18, color: fg),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
