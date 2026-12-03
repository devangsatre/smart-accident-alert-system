import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

import 'package:accident_alert_app/models/location_sample.dart';
import 'package:accident_alert_app/widgets/location_map.dart';

import '../helpers/fake_location_source.dart';
import '../helpers/offline_tile_provider.dart';

/// Wraps the map in the smallest app that gives it a theme and a direction.
Widget wrap({LocationSample? fix, OfflineTileProvider? tiles}) {
  return MaterialApp(
    home: Scaffold(
      body: LocationMap(fix: fix, tileProvider: tiles ?? OfflineTileProvider()),
    ),
  );
}

/// Pumps a couple of frames so `flutter_map` can lay out and call `onMapReady`.
///
/// Not `pumpAndSettle`: the map keeps a `RepaintBoundary` and a ticker alive,
/// so there is no "settled" state to wait for.
Future<void> settleMap(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
  await tester.pump(const Duration(milliseconds: 50));
}

void main() {
  testWidgets('with no fix it explains itself instead of showing a map', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(wrap());

    expect(find.text('No position to show'), findsOneWidget);
    expect(find.byType(FlutterMap), findsNothing);
    expect(find.byType(MarkerLayer), findsNothing);
  });

  testWidgets(
    'the empty state keeps the map height so the page does not jump',
    (WidgetTester tester) async {
      await tester.pumpWidget(wrap(fix: sampleLocationSample()));
      await settleMap(tester);
      final double withFix = tester.getSize(find.byType(FlutterMap)).height;

      await tester.pumpWidget(wrap());
      await tester.pump();

      // Compare against the empty container, which is the ancestor `Container`
      // holding the empty-state copy.
      final double withoutFix = tester
          .getSize(
            find
                .ancestor(
                  of: find.text('No position to show'),
                  matching: find.byType(Container),
                )
                .first,
          )
          .height;

      expect(withoutFix, withFix);
    },
  );

  testWidgets('with a fix it shows the map, a marker and the attribution', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(wrap(fix: sampleLocationSample()));
    await settleMap(tester);

    expect(find.byType(FlutterMap), findsOneWidget);
    expect(find.byType(MarkerLayer), findsOneWidget);
    expect(find.byType(CircleLayer), findsOneWidget);
    expect(find.text('© OpenStreetMap'), findsOneWidget);
  });

  testWidgets('the marker sits at the fix coordinates', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(wrap(fix: sampleLocationSample()));
    await settleMap(tester);

    final MarkerLayer layer = tester.widget<MarkerLayer>(
      find.byType(MarkerLayer),
    );

    expect(layer.markers, hasLength(1));
    expect(layer.markers.single.point.latitude, closeTo(19.8762, 1e-9));
    expect(layer.markers.single.point.longitude, closeTo(75.3433, 1e-9));
  });

  testWidgets('the accuracy circle uses metres, not a guessed pixel radius', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      wrap(fix: sampleLocationSample(accuracyMeters: 42)),
    );
    await settleMap(tester);

    final CircleLayer layer = tester.widget<CircleLayer>(
      find.byType(CircleLayer),
    );

    expect(layer.circles, hasLength(1));
    expect(layer.circles.single.radius, 42);
    expect(layer.circles.single.useRadiusInMeter, isTrue);
  });

  testWidgets('no accuracy circle is drawn when accuracy was not reported', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      wrap(fix: sampleLocationSample(accuracyMeters: null)),
    );
    await settleMap(tester);

    expect(find.byType(CircleLayer), findsNothing);
    expect(find.byType(MarkerLayer), findsOneWidget);
  });

  testWidgets('the tiles are requested through the injected provider', (
    WidgetTester tester,
  ) async {
    final OfflineTileProvider tiles = OfflineTileProvider();

    await tester.pumpWidget(wrap(fix: sampleLocationSample(), tiles: tiles));
    await settleMap(tester);

    expect(tiles.requestedTiles, greaterThan(0));
  });

  testWidgets('the map offers a recenter button', (WidgetTester tester) async {
    await tester.pumpWidget(wrap(fix: sampleLocationSample()));
    await settleMap(tester);

    expect(find.byTooltip('Return to my position'), findsOneWidget);
  });

  testWidgets('tapping recenter does not throw and keeps the marker', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(wrap(fix: sampleLocationSample()));
    await settleMap(tester);

    await tester.tap(find.byTooltip('Return to my position'));
    await settleMap(tester);

    // A crash here would be the `MapController` being used before the map was
    // ready, which is the one ordering bug this widget has to guard against.
    expect(tester.takeException(), isNull);
    expect(find.byType(MarkerLayer), findsOneWidget);
  });

  testWidgets('a moved fix relocates the marker', (WidgetTester tester) async {
    await tester.pumpWidget(wrap(fix: sampleLocationSample()));
    await settleMap(tester);

    await tester.pumpWidget(
      wrap(fix: sampleLocationSample(latitude: 19.9, longitude: 75.4)),
    );
    await settleMap(tester);

    final MarkerLayer layer = tester.widget<MarkerLayer>(
      find.byType(MarkerLayer),
    );

    expect(layer.markers.single.point.latitude, closeTo(19.9, 1e-9));
    expect(layer.markers.single.point.longitude, closeTo(75.4, 1e-9));
  });

  testWidgets('a new fix keeps the zoom the driver chose', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(wrap(fix: sampleLocationSample()));
    await settleMap(tester);

    // Stands in for a pinch-in: a programmatic move reports `hasGesture` as
    // false, so the widget stays in following mode - which is exactly the
    // situation a driver is in after zooming while "Keep updating" is on.
    final MapController controller = tester
        .widget<FlutterMap>(find.byType(FlutterMap))
        .mapController!;
    controller.move(const LatLng(19.8762, 75.3433), 12);
    await settleMap(tester);

    await tester.pumpWidget(
      wrap(fix: sampleLocationSample(latitude: 19.9, longitude: 75.4)),
    );
    await settleMap(tester);

    expect(controller.camera.zoom, closeTo(12, 0.01));
    expect(controller.camera.center.latitude, closeTo(19.9, 1e-9));
  });
}
