import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:ph_analyzer/screens/measurement_selector.dart';
import 'package:ph_analyzer/screens/rf_capture_screen.dart';
import 'package:ph_analyzer/screens/rf_measurement_screen.dart';
import 'package:ph_analyzer/services/measurement_photo_picker.dart';
import 'package:ph_analyzer/services/rf_calculator.dart';
import 'package:ph_analyzer/services/rf_detector.dart';

void main() {
  test('Rf is a projection along the lane, including for a rotated photo', () {
    expect(
      calculateRf(
        origin: (x: 20, y: 30),
        front: (x: 60, y: 70),
        band: (x: 34, y: 36),
      ),
      closeTo(.25, 1e-10),
    );
    expect(
      calculateRf(
        origin: (x: 4, y: 10),
        front: (x: 4, y: 0),
        band: (x: 4, y: 4),
      ),
      .6,
    );
    expect(
      calculateRf(
        origin: (x: 4, y: 10),
        front: (x: 4, y: 10),
        band: (x: 4, y: 4),
      ),
      isNull,
    );
    expect(
      calculateRf(
        origin: (x: 4, y: 10),
        front: (x: 4, y: 5),
        band: (x: 4, y: 4),
      ),
      isNull,
    );
  });

  test('estimates one visible-light lane from a large photo', () {
    final photo = img.copyResize(_chromatogram(), width: 900, height: 1200);
    final lane = detectRfLanes(photo).single;
    expect(lane.bands.single.x, closeTo(450, 4));
    expect(lane.bands.single.y, closeTo(600, 4));
    expect(_rf(lane, lane.bands.single), closeTo(.50, .03));
  });

  test('detects dark and fluorescent UV bands on a tilted, uneven plate', () {
    final lanes = detectRfLanes(_chromatogram(uv: true, slope: .16));
    expect(lanes, hasLength(2));
    expect(lanes.first.bands, hasLength(2));
    expect(lanes.last.bands, hasLength(1));
    expect(_rf(lanes.first, lanes.first.bands.first), closeTo(.25, .03));
    expect(_rf(lanes.first, lanes.first.bands.last), closeTo(.65, .03));
    expect(_rf(lanes.last, lanes.last.bands.single), closeTo(.50, .03));
  });

  test('finds bands without inferring an unmarked solvent front', () {
    final lane = detectRfLanes(_chromatogram(front: false)).single;
    expect(lane.origin, isNotNull);
    expect(lane.front, isNull);
    expect(lane.bands, hasLength(1));
  });

  test('keeps the origin when two solvent-front candidates are plausible', () {
    final lane = detectRfLanes(_chromatogram(extraLine: true)).single;
    expect(lane.origin, isNotNull);
    expect(lane.front, isNull);
    expect(lane.bands, hasLength(1));
  });

  test('ignores the borders of a blank plate', () {
    expect(
      detectRfLanes(_chromatogram(origin: false, front: false, bands: false)),
      isEmpty,
    );
  });

  test('combines weak interrupted reference lines across the plate', () {
    final image = _chromatogram(origin: false, front: false);
    for (var x = 36; x < 264; x++) {
      if (x % 27 >= 21) continue;
      for (final y in [80, 320]) {
        final original = image.getPixel(x, y);
        final (r, g, b) = (original.r, original.g, original.b);
        for (var dy = -1; dy <= 1; dy++) {
          image.setPixelRgb(x, y + dy, r - 13, g - 13, b - 13);
        }
      }
    }
    final lane = detectRfLanes(image).single;
    expect(_rf(lane, lane.bands.single), closeTo(.50, .025));
  });

  test('accepts an origin row of aligned ticks with a marked front', () {
    img.Image plate({required int ticks}) {
      final image = _chromatogram(origin: false, bands: false);
      for (final (index, x) in [75, 150, 225].indexed) {
        img.fillCircle(
          image,
          x: x,
          y: 200,
          radius: 9,
          color: img.ColorRgb8(190, 37, 127),
        );
        if (index < ticks) {
          img.fillCircle(
            image,
            x: x,
            y: 321,
            radius: 4,
            color: img.ColorRgb8(112, 110, 114),
          );
        }
      }
      return image;
    }

    final lanes = detectRfLanes(plate(ticks: 3));
    expect(lanes, hasLength(3));
    for (final lane in lanes) {
      expect(_rf(lane, lane.bands.single), closeTo(.50, .025));
    }
    expect(
      detectRfLanes(plate(ticks: 2)).every((lane) => lane.origin == null),
      isTrue,
    );
  });

  test('rejects source residue, image edges and small texture marks', () {
    final image = _chromatogram();
    final ink = img.ColorRgb8(70, 65, 65);
    img.drawLine(image, x1: 16, y1: 90, x2: 18, y2: 295, color: ink);
    img.fillCircle(image, x: 100, y: 316, radius: 11, color: ink);
    for (var y = 110; y < 300; y += 12) {
      img.fillCircle(image, x: 222, y: y, radius: 1, color: ink);
    }
    final lane = detectRfLanes(image).single;
    expect(_rf(lane, lane.bands.single), closeTo(.50, .025));
  });

  test('reads a sideways strip with its start at either end', () {
    final strip = _sidewaysStrip();
    for (final (image, originX, frontX) in [
      (strip, 410, 77),
      (img.flipHorizontal(img.Image.from(strip)), 69, 402),
    ]) {
      final detection = detectRfPhoto(image);
      final lane = detection.lanes.single;
      expect(lane.origin!.x, closeTo(originX, 4));
      expect(lane.front!.x, closeTo(frontX, 4));
      expect(lane.origin!.y, closeTo(94, 5));
      expect(lane.front!.y, closeTo(94, 5));
      expect(lane.bands.single.y, closeTo(94, 5));
      expect(_rf(lane, lane.bands.single), closeTo(.50, .02));
    }
  });

  test(
    'keeps starter dots on the sideways strip when the front is unclear',
    () {
      final image = _sidewaysStrip(marked: false);
      final detection = detectRfPhoto(image);
      expect(detection.lanes, isEmpty);
      final axis = detection.starterAxis!;
      expect(axis.origin.x, closeTo(410, 10));
      expect(axis.front.x, lessThan(100));
      expect(axis.origin.y, inInclusiveRange(66, 120));
      expect(axis.front.y, axis.origin.y);
    },
  );

  testWidgets('selector opens either mode and allows switching back', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: MeasurementSelector(
          recover: () async => null,
          buildPh: (_) =>
              Scaffold(appBar: AppBar(title: const Text('pH mode'))),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Rf Calculator'));
    await tester.pumpAndSettle();
    expect(find.text('Choose from gallery'), findsOneWidget);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Compare pH indicator colors'));
    await tester.pumpAndSettle();
    expect(find.text('pH mode'), findsOneWidget);
  });

  testWidgets('Rf photo recovery bypasses pH initialization', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: MeasurementSelector(
          recover: () async => const InterruptedPhoto(isRf: true),
          buildPh: (_) => throw StateError('pH initialization was called'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Rf Calculator'), findsOneWidget);
    expect(
      find.textContaining('interrupted photo could not be restored'),
      findsOneWidget,
    );
  });

  for (final source in [ImageSource.camera, ImageSource.gallery, null]) {
    testWidgets(
      '${source?.name ?? 'recovered'} photo opens with an Rf estimate',
      (tester) async {
        final directory = Directory.systemTemp.createTempSync('rf_photo_');
        addTearDown(() => directory.deleteSync(recursive: true));
        final image = _chromatogram();
        final photo = File('${directory.path}/chromatogram');
        if (source == ImageSource.camera) {
          final original = img.copyRotate(image, angle: -90);
          original.exif.imageIfd.orientation = 6;
          photo.writeAsBytesSync(img.encodeJpg(original));
        } else {
          photo.writeAsBytesSync(img.encodePng(image));
        }
        final requested = <ImageSource>[];
        await tester.runAsync(() async {
          await tester.pumpWidget(
            MaterialApp(
              home: RfCaptureScreen(
                interruptedPhoto: source == null
                    ? InterruptedPhoto(isRf: true, path: photo.path)
                    : null,
                choosePhoto: (source) async {
                  requested.add(source);
                  return photo.path;
                },
              ),
            ),
          );
          if (source != null) {
            await tester.tap(
              find.text(
                source == ImageSource.camera
                    ? 'Take photo'
                    : 'Choose from gallery',
              ),
            );
          }
          final deadline = DateTime.now().add(const Duration(seconds: 10));
          while (find.text('Review chromatogram').evaluate().isEmpty &&
              DateTime.now().isBefore(deadline)) {
            await Future<void>.delayed(const Duration(milliseconds: 20));
            await tester.pump(const Duration(milliseconds: 20));
          }
        });
        await tester.pumpAndSettle();
        expect(requested, source == null ? isEmpty : [source]);
        expect(
          tester
              .widget<RfMeasurementScreen>(find.byType(RfMeasurementScreen))
              .imageSize,
          const Size(300, 400),
        );
        expect(find.text('Band 1 · Rf 0.50'), findsOneWidget);
        expect(find.textContaining('starter'), findsNothing);
        final viewport = tester.getRect(find.byKey(const Key('rf_photo')));
        await tester.tapAt(viewport.center);
        await tester.pumpAndSettle();
        expect(find.textContaining('Band 2'), findsNothing);
        await tester.tap(find.text('View results'));
        await tester.pumpAndSettle();
        expect(find.text('Rf 0.50'), findsOneWidget);
      },
    );
  }

  testWidgets('keeps a detected band and preplaces a missing front', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(360, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final image = _chromatogram(front: false);
    await tester.pumpWidget(
      MaterialApp(
        home: RfMeasurementScreen(
          bytes: img.encodePng(image),
          imageSize: const Size(300, 400),
          detectedLanes: detectRfLanes(image),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Band 1'), findsOneWidget);
    expect(
      find.text(
        'Tap a starter label, then tap where its dot belongs on the photo.',
      ),
      findsOneWidget,
    );
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'View results'),
          )
          .onPressed,
      isNull,
    );
    await tester.tap(find.text('Solvent front · starter'));
    await tester.pumpAndSettle();
    final viewport = tester.getRect(find.byKey(const Key('rf_photo')));
    final scale = viewport.height / image.height;
    await tester.tapAt(viewport.center + Offset(0, -120 * scale));
    await tester.pumpAndSettle();
    expect(find.text('Band 1 · Rf 0.50'), findsOneWidget);
  });

  testWidgets('starts with the most complete lane nearest the middle', (
    tester,
  ) async {
    final image = _chromatogram();
    await tester.pumpWidget(
      MaterialApp(
        home: RfMeasurementScreen(
          bytes: img.encodePng(image),
          imageSize: const Size(300, 400),
          detectedLanes: const [
            (
              origin: (x: 75, y: 320),
              front: (x: 75, y: 80),
              bands: [(x: 75, y: 200)],
            ),
            (origin: (x: 150, y: 320), front: null, bands: [(x: 150, y: 200)]),
            (
              origin: (x: 170, y: 320),
              front: (x: 170, y: 80),
              bands: [(x: 170, y: 140)],
            ),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Lane 1'), findsOneWidget);
    expect(find.byType(DropdownButton<int>), findsNothing);
    expect(find.text('Band 1 · Rf 0.75'), findsOneWidget);
    await tester.tap(find.text('View results'));
    await tester.pumpAndSettle();
    expect(find.text('Rf 0.75'), findsOneWidget);
    expect(find.text('Lane 2'), findsNothing);
  });

  testWidgets('corrects a detected band in image coordinates after zooming', (
    tester,
  ) async {
    final image = _chromatogram();
    await tester.pumpWidget(
      MaterialApp(
        home: RfMeasurementScreen(
          bytes: img.encodePng(image),
          imageSize: const Size(300, 400),
          detectedLanes: detectRfLanes(image),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Band 1 · Rf 0.50'));
    await tester.pumpAndSettle();

    final photo = find.byKey(const Key('rf_photo'));
    final center = tester.getCenter(photo);
    final left = await tester.startGesture(center - const Offset(30, 0));
    final right = await tester.startGesture(center + const Offset(30, 0));
    await left.moveBy(const Offset(-30, 0));
    await right.moveBy(const Offset(30, 0));
    await left.up();
    await right.up();
    await tester.pumpAndSettle();

    final box = tester.renderObject<RenderBox>(photo);
    final scale = box.size.height / image.height;
    final local = box.size.center(Offset.zero) + Offset(0, -36 * scale);
    final zoomed = box.localToGlobal(local);
    expect((zoomed.dy - center.dy).abs(), greaterThan(36 * scale));
    await tester.tapAt(zoomed);
    await tester.pumpAndSettle();
    expect(find.text('Band 1 · Rf 0.65'), findsOneWidget);
  });

  testWidgets(
    'moves starter dots, corrects a misplaced band and adds a second lane',
    (tester) async {
      final bytes = Uint8List.fromList(
        img.encodePng(img.Image(width: 200, height: 200)),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: RfMeasurementScreen(
            bytes: bytes,
            imageSize: const Size.square(200),
          ),
        ),
      );
      await tester.pumpAndSettle();

      Future<void> tapPhoto(double x, double y) async {
        final viewport = tester.getRect(find.byKey(const Key('rf_photo')));
        final side = viewport.shortestSide;
        await tester.tapAt(
          viewport.center + Offset((x - .5) * side, (y - .5) * side),
        );
        await tester.pumpAndSettle();
      }

      expect(find.text('Start line · starter'), findsOneWidget);
      expect(find.text('Solvent front · starter'), findsOneWidget);
      expect(find.text('Band 1 · starter'), findsOneWidget);

      await tester.tap(find.text('Start line · starter'));
      await tester.pumpAndSettle();
      await tapPhoto(.2, .7);
      await tester.tap(find.text('Solvent front · starter'));
      await tester.pumpAndSettle();
      await tapPhoto(.6, .3);
      await tester.tap(find.text('Band 1 · starter'));
      await tester.pumpAndSettle();
      await tapPhoto(.7, .2);
      expect(
        find.textContaining('outside the origin-to-front interval'),
        findsOneWidget,
      );
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'View results'),
            )
            .onPressed,
        isNull,
      );

      await tester.ensureVisible(find.text('Band 1'));
      await tester.tap(find.text('Band 1'));
      await tester.pumpAndSettle();
      await tapPhoto(.4, .5);
      await tester.tap(find.text('Add lane'));
      await tester.pumpAndSettle();
      await tapPhoto(.4, .8);
      await tapPhoto(.8, .4);
      await tapPhoto(.5, .7);
      await tester.tap(find.text('View results'));
      await tester.pumpAndSettle();

      expect(find.text('Lane 1'), findsOneWidget);
      expect(find.text('Lane 2'), findsOneWidget);
      expect(find.text('Rf 0.50'), findsOneWidget);
      expect(find.text('Rf 0.25'), findsOneWidget);
    },
  );
}

double? _rf(DetectedRfLane lane, RfPoint band) =>
    calculateRf(origin: lane.origin!, front: lane.front!, band: band);

img.Image _sidewaysStrip({bool marked = true}) {
  final photo = img.Image(width: 480, height: 360);
  img.fill(photo, color: img.ColorRgb8(72, 70, 190));
  for (var y = 54; y < 133; y++) {
    final shade = y - 54;
    img.drawLine(
      photo,
      x1: 15,
      y1: y,
      x2: 465,
      y2: y,
      color: img.ColorRgb8(100 - shade ~/ 5, 65 - shade ~/ 6, 170 - shade ~/ 4),
    );
  }
  // The lower edge and its shadow should not be counted as bands.
  img.drawLine(
    photo,
    x1: 15,
    y1: 133,
    x2: 465,
    y2: 133,
    thickness: 3,
    color: img.ColorRgb8(18, 12, 78),
  );
  if (marked) {
    for (final x in [77, 410]) {
      img.drawLine(
        photo,
        x1: x,
        y1: 55,
        x2: x,
        y2: 132,
        thickness: 3,
        color: img.ColorRgb8(55, 38, 118),
      );
    }
  }
  img.fillCircle(
    photo,
    x: 410,
    y: 94,
    radius: 15,
    color: img.ColorRgb8(2, 0, 32),
  );
  img.fillCircle(
    photo,
    x: 244,
    y: 94,
    radius: 8,
    color: img.ColorRgb8(23, 12, 65),
  );
  return photo;
}

img.Image _chromatogram({
  bool origin = true,
  bool front = true,
  bool bands = true,
  bool extraLine = false,
  bool uv = false,
  double slope = 0,
}) {
  const width = 300, height = 400;
  final image = img.Image(width: width, height: height);
  for (final pixel in image) {
    if (pixel.x < 12 || pixel.x > 287 || pixel.y < 30 || pixel.y > 370) {
      pixel.setRgb(15, 12, 17);
    } else {
      final shade = (pixel.y * .12 + pixel.x * .05).round();
      final noise = (13 * pixel.x + 7 * pixel.y) % 7;
      pixel.setRgb(
        (uv ? 12 : 176) + shade + noise,
        (uv ? 90 : 173) + shade + noise,
        (uv ? 70 : 180) + shade + noise,
      );
    }
  }
  int yAt(int x, int y) => (y + slope * (x - 150)).round();
  void mark(int y) => img.drawLine(
    image,
    x1: 35,
    y1: yAt(35, y),
    x2: 265,
    y2: yAt(265, y),
    thickness: 2,
    color: img.ColorRgb8(25, 31, 29),
  );
  if (origin) mark(320);
  if (front) mark(80);
  if (extraLine) mark(130);

  void band(int x, int y, img.ColorRgb8 color) => img.fillCircle(
    image,
    x: (x - slope * (y - 200)).round(),
    y: yAt(x, y),
    radius: 9,
    color: color,
  );
  if (bands) {
    if (uv) {
      band(110, 260, img.ColorRgb8(18, 35, 56));
      band(110, 164, img.ColorRgb8(160, 240, 220));
      band(205, 200, img.ColorRgb8(180, 245, 200));
    } else {
      band(150, 200, img.ColorRgb8(190, 37, 127));
    }
  }
  return image;
}
