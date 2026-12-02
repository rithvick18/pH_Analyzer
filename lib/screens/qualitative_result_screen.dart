import 'dart:math' as math;
import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import '../models/calibration_data.dart';
import '../services/color_converter.dart';
import '../services/dye_segmenter.dart';
import '../services/gemini_validator_service.dart';
import '../services/image_geometry.dart';
import '../services/ph_analyzer.dart';
import '../services/robust_extractor.dart';
import '../services/strip_validator_service.dart';

/// Classroom comparison of measured colors and known standards.
class QualitativeResultScreen extends StatelessWidget {
  final String imagePath;
  final Rect dyeRect;
  final Rect referenceRect;
  final DyeMask? dyeMask;
  final CalibrationData? calibration;
  final String calibrationName;
  final bool isDemo;

  const QualitativeResultScreen({
    super.key,
    required this.imagePath,
    required this.dyeRect,
    required this.referenceRect,
    required this.dyeMask,
    required this.calibration,
    required this.calibrationName,
    required this.isDemo,
  });

  Future<
    ({
      List<int> dye,
      List<int> reference,
      List<double> delta,
      CalibrationData calibration,
      bool segmented,
    })
  >
  _compare() async {
    final data =
        calibration ??
        CalibrationData.fromJsonString(
          await rootBundle.loadString('assets/calibration.json'),
        );
    final image = PHAnalyzer.loadAndNormalizeImage(imagePath);
    final dye = ImageGeometry.crop(image, dyeRect);
    final reference = ImageGeometry.crop(image, referenceRect);
    final mask = dyeMaskFor(image, dyeRect, dyeMask);
    if (dyeMask != null && mask == null) {
      throw const MeasurementQualityException(
        'The pad outline is no longer valid. Select the dye again.',
      );
    }
    StripValidatorService.checkPatch(dye, mask: mask);
    StripValidatorService.checkReference(reference);
    final dyeRgb = RobustColorExtractor.extract(dye, mask: mask);
    final referenceRgb = RobustColorExtractor.extract(reference);
    return (
      dye: dyeRgb,
      reference: referenceRgb,
      delta: ColorConverter.deltaLab(dyeRgb, referenceRgb),
      calibration: data,
      segmented: mask != null,
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(isDemo ? 'Demo color comparison' : 'Color comparison'),
    ),
    body: FutureBuilder(
      future: _compare(),
      builder: (context, snapshot) {
        if (!snapshot.hasData && !snapshot.hasError) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError) {
          final error = snapshot.error;
          return Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              error is MeasurementQualityException
                  ? error.toString()
                  : 'Could not read the selected regions. Select the photo again.',
            ),
          );
        }
        final result = snapshot.requireData;
        final comparisons = result.calibration.anchors.map((anchor) {
          final lab = ColorConverter.deltaLab(anchor.dyeRgb, anchor.bgRgb);
          final distance = math.sqrt(
            List.generate(
              3,
              (i) => math.pow(result.delta[i] - lab[i], 2),
            ).reduce((a, b) => a + b),
          );
          return (anchor: anchor, distance: distance);
        }).toList()..sort((a, b) => a.distance.compareTo(b.distance));
        final closest = comparisons.first;
        final outside = closest.distance > result.calibration.maxColorDistance;
        final ambiguous = comparisons.any(
          (c) =>
              (c.anchor.ph - closest.anchor.ph).abs() >= 1 &&
              c.distance <= closest.distance + 1,
        );
        final heading = switch ((outside, ambiguous)) {
          (true, _) => 'No close color match',
          (_, true) => 'Multiple similar color matches',
          _ => 'Closest color match: pH ${closest.anchor.ph} standard',
        };
        return ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text(heading, style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: 8),
            Text(
              outside
                  ? 'This color does not closely match any known standard. Check the dye profile and retake the photo with the reference in frame.'
                  : 'Numerical pH estimates require independent validation. Compare these colors with the known standards and your meter reading.',
            ),
            if (ambiguous && !outside)
              const Text(
                'Standards with widely separated pH values have similar colors. This color cannot distinguish them reliably.',
              ),
            const SizedBox(height: 20),
            Text(
              'Measured color',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            Text(
              'Dye RGB ${result.dye.join(', ')} • Reference RGB ${result.reference.join(', ')}',
            ),
            Text(
              'Dye minus reference: ΔL* ${result.delta[0].toStringAsFixed(1)}, Δa* ${result.delta[1].toStringAsFixed(1)}, Δb* ${result.delta[2].toStringAsFixed(1)}',
            ),
            if (GeminiValidatorService.researchBuild && !isDemo)
              _GeminiIdentityCheck(
                imagePath: imagePath,
                dyeRect: dyeRect,
                dyeMask: dyeMask,
              ),
            const SizedBox(height: 16),
            Text(
              'Known standards · $calibrationName',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const Text(
              'The pH values below identify the standards, not the unknown sample. Color distance alone does not establish pH accuracy.',
            ),
            ...comparisons.map(
              (c) => ListTile(
                leading: CircleAvatar(
                  backgroundColor: Color.fromARGB(
                    255,
                    c.anchor.dyeRgb[0],
                    c.anchor.dyeRgb[1],
                    c.anchor.dyeRgb[2],
                  ),
                ),
                title: Text('Known standard pH ${c.anchor.ph}'),
                subtitle: Text(
                  'CIELAB difference distance ${c.distance.toStringAsFixed(1)}',
                ),
              ),
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: () async {
                final evidence = {
                  'schema': 1,
                  'recorded_at_utc': DateTime.now().toUtc().toIso8601String(),
                  'algorithm': 'cielab-known-standard-comparison-v1',
                  'quality_checks':
                      'dye clipping and reference clipping/color checks passed; provisional thresholds',
                  'outcome': 'cannot determine pH',
                  'source': isDemo ? 'demo' : 'sample',
                  'image_sha256': sha256
                      .convert(await File(imagePath).readAsBytes())
                      .toString(),
                  'dye_region': [
                    dyeRect.left,
                    dyeRect.top,
                    dyeRect.right,
                    dyeRect.bottom,
                  ],
                  'reference_region': [
                    referenceRect.left,
                    referenceRect.top,
                    referenceRect.right,
                    referenceRect.bottom,
                  ],
                  'dye_rgb': result.dye,
                  'reference_rgb': result.reference,
                  'delta_lab': result.delta,
                  'calibration': result.calibration.toJson(),
                  'calibration_sha256': result.calibration.hash,
                  'method': result.segmented
                      ? 'on-device segmentation'
                      : 'confirmed manual rectangle',
                  if (result.segmented)
                    'model_sha256': sha256
                        .convert(
                          (await rootBundle.load(
                            DyeSegmenter.assetPath,
                          )).buffer.asUint8List(),
                        )
                        .toString(),
                  if (result.segmented)
                    'mask': {
                      'region': [
                        dyeMask!.region.left,
                        dyeMask!.region.top,
                        dyeMask!.region.right,
                        dyeMask!.region.bottom,
                      ],
                      'width': dyeMask!.width,
                      'height': dyeMask!.height,
                      'bits_base64': base64Encode(dyeMask!.bits),
                    },
                  'controls': isDemo
                      ? 'demo'
                      : 'user confirmed controls passed',
                };
                await Clipboard.setData(
                  ClipboardData(
                    text: const JsonEncoder.withIndent('  ').convert(evidence),
                  ),
                );
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text(
                        'Comparison record copied. Retain the original photo with this record.',
                      ),
                    ),
                  );
                }
              },
              icon: const Icon(Icons.copy),
              label: const Text('Copy comparison record'),
            ),
            OutlinedButton.icon(
              onPressed: () => Share.shareXFiles(
                [XFile(imagePath)],
                text:
                    'Normalized photo for the copied color comparison record. Review the image before sharing.',
              ),
              icon: const Icon(Icons.share_outlined),
              label: const Text('Share comparison photo'),
            ),
            Text(
              'Profile ${result.calibration.id}, version ${result.calibration.version}\nCalibration SHA-256 ${result.calibration.hash}\nSelection: ${result.segmented ? 'on-device segmentation' : 'confirmed manual rectangle'}\nDye region $dyeRect\nReference region $referenceRect',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        );
      },
    ),
  );
}

