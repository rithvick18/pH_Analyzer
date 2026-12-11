import 'dart:typed_data';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';

import '../services/image_geometry.dart';
import '../services/rf_calculator.dart';

class _Lane {
  Offset? origin;
  Offset? front;
  final bands = <Offset>[];

  double? rf(Offset band) {
    final start = origin;
    final end = front;
    if (start == null || end == null) return null;
    return calculateRf(
      origin: (x: start.dx, y: start.dy),
      front: (x: end.dx, y: end.dy),
      band: (x: band.dx, y: band.dy),
    );
  }

  String? get error {
    if (origin == null || front == null) return null;
    if (origin == front) {
      return 'Mark the origin and solvent front at different points.';
    }
    final invalid = bands.indexWhere((band) => rf(band) == null);
    return invalid < 0
        ? null
        : 'Band ${invalid + 1} lies outside the origin-to-front interval.';
  }

  bool get complete =>
      origin != null && front != null && bands.isNotEmpty && error == null;
}

enum _Mark { origin, front, band }

class RfMeasurementScreen extends StatefulWidget {
  const RfMeasurementScreen({
    super.key,
    required this.bytes,
    required this.imageSize,
  });

  final Uint8List bytes;
  final Size imageSize;

  @override
  State<RfMeasurementScreen> createState() => _RfMeasurementScreenState();
}

class _RfMeasurementScreenState extends State<RfMeasurementScreen> {
  final _lanes = <_Lane>[_Lane()];
  int _active = 0;
  _Mark _mark = _Mark.origin;
  int? _editingBand;

  _Lane get _lane => _lanes[_active];

  void _selectLane(int index) {
    _active = index;
    _editingBand = null;
    _mark = switch (_lane) {
      _Lane(origin: null) => _Mark.origin,
      _Lane(front: null) => _Mark.front,
      _ => _Mark.band,
    };
  }

  void _place(Offset tap, ImageGeometry geometry) {
    final bounds = geometry.toScreen(Offset.zero & widget.imageSize);
    if (!bounds.contains(tap)) return;
    final pixel = (tap - geometry.offset) / geometry.scale;
    setState(() {
      switch (_mark) {
        case _Mark.origin:
          _editingBand = null;
          _lane.origin = pixel;
          _mark = _lane.front == null ? _Mark.front : _Mark.band;
        case _Mark.front:
          _editingBand = null;
          _lane.front = pixel;
          _mark = _lane.origin == null ? _Mark.origin : _Mark.band;
        case _Mark.band:
          if (_editingBand case final index?) {
            _lane.bands[index] = pixel;
            _editingBand = null;
          } else {
            _lane.bands.add(pixel);
          }
      }
    });
  }

