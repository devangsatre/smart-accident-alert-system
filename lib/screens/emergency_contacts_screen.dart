import 'package:flutter/material.dart';

import '../app_services.dart';
import '../models/api_exception.dart';
import '../models/emergency_contact.dart';
import '../widgets/emergency_contact_card.dart';
import 'add_emergency_contact_screen.dart';

/// The driver's emergency contacts: who gets told when they cannot respond.
///
/// Four states, all reachable and all shown: loading, the list, an empty
/// address book, and a failure that can be retried. The backend only ever
/// returns **active** contacts for the signed-in driver, so there is nothing
/// to filter here.
///
/// Adding and removing go through [EmergencyContactService]; this screen owns
/// the presentation and the "are you sure" question, not the HTTP.
class EmergencyContactsScreen extends StatefulWidget {
  const EmergencyContactsScreen({
    super.key,
    required this.services,
    required this.driverId,
  });

  /// Shared app objects, supplied by the home screen.
  final AppServices services;

  /// The signed-in driver, taken from the session - never typed by the user.
  final int driverId;

  @override
  State<EmergencyContactsScreen> createState() =>
      _EmergencyContactsScreenState();
}

class _EmergencyContactsScreenState extends State<EmergencyContactsScreen> {
  bool _isLoading = true;
  String? _errorMessage;
  List<EmergencyContact> _contacts = const <EmergencyContact>[];

  /// Ids whose delete request is in flight, so their card can show progress
  /// and refuse a second tap.
  final Set<int> _removingIds = <int>{};

  @override
  void initState() {
    super.initState();
    _loadContacts();
  }

  Future<void> _loadContacts() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final List<EmergencyContact> contacts = await widget
          .services
          .emergencyContactService
          .contactsFor(widget.driverId);

      if (!mounted) {
        return;
      }

      setState(() {
        _contacts = contacts;
        _isLoading = false;
      });
    } on ApiException catch (error) {
      if (!mounted) {
        return;
      }

      setState(() {
        _isLoading = false;
        _errorMessage = error.message;
      });
    }
  }

  /// Opens the add form and folds the created contact into the list.
  ///
  /// The list is not re-fetched: the add response is the row the backend
  /// stored, so shown as-is it cannot disagree with the server.
  Future<void> _addContact() async {
    final EmergencyContact? created = await Navigator.of(context)
        .push<EmergencyContact>(
          MaterialPageRoute<EmergencyContact>(
            builder: (_) => AddEmergencyContactScreen(
              services: widget.services,
              driverId: widget.driverId,
            ),
          ),
        );

    if (!mounted || created == null) {
      return;
    }

    setState(() {
      _contacts = _sortedByPriority(<EmergencyContact>[..._contacts, created]);
    });

    _showMessage('${created.contactName} added.');
  }

  /// Asks, then deletes permanently.
  Future<void> _confirmRemove(EmergencyContact contact) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: const Text('Remove contact?'),
        content: Text(
          '${contact.contactName} will no longer be told if you have an '
          'accident.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) {
      return;
    }

    setState(() => _removingIds.add(contact.id));

    try {
      await widget.services.emergencyContactService.remove(contact.id);

      if (!mounted) {
        return;
      }

      setState(() {
        _contacts = _contacts
            .where((EmergencyContact other) => other.id != contact.id)
            .toList(growable: false);
        _removingIds.remove(contact.id);
      });

      _showMessage('${contact.contactName} removed.');
    } on ApiException catch (error) {
      if (!mounted) {
        return;
      }

      setState(() => _removingIds.remove(contact.id));
      _showMessage(error.message);
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  /// The backend orders by priority; keeping that order after an add means the
  /// list does not reshuffle on the next refresh.
  static List<EmergencyContact> _sortedByPriority(
    List<EmergencyContact> contacts,
  ) {
    return contacts..sort(
      (EmergencyContact a, EmergencyContact b) =>
          a.priority.compareTo(b.priority),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Emergency contacts')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _addContact,
        icon: const Icon(Icons.person_add_alt),
        label: const Text('Add contact'),
      ),
      body: SafeArea(child: _buildBody()),
    );
  }

  Widget _buildBody() {
    if (_isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    final String? errorMessage = _errorMessage;
    if (errorMessage != null) {
      return _buildError(errorMessage);
    }

    if (_contacts.isEmpty) {
      return _buildEmpty();
    }

    return RefreshIndicator(
      onRefresh: _loadContacts,
      child: ListView.builder(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 96),
        itemCount: _contacts.length,
        itemBuilder: (BuildContext context, int index) {
          final EmergencyContact contact = _contacts[index];

          return EmergencyContactCard(
            contact: contact,
            isRemoving: _removingIds.contains(contact.id),
            onRemove: () => _confirmRemove(contact),
          );
        },
      ),
    );
  }

  Widget _buildError(String message) {
    final ThemeData theme = Theme.of(context);

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.cloud_off_outlined,
              size: 56,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: 18),
            Text(
              'Could not load your contacts',
              textAlign: TextAlign.center,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              message,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 24),
            FilledButton(onPressed: _loadContacts, child: const Text('Retry')),
          ],
        ),
      ),
    );
  }

  Widget _buildEmpty() {
    final ThemeData theme = Theme.of(context);

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.contacts_outlined,
              size: 56,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: 18),
            Text(
              'No emergency contacts yet',
              textAlign: TextAlign.center,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Add the people who should be told if you have an accident and '
              'cannot answer. The first one is contacted first.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: _addContact,
              icon: const Icon(Icons.person_add_alt),
              label: const Text('Add your first contact'),
            ),
          ],
        ),
      ),
    );
  }
}
