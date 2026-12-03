import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

/// A read-only map showing where one past accident happened.
///
/// Deliberately not `LocationMap`: that widget follows the driver's live
/// position, has a recenter button and draws an accuracy ring, all of which
/// would be wrong here. This map shows one fixed point from the database, so
/// the only interaction is the map's own pan and zoom.
///
/// Tiles come from OpenStreetMap for the same reason `LocationMap` uses it: no
/// API key means no secret shipped inside the APK. [tileProvider] is the seam a
/// widget test uses to serve a transparent pixel instead of making network
/// requests.
class AccidentLocationMap extends StatelessWidget {
  /// Creates the map centred on [latitude]/[longitude].
  const AccidentLocationMap({
    super.key,
    required this.latitude,
    required this.longitude,
    this.tileProvider,
    this.caption,
  });

  /// Latitude of the recorded accident.
  final double latitude;

  /// Longitude of the recorded accident.
  final double longitude;

  /// Loads the base tiles. Null in the app, which means real network tiles.
  final TileProvider? tileProvider;

  /// Optional place name drawn over the map, such as the stored address.
  final String? caption;

  /// Height of the map area. Shorter than the location screen's 280 px: this
  /// map is one fact on a scrolling detail page, not the main event.
  static const double _mapHeight = 220;

  /// Street-level zoom. 16 puts road names and junctions on screen, which is
  /// what makes a crash location recognisable.
  static const double _zoom = 16;

  static const double _minZoom = 2;
  static const double _maxZoom = 19;
  static const double _markerSize = 30;

  /// Same tile template and application id as `LocationMap`; see that class
  /// for why the `User-Agent` is set explicitly.
  static const String _tileUrlTemplate =
      'https://tile.openstreetmap.org/{z}/{x}/{y}.png';
  static const String _userAgentPackageName =
      'com.byteforce.accident_alert_app';

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final LatLng point = LatLng(latitude, longitude);
    final String? captionText = caption;

    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: SizedBox(
        height: _mapHeight,
        child: Stack(
          children: <Widget>[
            FlutterMap(
              options: MapOptions(
                initialCenter: point,
                initialZoom: _zoom,
                minZoom: _minZoom,
                maxZoom: _maxZoom,
                backgroundColor: theme.colorScheme.surfaceContainerHighest,
                // Rotation off: a rotated map makes a coordinate hard to match
                // against a street sign, and this page is read for exactly
                // that.
                interactionOptions: const InteractionOptions(
                  flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
                ),
              ),
              children: <Widget>[
                TileLayer(
                  urlTemplate: _tileUrlTemplate,
                  userAgentPackageName: _userAgentPackageName,
                  maxNativeZoom: _maxZoom.toInt(),
                  tileDisplay: const TileDisplay.instantaneous(),
                  tileProvider: tileProvider,
                ),
                MarkerLayer(
                  markers: <Marker>[
                    Marker(
                      point: point,
                      width: _markerSize,
                      height: _markerSize,
                      child: _AccidentMarker(
                        size: _markerSize,
                        color: theme.colorScheme.error,
                      ),
                    ),
                  ],
                ),
              ],
            ),
            if (captionText != null)
              Positioned(
                left: 8,
                top: 8,
                right: 8,
                child: _MapCaption(text: captionText),
              ),
            const Positioned(left: 8, bottom: 6, child: _MapAttribution()),
          ],
        ),
      ),
    );
  }
}

/// The optional place name drawn over the map.
class _MapCaption extends StatelessWidget {
  const _MapCaption({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);

    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.colorScheme.surface.withValues(alpha: 0.9),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        child: Text(
          text,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.labelMedium?.copyWith(
            color: theme.colorScheme.onSurface,
          ),
        ),
      ),
    );
  }
}

/// The tile provider's attribution - a licensing requirement, not decoration.
class _MapAttribution extends StatelessWidget {
  const _MapAttribution();

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);

    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.colorScheme.surface.withValues(alpha: 0.8),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        child: Text(
          '\u00a9 OpenStreetMap',
          style: theme.textTheme.labelSmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

/// The crash marker.
///
/// A crash glyph rather than the "you are here" dot `LocationMap` uses: this
/// marks something that has already happened, and the shape should not suggest
/// the driver is standing there.
class _AccidentMarker extends StatelessWidget {
  const _AccidentMarker({required this.size, required this.color});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: 3),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.3),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Icon(Icons.car_crash, size: size * 0.5, color: Colors.white),
    );
  }
}
