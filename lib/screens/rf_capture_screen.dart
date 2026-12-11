import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../services/image_preparation.dart';
import '../services/measurement_photo_picker.dart';
import 'rf_measurement_screen.dart';

class RfCaptureScreen extends StatefulWidget {
  const RfCaptureScreen({super.key, this.interruptedPhoto});

  final InterruptedPhoto? interruptedPhoto;

  @override
  State<RfCaptureScreen> createState() => _RfCaptureScreenState();
}

class _RfCaptureScreenState extends State<RfCaptureScreen> {
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final recovered = widget.interruptedPhoto;
    if (recovered == null) return;
    if (recovered.path case final path?) {
      _busy = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _openPhoto(() async => path);
      });
    } else {
      _error = 'The interrupted photo could not be restored. Choose it again.';
    }
  }

  Future<void> _openPhoto(Future<String?> Function() select) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final path = await select();
      if (path == null || !mounted) return;
      final photo = await compute(prepareImagePixels, path);
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => RfMeasurementScreen(
            bytes: photo.bytes,
            imageSize: Size(photo.width.toDouble(), photo.height.toDouble()),
          ),
        ),
      );
    } catch (_) {
      if (mounted) {
        setState(() {
          _error =
              'Could not open the chromatogram photo. Try another JPEG or PNG.';
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pick(ImageSource source) => _openPhoto(() async {
    final photo = await MeasurementPhotoPicker.pickChromatogram(source);
    return photo?.path;
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Rf Calculator')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 600),
            child: ListView(
              padding: const EdgeInsets.all(24),
              children: [
                Text(
                  'Add a chromatogram photo',
                  style: Theme.of(context).textTheme.headlineMedium,
                ),
                const SizedBox(height: 12),
                const Text(
                  'Photograph the developed TLC plate or paper straight-on. '
                  'Keep the sample origin, marked solvent front, and bands visible.',
                ),
                const SizedBox(height: 24),
                FilledButton.icon(
                  onPressed: _busy ? null : () => _pick(ImageSource.camera),
                  icon: const Icon(Icons.photo_camera_outlined),
                  label: const Text('Take photo'),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: _busy ? null : () => _pick(ImageSource.gallery),
                  icon: const Icon(Icons.photo_outlined),
                  label: const Text('Choose from gallery'),
                ),
                if (_busy) ...[
                  const SizedBox(height: 16),
                  const LinearProgressIndicator(
                    semanticsLabel: 'Opening photo',
                  ),
                ],
                if (_error case final error?) ...[
                  const SizedBox(height: 16),
                  Semantics(liveRegion: true, child: Text(error)),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
