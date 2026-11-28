import 'package:flutter/material.dart';

/// Stand-in for a destination that a later phase will build.
///
/// The dashboard links every eventual destination so the navigation shape is
/// settled early, but sensors, GPS, alerting, history and profile editing are
/// out of scope for now. This screen says so plainly rather than pretending to
/// be a working page or silently doing nothing when tapped.
class FeaturePlaceholderScreen extends StatelessWidget {
  const FeaturePlaceholderScreen({
    super.key,
    required this.title,
    required this.icon,
    required this.summary,
    required this.plannedFor,
  });

  /// Shown in the app bar and as the heading.
  final String title;

  /// Glyph matching the dashboard entry.
  final IconData icon;

  /// One sentence on what this destination will eventually do.
  final String summary;

  /// Which phase builds it, for example `Phase 5`.
  final String plannedFor;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 72,
                  height: 72,
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surfaceContainerHighest,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    icon,
                    size: 34,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 24),
                Text(
                  'Not built yet',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  summary,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 20),
                Chip(
                  avatar: const Icon(Icons.schedule, size: 18),
                  label: Text('Planned for $plannedFor'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
