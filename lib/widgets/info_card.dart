import 'package:flutter/material.dart';

/// A titled card grouping related label/value pairs.
///
/// The home screen is a diagnostics view, so it is mostly lists of facts. This
/// keeps that layout in one place instead of nested `Column`s per section.
class InfoCard extends StatelessWidget {
  const InfoCard({
    super.key,
    required this.title,
    required this.icon,
    required this.rows,
  });

  /// Section heading, for example `This device`.
  final String title;

  /// Icon shown before the heading.
  final IconData icon;

  /// The label/value pairs in this section.
  final List<InfoRow> rows;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);

    return Card(
      elevation: 0,
      color: theme.colorScheme.surfaceContainerHighest,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 20, color: theme.colorScheme.primary),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    title,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            ...rows,
          ],
        ),
      ),
    );
  }
}

/// One label/value pair inside an [InfoCard].
class InfoRow extends StatelessWidget {
  const InfoRow({
    super.key,
    required this.label,
    required this.value,
    this.selectable = false,
  });

  /// Short caption, rendered in upper case.
  final String label;

  /// The value itself.
  final String value;

  /// Whether the value can be selected and copied.
  ///
  /// Used for long values a driver may need to quote, such as the device id
  /// or a JWT.
  final bool selectable;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);

    final TextStyle? labelStyle = theme.textTheme.labelMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
      letterSpacing: 0.4,
    );

    final TextStyle? valueStyle = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurface,
    );

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label.toUpperCase(), style: labelStyle),
          const SizedBox(height: 4),
          if (selectable)
            SelectableText(value, style: valueStyle)
          else
            Text(value, style: valueStyle),
        ],
      ),
    );
  }
}
