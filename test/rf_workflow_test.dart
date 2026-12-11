import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:ph_analyzer/screens/measurement_selector.dart';
import 'package:ph_analyzer/screens/rf_measurement_screen.dart';
import 'package:ph_analyzer/services/measurement_photo_picker.dart';
import 'package:ph_analyzer/services/rf_calculator.dart';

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
    await tester.tap(find.text('pH Analyzer'));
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

  testWidgets(
    'marks rotated lanes, corrects a misplaced band and reports both lanes',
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

      await tapPhoto(.2, .7);
      await tapPhoto(.6, .3);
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
