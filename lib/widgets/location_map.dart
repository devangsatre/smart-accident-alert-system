import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../models/location_sample.dart';

/// The interactive map on the Location screen.
///
/// Renders exactly one thing: where the driver is right now. There is no
/// route, no history and no other driver's pin, because this phase has no
/// business showing any of those - a map that could display a second person's
/// position is a privacy problem, not a feature.
///
/// Tiles come from OpenStreetMap, which needs no API key. That choice is
/// deliberate: a keyed provider would mean a secret shipped inside the APK,
/// which is exactly what the project rules forbid. OpenStreetMap's tile usage
/// policy does require an accurate `User-Agent`, which is why
/// [_userAgentPackageName] is set to the real application id rather than left
/// at the plugin's `unknown` default.
///
/// Follows the driver's position as new fixes arrive, but stops following as
/// soon as they drag the map themselves - a map that yanks itself back to the
/// device every five seconds is unusable when you are trying to look at the
/// road you just came from. The recenter button turns following back on.
class LocationMap extends StatefulWidget {
  /// Creates the map.
  const LocationMap({super.key, required this.fix, this.tileProvider});

  /// The position to show the marker at, or null when there is no fix.
  ///
  /// Null is a real state, not an error: the driver may not have granted
  /// permission yet, or the last attempt may have failed. The empty state
  /// below says so instead of leaving a blank rectangle.
  final LocationSample? fix;

  /// Loads the base map images.
  ///
  /// Null in the app, which means `flutter_map`'s own network provider. It
  /// exists as a seam because a widget test has no network and no business
  /// making real tile requests; a test passes a provider that returns a
  /// transparent pixel, so the map still lays out and the marker can be
  /// asserted on.
  final TileProvider? tileProvider;

  @override
  State<LocationMap> createState() => _LocationMapState();
}

class _LocationMapState extends State<LocationMap> {
  /// Height of the map area.
  ///
  /// Fixed rather than `Expanded` because the map sits in a scrolling list
  /// with the coordinate card below it; 280 px shows roughly a kilometre
  /// across at [_zoomWhenFollowing], which is enough to recognise a junction.
  static const double _mapHeight = 280;

  /// Zoom used on first display and when the driver taps recenter.
  ///
  /// 16 is street level: individual buildings and road names are legible,
  /// which is what someone passing an address on to an ambulance needs.
  static const double _zoomWhenFollowing = 16;

  /// Bounds the driver can zoom out to and in to.
  ///
  /// The lower bound stops them zooming out into a grey world map and losing
  /// the marker; the upper bound is OpenStreetMap's own tile limit.
  static const double _minZoom = 2;
  static const double _maxZoom = 19;

  /// Side length of the current-position marker.
  static const double _markerSize = 28;

  /// Tile template. No `{s}` subdomain: OpenStreetMap's policy now asks
  /// clients to call the main host directly.
  static const String _tileUrlTemplate =
      'https://tile.openstreetmap.org/{z}/{x}/{y}.png';

  /// Sent as the tile requests' `User-Agent`, required by OpenStreetMap's tile
  /// usage policy.
  ///
  /// Matches `applicationId` in `android/app/build.gradle.kts`.
  static const String _userAgentPackageName =
      'com.byteforce.accident_alert_app';

  final MapController _mapController = MapController();

  /// Whether new fixes should move the camera.
  ///
  /// Starts true so the first fix is centred. Cleared when the driver drags
  /// the map, restored by the recenter button.
  bool _isFollowing = true;

  /// Whether [FlutterMap] has attached to [_mapController].
  ///
  /// Moving the camera before the map has laid out throws, and a fix can
  /// arrive in that window, so the flag gates every programmatic move.
  bool _isMapReady = false;

  @override
  void didUpdateWidget(LocationMap oldWidget) {
    super.didUpdateWidget(oldWidget);

    final LocationSample? fix = widget.fix;

    if (fix == null || !_isMapReady || !_isFollowing) {
      return;
    }

    final LocationSample? previous = oldWidget.fix;

    // Only move when the coordinates actually changed. The screen rebuilds
    // this widget on every timer tick, and a redundant move would cancel a
    // zoom the driver had just started.
    if (previous != null &&
        previous.latitude == fix.latitude &&
        previous.longitude == fix.longitude) {
      return;
    }

    // Keep whatever zoom the driver has chosen. Forcing [_zoomWhenFollowing]
    // here would undo their zoom-in on the next timer tick, and with "Keep
    // updating" on every few seconds, that would make the map impossible to
    // zoom at all.
    _mapController.move(_latLngOf(fix), _mapController.camera.zoom);
  }

  @override
  void dispose() {
    // The map outlives its children but not this state; leaving the controller
    // undisposed leaks the tile provider's HTTP client.
    _mapController.dispose();
    super.dispose();
  }

  /// Re-centres on the newest fix and resumes following.
  ///
  /// Reads the fix from the widget rather than from a captured value so the
  /// button always jumps to the *current* position, not the one that was
  /// showing when the button was built.
  void _recenter() {
    final LocationSample? fix = widget.fix;

    if (fix == null || !_isMapReady) {
      return;
    }

    setState(() => _isFollowing = true);
    _mapController.move(_latLngOf(fix), _zoomWhenFollowing);
  }

