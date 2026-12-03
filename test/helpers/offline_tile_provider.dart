import 'package:flutter/widgets.dart';
import 'package:flutter_map/flutter_map.dart';

/// A [TileProvider] that returns a transparent pixel instead of fetching.
///
/// A widget test has no network, and a map making real tile requests would be
/// slow, flaky and dependent on OpenStreetMap's availability. Returning
/// [TileProvider.transparentImage] keeps `flutter_map`'s layout, marker
/// projection and gesture handling fully exercised - only the pixels are
/// missing, which is exactly the part a test does not care about.
class OfflineTileProvider extends TileProvider {
  /// How many tiles were requested.
  ///
  /// Lets a test assert the tile layer really built, rather than the map
  /// having short-circuited to an error state.
  int requestedTiles = 0;

  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) {
    requestedTiles++;
    return MemoryImage(TileProvider.transparentImage);
  }
}
