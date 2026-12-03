import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';

import '../app_services.dart';
import '../controllers/accident_history_controller.dart';
import '../models/accident_history_entry.dart';
import '../widgets/accident_history_card.dart';
import 'accident_detail_screen.dart';

/// The driver's past accidents, read from the backend.
///
/// Replaces the Phase 1 placeholder. Five states, all reachable and all shown:
/// loading, the list, an empty log, a failed read with a retry, and a session
/// that has expired (which offers sign-in advice instead of a retry that could
/// not work).
///
/// The list is what the backend returned, in the backend's own order - the
/// repository query sorts by `detectedAt` descending, so newest is first and
/// this screen does not re-sort. Re-ordering here would let the app disagree
/// with the server about the driver's own history.
class AccidentHistoryScreen extends StatefulWidget {
  /// Creates the screen for the signed-in driver.
  const AccidentHistoryScreen({
    super.key,
    required this.services,
    required this.driverId,
    this.tileProvider,
  });

  /// Shared app objects, supplied by the home screen.
  final AppServices services;

  /// The signed-in driver, taken from the session - never typed by the user.
  final int driverId;

  /// Loads the detail screen's map tiles.
  ///
  /// Passed straight through to the detail screen so a widget test can open the
  /// map without the network. Null in the app.
  final TileProvider? tileProvider;

  @override
  State<AccidentHistoryScreen> createState() => _AccidentHistoryScreenState();
}

class _AccidentHistoryScreenState extends State<AccidentHistoryScreen> {
  late final AccidentHistoryController _controller;

  @override
  void initState() {
    super.initState();

    _controller = AccidentHistoryController(
      service: widget.services.accidentHistoryService,
      driverId: widget.driverId,
    )..addListener(_onChanged);

    _controller.load();
  }

  @override
  void dispose() {
    _controller.removeListener(_onChanged);
    _controller.dispose();
    super.dispose();
  }

  /// Rebuilds when the controller has something new to say.
  void _onChanged() {
    if (!mounted) {
      return;
    }
    setState(() {});
  }

  /// Opens the detail screen for one row.
  ///
  /// The entry is passed whole rather than re-fetched by id: the history call
  /// already returned every field the detail screen shows, and a second request
  /// would only add a way for the two to disagree.
  void _openDetail(AccidentHistoryEntry entry) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => AccidentDetailScreen(
          entry: entry,
          tileProvider: widget.tileProvider,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Accident history'),
        actions: <Widget>[
          // A refresh in the bar as well as pull-to-refresh: the list can be
          // longer than a screen, and the gesture is not discoverable when the
          // driver is looking at a full list.
          IconButton(
            onPressed: _controller.isLoading ? null : _controller.load,
            tooltip: 'Refresh history',
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: SafeArea(child: _buildBody()),
    );
  }

  Widget _buildBody() {
    // First load: nothing has been read yet, so a spinner is the honest thing
    // to show. A refresh over an existing list does not blank it.
    if (!_controller.hasLoaded && _controller.isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    // A failed first load has no rows to fall back on, so the error takes the
    // whole screen and offers a retry.
    if (_controller.hasError && _controller.entries.isEmpty) {
      return _buildError();
    }

    if (_controller.isEmpty) {
      return _buildEmpty();
    }

    return RefreshIndicator(
      onRefresh: _controller.load,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
        children: <Widget>[
          Text(
            '${_controller.entries.length} '
            '${_controller.entries.length == 1 ? 'accident' : 'accidents'} '
            'on record',
            style: Theme.of(context).textTheme.labelLarge?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 14),

          // A refresh that failed on top of a good list keeps the rows and
          // says so, rather than replacing them with an error page.
          if (_controller.hasError) _buildInlineError(),

          ..._controller.entries.map(
            (AccidentHistoryEntry entry) => AccidentHistoryCard(
              entry: entry,
              onTap: () => _openDetail(entry),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmpty() {
    final ThemeData theme = Theme.of(context);

    // Still a scrollable inside a RefreshIndicator, so the pull-to-refresh
    // gesture works on an empty log too - a driver who has just had an accident
    // may pull down expecting it to appear.
    return RefreshIndicator(
      onRefresh: _controller.load,
      child: ListView(
        padding: const EdgeInsets.all(28),
        physics: const AlwaysScrollableScrollPhysics(),
        children: <Widget>[
          const SizedBox(height: 80),
          Icon(
            Icons.history_outlined,
            size: 56,
            color: theme.colorScheme.onSurfaceVariant,
          ),
          const SizedBox(height: 18),
          Text(
            'No accident history found.',
            textAlign: TextAlign.center,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Accidents the app reports while you are signed in will appear '
            'here, newest first.',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 24),
          Center(
            child: OutlinedButton.icon(
              onPressed: _controller.load,
              icon: const Icon(Icons.refresh),
              label: const Text('Refresh'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildError() {
    final ThemeData theme = Theme.of(context);
    final String message =
        _controller.error?.message ?? 'The history could not be loaded.';

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(
              _controller.requiresSignIn
                  ? Icons.lock_outline
                  : Icons.cloud_off_outlined,
              size: 56,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: 18),
            Text(
              _controller.requiresSignIn
                  ? 'Your session has expired'
                  : 'Could not load your accident history',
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

            // A rejected token cannot be fixed by asking again, so the only
            // offer is back to the dashboard, where sign-out lives. Everything
            // else is retryable.
            if (_controller.requiresSignIn)
              FilledButton(
                onPressed: () => Navigator.of(context).maybePop(),
                child: const Text('Back to dashboard'),
              )
            else
              FilledButton(
                onPressed: _controller.load,
                child: const Text('Retry'),
              ),
          ],
        ),
      ),
    );
  }

  /// The banner shown above a list that survived a failed refresh.
  Widget _buildInlineError() {
    final ThemeData theme = Theme.of(context);

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.colorScheme.errorContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(
            Icons.error_outline,
            size: 20,
            color: theme.colorScheme.onErrorContainer,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Could not refresh. Showing the last history loaded.\n'
              '${_controller.error?.message ?? ''}',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onErrorContainer,
              ),
            ),
          ),
          TextButton(onPressed: _controller.load, child: const Text('Retry')),
        ],
      ),
    );
  }
}