  void _showResults() {
    final values = [
      for (final lane in _lanes)
        [for (final band in lane.bands) lane.rf(band)!],
    ];
    Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => _RfResults(values: values)));
  }

  Widget _photo() {
    final colors = Theme.of(context).colorScheme;
    return ColoredBox(
      color: colors.surfaceContainerHighest,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final geometry = ImageGeometry(widget.imageSize, constraints.biggest);
          return InteractiveViewer(
            maxScale: 6,
            child: GestureDetector(
              key: const Key('rf_photo'),
              behavior: HitTestBehavior.opaque,
              onTapUp: (details) => _place(details.localPosition, geometry),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Image.memory(
                    widget.bytes,
                    fit: BoxFit.contain,
                    semanticLabel: 'Chromatogram photo',
                  ),
                  IgnorePointer(
                    child: CustomPaint(
                      painter: _LaneMarks(
                        geometry: geometry,
                        origin: _lane.origin,
                        front: _lane.front,
                        bands: List.of(_lane.bands),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _controls() {
    final colors = Theme.of(context).colorScheme;
    final instruction = switch (_mark) {
      _Mark.origin => 'Tap where the sample was applied.',
      _Mark.front => 'Tap the solvent-front mark in this lane.',
      _Mark.band =>
        _editingBand == null
            ? 'Tap the center of each band.'
            : 'Tap the new center for band ${_editingBand! + 1}.',
    };
    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            DropdownButton<int>(
              value: _active,
              onChanged: (index) => setState(() => _selectLane(index!)),
              items: [
                for (var i = 0; i < _lanes.length; i++)
                  DropdownMenuItem(value: i, child: Text('Lane ${i + 1}')),
              ],
            ),
            if (_lanes.length > 1 && !_lane.complete)
              TextButton(
                onPressed: () => setState(() {
                  _lanes.removeAt(_active);
                  _selectLane(_active == 0 ? 0 : _active - 1);
                }),
                child: const Text('Discard lane'),
              ),
            TextButton.icon(
              onPressed: _lanes.every((lane) => lane.complete)
                  ? () => setState(() {
                      _lanes.add(_Lane());
                      _selectLane(_lanes.length - 1);
                    })
                  : null,
              icon: const Icon(Icons.add),
              label: const Text('Add lane'),
            ),
          ],
        ),
        Semantics(liveRegion: true, child: Text(instruction)),
        if (_lane.error case final error?)
          Semantics(
            liveRegion: true,
            child: Text(error, style: TextStyle(color: colors.error)),
          ),
        const SizedBox(height: 4),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            ChoiceChip(
              label: const Text('Origin'),
              selected: _mark == _Mark.origin,
              onSelected: (_) => setState(() => _mark = _Mark.origin),
            ),
            ChoiceChip(
              label: const Text('Solvent front'),
              selected: _mark == _Mark.front,
              onSelected: (_) => setState(() => _mark = _Mark.front),
            ),
            ChoiceChip(
              label: const Text('Add bands'),
              selected: _mark == _Mark.band && _editingBand == null,
              onSelected: (_) => setState(() {
                _mark = _Mark.band;
                _editingBand = null;
              }),
            ),
            for (var i = 0; i < _lane.bands.length; i++)
              InputChip(
                label: Text('Band ${i + 1}'),
                selected: _mark == _Mark.band && _editingBand == i,
                onSelected: (_) => setState(() {
                  _mark = _Mark.band;
                  _editingBand = i;
                }),
                onDeleted: () => setState(() {
                  _lane.bands.removeAt(i);
                  _editingBand = null;
                }),
              ),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Mark chromatogram')),
    body: SafeArea(
      child: LayoutBuilder(
        builder: (context, constraints) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: _photo()),
            ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: constraints.maxHeight * .42,
              ),
              child: _controls(),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: FilledButton(
                onPressed: _lanes.every((lane) => lane.complete)
                    ? _showResults
                    : null,
                child: const Text('View results'),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _LaneMarks extends CustomPainter {
  const _LaneMarks({
    required this.geometry,
    required this.origin,
    required this.front,
    required this.bands,
  });

  final ImageGeometry geometry;
  final Offset? origin;
  final Offset? front;
  final List<Offset> bands;

  Offset _screen(Offset point) => point * geometry.scale + geometry.offset;

  void _drawMark(Canvas canvas, Offset point, String label) {
    final center = _screen(point);
    final paint = Paint()..color = const Color(0xFF20473F);
    canvas.drawCircle(center, 6, Paint()..color = Colors.white);
    canvas.drawCircle(center, 4, paint);
    final text = TextPainter(
      text: TextSpan(
        text: label,
        style: const TextStyle(color: Colors.white, fontSize: 11),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final position = center + const Offset(9, -8);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        (position & text.size).inflate(3),
        const Radius.circular(3),
      ),
      paint,
    );
    text.paint(canvas, position);
    text.dispose();
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (origin case final start?) {
      if (front case final end?) {
        canvas.drawLine(
          _screen(start),
          _screen(end),
          Paint()
            ..color = const Color(0xFF20473F)
            ..strokeWidth = 2,
        );
      }
      _drawMark(canvas, start, 'O');
    }
    if (front case final end?) _drawMark(canvas, end, 'F');
    for (var i = 0; i < bands.length; i++) {
      _drawMark(canvas, bands[i], '${i + 1}');
    }
  }

  @override
  bool shouldRepaint(covariant _LaneMarks oldDelegate) =>
      geometry != oldDelegate.geometry ||
      origin != oldDelegate.origin ||
      front != oldDelegate.front ||
      !listEquals(bands, oldDelegate.bands);
}

class _RfResults extends StatelessWidget {
  const _RfResults({required this.values});

  final List<List<double>> values;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Rf results')),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text('Rf = band migration distance ÷ solvent-front distance'),
          for (var i = 0; i < values.length; i++) ...[
            const SizedBox(height: 16),
            Text(
              'Lane ${i + 1}',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            for (var j = 0; j < values[i].length; j++)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('Band ${j + 1}'),
                trailing: Text('Rf ${values[i][j].toStringAsFixed(2)}'),
              ),
          ],
        ],
      ),
    ),
  );
}