class _GeminiIdentityCheck extends StatefulWidget {
  const _GeminiIdentityCheck({
    required this.imagePath,
    required this.dyeRect,
    required this.dyeMask,
  });

  final String imagePath;
  final Rect dyeRect;
  final DyeMask? dyeMask;

  @override
  State<_GeminiIdentityCheck> createState() => _GeminiIdentityCheckState();
}

class _GeminiIdentityCheckState extends State<_GeminiIdentityCheck> {
  bool _busy = false;
  String? _outcome;

  Future<void> _check() async {
    setState(() {
      _busy = true;
      _outcome = null;
    });
    String outcome;
    try {
      final result = await GeminiValidatorService.validate(
        imagePath: widget.imagePath,
        dyeRect: widget.dyeRect,
        dyeMask: widget.dyeMask,
      );
      outcome = switch (result.status) {
        'valid' => 'Gemini identified the selection as a dye pad.',
        'invalid' => 'Gemini rejected the selection as a dye pad.',
        _ => 'Gemini could not identify the dye pad with confidence.',
      };
    } on PadValidationException catch (error) {
      outcome = error.toString();
    } catch (_) {
      outcome =
          'Could not check dye-pad identity. Check the connection and API key.';
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _outcome = outcome;
    });
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Optional identity check',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const Text(
          'Send the full photo and dye crop to Google for an adult research identity check. This does not change the color comparison.',
        ),
        OutlinedButton(
          onPressed: _busy ? null : _check,
          child: Text(
            _busy ? 'Checking dye-pad identity…' : 'Send photo to Gemini',
          ),
        ),
        if (_outcome case final text?)
          Semantics(liveRegion: true, child: Text(text)),
      ],
    ),
  );
}
