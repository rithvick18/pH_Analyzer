import 'package:flutter/material.dart';
import 'package:hive/hive.dart';
import '../models/calibration_data.dart';
import '../services/calibration_profile_service.dart';
import '../services/measurement_photo_picker.dart';
import '../widgets/measurement_page.dart';
import 'calibration_manager_screen.dart';
import 'home_screen.dart';

class FirstRunScreen extends StatefulWidget {
  const FirstRunScreen({super.key, this.interruptedPhoto});

  final InterruptedPhoto? interruptedPhoto;
  static const boxName = 'app_setup';
  static const completeKey = 'calibration_complete';

  @override
  State<FirstRunScreen> createState() => _FirstRunScreenState();
}

class _FirstRunScreenState extends State<FirstRunScreen> {
  late final _bundled = CalibrationProfileService.bundled();
  bool busy = false;
  String? error;

  Future<void> finish(String id) async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await CalibrationProfileService.select(id);
      final box = Hive.isBoxOpen(FirstRunScreen.boxName)
          ? Hive.box<bool>(FirstRunScreen.boxName)
          : await Hive.openBox<bool>(FirstRunScreen.boxName);
      await box.put(FirstRunScreen.completeKey, true);
      if (mounted) {
        final interruptedPhoto = widget.interruptedPhoto;
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(
            builder: (_) => HomeScreen(interruptedPhoto: interruptedPhoto),
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        setState(() => error = 'Could not save setup. Please try again.');
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> createProfile() async {
    final id = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => const CalibrationProfileEditor()),
    );
    if (id != null) await finish(id);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return MeasurementPage(
      showBack: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Choose a dye profile', style: theme.textTheme.headlineMedium),
          const SizedBox(height: 8),
          Text(
            'A profile provides the known colors for comparing your dye paper on this device.',
            style: theme.textTheme.bodyLarge?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 32),
          Text('Default calibration', style: theme.textTheme.titleLarge),
          const SizedBox(height: 8),
          FutureBuilder<CalibrationData>(
            future: _bundled,
            builder: (context, snapshot) {
              if (!snapshot.hasData) return const SizedBox.shrink();
              final anchors = snapshot.requireData.anchors;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Known standards (pH)',
                    style: theme.textTheme.bodySmall,
                  ),
                  const SizedBox(height: 8),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final minWidth = MediaQuery.textScalerOf(
                        context,
                      ).scale(34);
                      final columns = (constraints.maxWidth / minWidth)
                          .floor()
                          .clamp(1, anchors.length);
                      return Wrap(
                        runSpacing: 8,
                        children: [
                          for (final anchor in anchors)
                            SizedBox(
                              width: constraints.maxWidth / columns,
                              child: Padding(
                                padding: const EdgeInsets.only(right: 2),
                                child: Column(
                                  children: [
                                    Container(
                                      height: 36,
                                      color: Color.fromARGB(
                                        255,
                                        anchor.dyeRgb[0],
                                        anchor.dyeRgb[1],
                                        anchor.dyeRgb[2],
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      anchor.ph.toStringAsFixed(1),
                                      style: theme.textTheme.bodySmall,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: 16),
                ],
              );
            },
          ),
          Text(
            'The supplied profile is experimental. Numerical pH estimates require independent validation.',
            style: theme.textTheme.bodyMedium,
          ),
          const SizedBox(height: 20),
          FilledButton(
            onPressed: busy
                ? null
                : () => finish(CalibrationProfileService.bundledId),
            child: Text(busy ? 'Saving profile…' : 'Use default calibration'),
          ),
          const SizedBox(height: 32),
          const Divider(height: 1),
          const SizedBox(height: 24),
          Text('Custom calibration', style: theme.textTheme.titleLarge),
          const SizedBox(height: 8),
          Text(
            'Use your own dye and reference colors from known pH standards.',
            style: theme.textTheme.bodyMedium,
          ),
          const SizedBox(height: 16),
          OutlinedButton(
            onPressed: busy ? null : createProfile,
            child: const Text('Create my own calibration'),
          ),
          if (error != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Semantics(
                liveRegion: true,
                child: Text(
                  error!,
                  style: TextStyle(color: theme.colorScheme.error),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