  static LatLng _latLngOf(LocationSample fix) =>
      LatLng(fix.latitude, fix.longitude);

  @override
  Widget build(BuildContext context) {
    final LocationSample? fix = widget.fix;

    if (fix == null) {
      return _buildEmptyState(context);
    }

    return _buildMap(context, fix);
  }

  /// Shown when there is nothing to put a marker at.
  ///
  /// The same height as the map so the page does not jump when a fix arrives,
  /// and worded to point at the action that would fill it rather than just
  /// stating that the map is empty.
  Widget _buildEmptyState(BuildContext context) {
    final ThemeData theme = Theme.of(context);

    return Container(
      height: _mapHeight,
      alignment: Alignment.center,
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(
            Icons.map_outlined,
            size: 34,
            color: theme.colorScheme.onSurfaceVariant,
          ),
          const SizedBox(height: 12),
          Text(
            'No position to show',
            textAlign: TextAlign.center,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'The map will appear here once the app has your coordinates.',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMap(BuildContext context, LocationSample fix) {
    final ThemeData theme = Theme.of(context);
    final LatLng point = _latLngOf(fix);
    final double? accuracyMeters = fix.accuracyMeters;

    return SizedBox(
      height: _mapHeight,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: Stack(
          children: <Widget>[
            FlutterMap(
              mapController: _mapController,
              options: MapOptions(
                initialCenter: point,
                initialZoom: _zoomWhenFollowing,
                minZoom: _minZoom,
                maxZoom: _maxZoom,
                backgroundColor: theme.colorScheme.surfaceContainerHighest,
                // Rotation is disabled: a rotated map makes the coordinates
                // hard to match against a street sign, and one finger can
                // rotate it by accident while scrolling the page.
                interactionOptions: const InteractionOptions(
                  flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
                ),
                onMapReady: () => _isMapReady = true,
                onPositionChanged: (MapCamera camera, bool hasGesture) {
                  // A gesture is the driver taking control; stop following
                  // until they ask for it back.
                  if (hasGesture && _isFollowing) {
                    setState(() => _isFollowing = false);
                  }
                },
              ),
              children: <Widget>[
                TileLayer(
                  urlTemplate: _tileUrlTemplate,
                  userAgentPackageName: _userAgentPackageName,
                  maxNativeZoom: _maxZoom.toInt(),
                  // No fade-in: an animated entry per tile is a distraction on
                  // a screen being read in a hurry, and it keeps the map from
                  // ever reaching a settled state in a widget test.
                  tileDisplay: const TileDisplay.instantaneous(),
                  tileProvider: widget.tileProvider,
                ),

                // The accuracy radius, drawn in metres so it means something:
                // a 5 m ring reads as "this exact junction", a 500 m one reads
                // as "somewhere in this area", which is the honest message.
                // Skipped when the device did not report accuracy, rather than
                // drawn at zero or guessed.
                if (accuracyMeters != null && accuracyMeters > 0)
                  CircleLayer(
                    circles: <CircleMarker>[
                      CircleMarker(
                        point: point,
                        radius: accuracyMeters,
                        useRadiusInMeter: true,
                        color: theme.colorScheme.primary.withValues(
                          alpha: 0.12,
                        ),
                        borderColor: theme.colorScheme.primary.withValues(
                          alpha: 0.45,
                        ),
                        borderStrokeWidth: 1,
                      ),
                    ],
                  ),

                MarkerLayer(
                  markers: <Marker>[
                    Marker(
                      point: point,
                      width: _markerSize,
                      height: _markerSize,
                      child: _CurrentPositionMarker(
                        size: _markerSize,
                        color: theme.colorScheme.primary,
                      ),
                    ),
                  ],
                ),
              ],
            ),

            // Attribution is a licence requirement of the tile provider, not
            // decoration. Kept small and out of the way in the corner so it
            // does not compete with the marker.
            Positioned(
              left: 8,
              bottom: 6,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: theme.colorScheme.surface.withValues(alpha: 0.8),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  child: Text(
                    '© OpenStreetMap',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
            ),

            Positioned(
              right: 12,
              bottom: 12,
              child: FloatingActionButton.small(
                // No hero animation: the screen is pushed from a list, and two
                // FABs sharing the default tag would fight over the transition.
                heroTag: null,
                onPressed: _recenter,
                tooltip: 'Return to my position',
                child: const Icon(Icons.my_location),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The "you are here" dot.
///
/// A ringed dot rather than a teardrop pin on purpose: it is concentric with
/// the accuracy circle, so a poor fix *looks* poor - the dot sits inside a big
/// ring instead of pointing at a spot it cannot actually resolve.
class _CurrentPositionMarker extends StatelessWidget {
  const _CurrentPositionMarker({required this.size, required this.color});

  /// Side length of the dot.
  final double size;

  /// Fill colour, taken from the theme so it matches the rest of the screen.
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        // The white ring is what makes the dot readable over dark map shading
        // and label text alike.
        border: Border.all(color: Colors.white, width: 3),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.3),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
    );
  }
}
