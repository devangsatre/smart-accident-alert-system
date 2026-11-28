import 'package:flutter/material.dart';

import '../models/emergency_contact.dart';

/// One emergency contact, shown on the contacts screen.
///
/// The card answers the three questions that matter about a contact: who they
/// are, how to reach them, and when they get told relative to the others -
/// which is what [EmergencyContact.priority] means on the backend.
class EmergencyContactCard extends StatelessWidget {
  const EmergencyContactCard({
    super.key,
    required this.contact,
    required this.onRemove,
    this.isRemoving = false,
  });

  /// The contact to render.
  final EmergencyContact contact;

  /// Called when the driver asks to remove this contact. Confirming is the
  /// caller's job, because it owns the dialog and the request.
  final VoidCallback onRemove;

  /// True while this contact's delete request is in flight, which disables the
  /// button and shows a spinner in its place.
  final bool isRemoving;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);

    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 12),
      color: theme.colorScheme.surfaceContainerHighest,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 8, 14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CircleAvatar(
              radius: 22,
              backgroundColor: theme.colorScheme.primaryContainer,
              child: Text(
                _initials(contact.contactName),
                style: theme.textTheme.titleMedium?.copyWith(
                  color: theme.colorScheme.onPrimaryContainer,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    contact.contactName,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    contact.formattedPhone,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  if (contact.contactEmail != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      contact.contactEmail!,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      Chip(
                        visualDensity: VisualDensity.compact,
                        avatar: const Icon(
                          Icons.notifications_active,
                          size: 16,
                        ),
                        label: Text('Priority ${contact.priority}'),
                      ),
                      if (contact.relationship != null)
                        Chip(
                          visualDensity: VisualDensity.compact,
                          avatar: const Icon(Icons.people_outline, size: 16),
                          label: Text(contact.relationship!),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            if (isRemoving)
              const Padding(
                padding: EdgeInsets.all(12),
                child: SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2.5),
                ),
              )
            else
              IconButton(
                onPressed: onRemove,
                icon: const Icon(Icons.delete_outline),
                tooltip: 'Remove ${contact.contactName}',
              ),
          ],
        ),
      ),
    );
  }

  /// Up to two initials, so the avatar is recognisable at a glance.
  static String _initials(String name) {
    final List<String> parts = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((String part) => part.isNotEmpty)
        .toList();

    if (parts.isEmpty) {
      return '?';
    }
    if (parts.length == 1) {
      return parts.first.substring(0, 1).toUpperCase();
    }

    return (parts.first.substring(0, 1) + parts[1].substring(0, 1))
        .toUpperCase();
  }
}
