import 'package:flutter/material.dart';
import 'live_camera_screen.dart';
import '../services/color_converter.dart';

class GuideScreen extends StatelessWidget {
  const GuideScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    const steps = [
      (
        'Prepare the dye paper',
        'Follow the instructions for your dye paper, including the reading time in your instructor’s validated protocol.',
      ),
      (
        'Photograph one patch',
        'Keep the dye and clean reference paper in the same photo. Use even light and hold the camera steady. Avoid glare, colored lighting and deep shadows.',
      ),
      (
        'Select the regions',
        'Select the dye patch and the reference paper in the photo. Keep other patches outside the dye selection.',
      ),
      (
        'Compare known standards',
        'The app compares CIELAB color differences with the selected known standards. Numerical pH requires independent validation.',
      ),
    ];
    return Scaffold(
      appBar: AppBar(title: const Text('Capture guide')),
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(24, 20, 24, 32),
              children: [
                for (final (index, step) in steps.indexed)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 24),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: 36,
                          child: Text(
                            '${index + 1}.',
                            style: theme.textTheme.titleLarge?.copyWith(
                              color: theme.colorScheme.primary,
                            ),
                          ),
                        ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(step.$1, style: theme.textTheme.titleLarge),
                              const SizedBox(height: 6),
                              Text(step.$2, style: theme.textTheme.bodyLarge),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                const Divider(height: 24),
                OutlinedButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => const _KnownColorExample(),
                    ),
                  ),
                  child: const Text('Explore a known-color example'),
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: () => Navigator.of(context).pushReplacement(
                    MaterialPageRoute(builder: (_) => const LiveCameraScreen()),
                  ),
                  icon: const Icon(Icons.filter_center_focus),
                  label: const Text('Open live camera'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _KnownColorExample extends StatelessWidget {
  const _KnownColorExample();

  @override
  Widget build(BuildContext context) {
    const dye = [175, 122, 131];
    const reference = [199, 199, 199];
    final delta = ColorConverter.deltaLab(dye, reference);
    return Scaffold(
      appBar: AppBar(title: const Text('Known-color example')),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Text(
            'Compare a known standard',
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          const SizedBox(height: 12),
          const Text(
            'This bundled example uses preselected color values for a standard labelled pH 2.9. It is an illustrative fixture and has not been independently validated.',
          ),
          const SizedBox(height: 16),
          const Text('Selected dye RGB: 175, 122, 131'),
          const Text('Selected reference RGB: 199, 199, 199'),
          Text(
            'Dye minus reference: ΔL* ${delta[0].toStringAsFixed(1)}, Δa* ${delta[1].toStringAsFixed(1)}, Δb* ${delta[2].toStringAsFixed(1)}',
          ),
          const SizedBox(height: 16),
          const Text(
            'Consider which component describes lightness and which describe color. Compare a new sample with several known standards and an independent pH meter. Similar colors can correspond to different pH values.',
          ),
        ],
      ),
    );
  }
}
