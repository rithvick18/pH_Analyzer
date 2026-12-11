import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

typedef RfPoint = ({double x, double y});
typedef DetectedRfLane = ({
  RfPoint? origin,
  RfPoint? front,
  List<RfPoint> bands,
});
typedef RfStarterAxis = ({RfPoint origin, RfPoint front});
typedef RfDetection = ({
  List<DetectedRfLane> lanes,
  RfStarterAxis? starterAxis,
});

List<DetectedRfLane> detectRfLanes(img.Image photo) =>
    detectRfPhoto(photo).lanes;

/// Estimates landmarks in photo coordinates, including on a sideways paper strip.
RfDetection detectRfPhoto(img.Image photo) {
  const maxDimension = 480;
  final longestSide = math.max(photo.width, photo.height);
  final scale = math.min(1.0, maxDimension / longestSide);
  final width = (photo.width * scale).round();
  final height = (photo.height * scale).round();
  if (math.min(width, height) < 32) {
    return (lanes: const [], starterAxis: null);
  }
  final image = longestSide > maxDimension
      ? img.copyResize(
          photo,
          width: width,
          height: height,
          interpolation: img.Interpolation.average,
        )
      : photo;
  RfPoint toPhoto(RfPoint point) => (
    x: (point.x + .5) * photo.width / width,
    y: (point.y + .5) * photo.height / height,
  );

  final pixels = _Pixels(image);
  final strip = width >= height * 1.12 ? _findHorizontalStrip(pixels) : null;
  if (strip != null) {
    final inset = math.max(1, (strip.bottom - strip.top) ~/ 16);
    final top = strip.top + inset;
    final crop = img.copyCrop(
      image,
      x: 0,
      y: top,
      width: width,
      height: strip.bottom - top - inset,
    );
    final ink = _findEndSpot(_Pixels(crop));
    final originOnRight = ink == null || ink >= width / 2;
    final upright = _Pixels(
      img.copyRotate(crop, angle: originOnRight ? 90 : -90),
    );
    final originY = ink == null
        ? null
        : (originOnRight ? ink : width - 1 - ink);
    RfPoint fromStrip(RfPoint point) => originOnRight
        ? toPhoto((x: point.y, y: top + crop.height - 1 - point.x))
        : toPhoto((x: width - 1 - point.y, y: top + point.x));
    final middle = upright.middleX;
    final starter = (
      origin: fromStrip((x: middle, y: originY ?? width * .85)),
      front: fromStrip((x: middle, y: width * .15)),
    );
    final (origin, front) = _findReferenceLines(upright);
    // A sideways strip has no inherent up direction. Use an end spot to
    // corroborate the origin, and require both marks before looking for bands.
    if (originY == null ||
        origin == null ||
        front == null ||
        (origin.centerY - originY).abs() > width * .05 ||
        !_followsStrip(origin, front, upright.width)) {
      return (lanes: const [], starterAxis: starter);
    }
    return (
      lanes: _detectLanes(
        upright,
        fromStrip,
        origin: origin,
        front: front,
        narrowStrip: true,
      ),
      starterAxis: starter,
    );
  }
  final (origin, front) = _findReferenceLines(pixels);
  return (
    lanes: _detectLanes(pixels, toPhoto, origin: origin, front: front),
    starterAxis: null,
  );
}

List<DetectedRfLane> _detectLanes(
  _Pixels pixels,
  RfPoint Function(RfPoint) toPhoto, {
  required _ReferenceLine? origin,
  required _ReferenceLine? front,
  bool narrowStrip = false,
}) {
  var spots = _findSpots(
    pixels,
    origin: origin,
    front: front,
    narrowStrip: narrowStrip,
  );
  if (origin == null && front != null) {
    origin = _findDottedOrigin(pixels, front, spots);
    if (origin != null) {
      spots = _findSpots(pixels, origin: origin, front: front);
    }
  }
  final slope = switch ((origin, front)) {
    (final origin?, final front?) => (origin.slope + front.slope) / 2,
    _ => origin?.slope ?? front?.slope ?? 0,
  };
  final groups = _groupSpots(spots, slope, pixels.width);

  RfPoint? intersect(_ReferenceLine? line, double across) {
    if (line == null) return null;
    // The lane's direction is normal to the average reference line.
    final x = (across - slope * line.yAt(0)) / (1 + slope * line.slope);
    final y = line.yAt(x);
    if (x < 0 || x >= pixels.width || y < 0 || y >= pixels.height) return null;
    return toPhoto((x: x, y: y));
  }

  if (groups.isEmpty) {
    if (origin == null && front == null) return const [];
    final across = pixels.middleX + slope * (origin ?? front)!.centerY;
    return [
      (
        origin: intersect(origin, across),
        front: intersect(front, across),
        bands: [],
      ),
    ];
  }

  return [
    for (final group in groups)
      (
        origin: intersect(origin, group.across),
        front: intersect(front, group.across),
        bands: group.spots.map(toPhoto).toList(),
      ),
  ];
}

bool _followsStrip(_ReferenceLine origin, _ReferenceLine front, int breadth) {
  final meanSlope = (origin.slope + front.slope) / 2;
  final distance = origin.centerY - front.centerY;
  // Oblique creases and shadows can look like cross-strip marks. A measured
  // lane normal to both marks should stay near the strip's long axis.
  return (meanSlope * distance).abs() <= breadth * .2;
}

({int top, int bottom})? _findHorizontalStrip(_Pixels pixels) {
  final _Pixels(:width, :height, :red, :green, :blue) = pixels;
  // A median across the frame keeps handwriting, spots, and glare from
  // voting as the long edges. RGB steps also work under colored UV light.
  const samples = 25;
  final columns = [
    for (var i = 0; i < samples; i++)
      (width * (.12 + .76 * i / (samples - 1))).round(),
  ];
  final radius = (height * .011).round().clamp(2, 5);
  final minThickness = math.max(24, (width * .09).round());
  final maxThickness = (width * .33).round();
  ({int top, int bottom})? strip;
  var best = 0.0;
  for (final channel in [red, green, blue]) {
    final profile = [
      for (var y = 0; y < height; y++)
        ([for (final x in columns) channel[y * width + x]]
          ..sort())[samples ~/ 2],
    ];
    final edges = <({int row, double strength})>[];
    for (var y = radius * 2; y < height - radius * 2; y++) {
      final step = profile[y + radius] - profile[y - radius];
      final drift =
          profile[y + 2 * radius] -
          profile[y + radius] +
          profile[y - radius] -
          profile[y - 2 * radius];
      final sharpness = step - drift;
      if (step.abs() >= 7 && sharpness.abs() >= 6 && step * sharpness > 0) {
        edges.add((row: y, strength: sharpness.toDouble()));
      }
    }
    for (final (i, top) in edges.indexed) {
      for (var j = i + 1; j < edges.length; j++) {
        final bottom = edges[j];
        final thickness = bottom.row - top.row;
        if (thickness > maxThickness) break;
        if (thickness < minThickness || top.strength * bottom.strength >= 0) {
          continue;
        }
        final first = top.strength.abs(), second = bottom.strength.abs();
        final score =
            math.min(first, second) +
            .2 * math.min(35, math.max(first, second));
        if (score > best) {
          strip = (top: top.row, bottom: bottom.row);
          best = score;
        }
      }
    }
  }
  return strip;
}

double? _findEndSpot(_Pixels strip) {
  final _Pixels(:width, :height, :lightness) = strip;
  final center = height ~/ 2;
  final half = math.max(2, height ~/ 9);
  final light = _boxBlur(lightness, width, height, radiusX: 3, radiusY: half);
  final radius = math.max(8, (height * .44).round());
  ({int x, double contrast}) strongest(int start, int end) {
    var peak = (x: start, contrast: 0.0);
    for (
      var x = math.max(start, radius);
      x < math.min(end, width - radius);
      x++
    ) {
      final index = center * width + x;
      final contrast =
          math.min(light[index - radius], light[index + radius]) - light[index];
      if (contrast > peak.contrast) peak = (x: x, contrast: contrast);
    }
    return peak;
  }

  final left = strongest((width * .08).round(), (width * .30).round());
  final right = strongest((width * .70).round(), (width * .92).round());
  final (spot, other) = left.contrast > right.contrast
      ? (left, right)
      : (right, left);
  return spot.contrast >= 15 && spot.contrast > other.contrast * 1.5
      ? spot.x.toDouble()
      : null;
}

class _Pixels {
  _Pixels(img.Image image)
    : width = image.width,
      height = image.height,
      red = Uint8List(image.width * image.height),
      green = Uint8List(image.width * image.height),
      blue = Uint8List(image.width * image.height),
      lightness = Float32List(image.width * image.height) {
    for (final pixel in image) {
      final index = pixel.y * width + pixel.x;
      red[index] = (pixel.rNormalized * 255).round();
      green[index] = (pixel.gNormalized * 255).round();
      blue[index] = (pixel.bNormalized * 255).round();
      lightness[index] =
          .25 * red[index] + .55 * green[index] + .20 * blue[index];
    }
  }

  final int width;
  final int height;
  final Uint8List red;
  final Uint8List green;
  final Uint8List blue;
  final Float32List lightness;

  double get middleX => (width - 1) / 2;
}

class _ReferenceLine {
  const _ReferenceLine(this.centerY, this.slope, this.middleX, this.score);

  final int centerY;
  final double slope;
  final double middleX;
  final double score;

  double yAt(num x) => centerY + slope * (x - middleX);
}

(_ReferenceLine?, _ReferenceLine?) _findReferenceLines(_Pixels pixels) {
  final _Pixels(:width, :height, :lightness, :middleX) = pixels;
  final insetX = (width * .11).ceil();
  final insetY = (height * .055).ceil();
  final flank = (height * .0085).round().clamp(3, 5);
  final light = _boxBlur(lightness, width, height, radiusX: 3, radiusY: 1);
  final ridge = Float32List(lightness.length);
  // Compare both shoulders to the center at several scales. Averaging across
  // the line suppresses texture, and the narrowest pencil marks get priority.
  for (final (distance, weight) in [
    (flank, 1.0),
    (flank * 2 - 1, .8),
    (flank * 3, .52),
  ]) {
    final offset = distance * width;
    for (var index = offset; index < ridge.length - offset; index++) {
      final above = light[index - offset];
      final below = light[index + offset];
      final center = light[index];
      final low = math.min(above, below) - center;
      final high = center - math.max(above, below);
      final contrast = math.max(low, high);
      // A ridge fades on both sides. A plate edge is primarily a step.
      if (contrast > 0 && (above - below).abs() < contrast * 3 + 6) {
        ridge[index] = math.max(ridge[index], contrast * weight);
      }
    }
  }

  final bestByRow = List<_ReferenceLine?>.filled(height, null);
  final columns = [for (var x = insetX; x < width - insetX; x += 2) x];
  final shifts = Int32List(columns.length);
  const segments = 6;
  final support = Int32List(segments);
  final segmentSizes = Int32List(segments);
  final segmentOf = [
    for (var i = 0; i < columns.length; i++) i * segments ~/ columns.length,
  ];
  for (final segment in segmentOf) {
    segmentSizes[segment]++;
  }

  // Search through roughly +/-17 degrees. Adjacent candidates differ by
  // at most two pixels at an image edge.
  final steps = math.max(24, (.3 * middleX / 2).ceil());
  for (var step = -steps; step <= steps; step++) {
    final slope = step * .3 / steps;
    for (var i = 0; i < columns.length; i++) {
      shifts[i] = (slope * (columns[i] - middleX)).round();
    }
    for (var y = insetY; y < height * .94; y++) {
      if (y >= height * .41 && y <= height * .62) continue;
      support.fillRange(0, segments, 0);
      var totalSupport = 0;
      var strength = 0.0;
      for (var i = 0; i < columns.length; i++) {
        final row = y + shifts[i];
        if (row <= flank || row >= height - flank - 1) continue;
        final contrast = _ridgeAt(ridge, row * width + columns[i], width);
        // Break ties between strong ridges in favor of their centers.
        strength += math.min(contrast, 10) + .02 * math.min(contrast, 30);
        if (contrast >= 1.4) {
          totalSupport++;
          support[segmentOf[i]]++;
        }
      }
      if (totalSupport < columns.length * .44) continue;
      var distributedSupport = 0;
      for (var i = 0; i < segments; i++) {
        if (support[i] > segmentSizes[i] * .38) distributedSupport++;
      }
      if (distributedSupport < 4) continue;
      final score = strength / columns.length;
      if (score >= 2.25 && score > (bestByRow[y]?.score ?? 0)) {
        bestByRow[y] = _ReferenceLine(y, slope, middleX, score);
      }
    }
  }

  final candidates = bestByRow.whereType<_ReferenceLine>().toList()
    ..sort((a, b) => b.score.compareTo(a.score));
  final lines = <_ReferenceLine>[];
  for (final candidate in candidates) {
    if (lines.every(
      (line) => (line.centerY - candidate.centerY).abs() > flank * 2,
    )) {
      lines.add(candidate);
    }
  }

  final pairs =
      <({_ReferenceLine origin, _ReferenceLine front, double score})>[];
  for (final front in lines) {
    for (final origin in lines) {
      if (front.centerY >= height * .41 ||
          origin.centerY <= height * .62 ||
          origin.centerY - front.centerY < height * .26 ||
          (origin.slope - front.slope).abs() > .08) {
        continue;
      }
      pairs.add((
        origin: origin,
        front: front,
        score: origin.score + front.score,
      ));
    }
  }
  if (pairs.isEmpty) {
    final possibleOrigins = lines.where((line) => line.centerY > height * .62);
    final possibleFronts = lines.where((line) => line.centerY < height * .41);
    // If both ends have candidates but they disagree on direction, ask for
    // both rather than using a geometrically inconsistent reference pair.
    if (possibleOrigins.isNotEmpty && possibleFronts.isNotEmpty) {
      return (null, null);
    }
    return (possibleOrigins.singleOrNull, possibleFronts.singleOrNull);
  }
  pairs.sort((a, b) => b.score.compareTo(a.score));
  final best = pairs.first;
  final plausible = pairs.takeWhile((pair) => pair.score >= best.score * .90);
  return (
    plausible.every(
          (pair) =>
              pair.origin == best.origin ||
              pair.origin.score < best.origin.score * .90,
        )
        ? best.origin
        : null,
    plausible.every(
          (pair) =>
              pair.front == best.front ||
              pair.front.score < best.front.score * .90,
        )
        ? best.front
        : null,
  );
}

double _ridgeAt(Float32List ridge, int index, int stride) => math.max(
  ridge[index],
  .6 * math.max(ridge[index - stride], ridge[index + stride]),
);

/// A spotted plate may have discrete origin ticks in place of a pencil line.
/// Require a lower row of small dark marks aligned with distinct band lanes.
_ReferenceLine? _findDottedOrigin(
  _Pixels pixels,
  _ReferenceLine front,
  List<RfPoint> bands,
) {
  final _Pixels(:width, :height, :lightness, :middleX) = pixels;
  final upperBands = bands.where((point) => point.y < height * .68).toList();
  final lanes = _groupSpots(upperBands, front.slope, width);
  if (lanes.length < 3) return null;

  final light = _boxBlur(lightness, width, height, radiusX: 1, radiusY: 1);
  final radius = (width * .024).round().clamp(4, 8);
  final dots = <RfPoint>[];
  for (final lane in lanes) {
    RfPoint? dot;
    var bestContrast = 4.0;
    final bottom = math.min(height - radius, height * .92);
    for (var y = (height * .73).ceil(); y < bottom; y++) {
      final centerX = lane.across - front.slope * y;
      final left = math.max(radius, (centerX - width * .07).ceil());
      final right = math.min(
        width - radius - 1,
        (centerX + width * .07).floor(),
      );
      for (var x = left; x <= right; x++) {
        final index = y * width + x;
        final row = math.min(light[index - radius], light[index + radius]);
        final column = math.min(
          light[index - radius * width],
          light[index + radius * width],
        );
        final contrast = math.min(row, column) - light[index];
        if (contrast > bestContrast) {
          dot = (x: x.toDouble(), y: y.toDouble());
          bestContrast = contrast;
        }
      }
    }
    final mark = dot;
    if (mark == null ||
        dots.any((other) => (other.x - mark.x).abs() < width * .08)) {
      return null;
    }
    dots.add(mark);
  }
  dots.sort((a, b) => a.x.compareTo(b.x));
  final first = dots.first;
  final last = dots.last;
  final span = last.x - first.x;
  if (span < width * .34) return null;
  final slope = (last.y - first.y) / span;
  if ((slope - front.slope).abs() > .08 ||
      dots.any(
        (dot) =>
            (dot.y - first.y - slope * (dot.x - first.x)).abs() > height * .013,
      )) {
    return null;
  }
  final centerY = (first.y + slope * (middleX - first.x)).round();
  return _ReferenceLine(centerY, slope, middleX, 0);
}

List<RfPoint> _findSpots(
  _Pixels pixels, {
  required _ReferenceLine? origin,
  required _ReferenceLine? front,
  bool narrowStrip = false,
}) {
  final _Pixels(:width, :height, :red, :green, :blue) = pixels;
  final score = Float32List(width * height);
  final rx = math.max(5, (width * (narrowStrip ? .16 : .09)).round());
  final ry = math.max(3, (height * .018).round()) * width;
  final verticalRadius = math.max(4, (height * .075).round());
  final blurRadius = (width * .018).round().clamp(1, 5);
  final fluorescentGreen = _hasGreenBackground(pixels);
  final rawChannels = fluorescentGreen ? [green] : [red, green, blue];
  final channels = [
    for (final channel in rawChannels)
      _boxBlur(
        channel,
        width,
        height,
        radiusX: blurRadius,
        radiusY: blurRadius,
      ),
  ];
  final texture = _backgroundTexture(pixels, rawChannels, channels);
  final minContrast = math.max(fluorescentGreen ? 5.0 : 7.0, texture * 1.8);
  final minPeak = math.max(fluorescentGreen ? 10.0 : 13.0, texture * 5.5);
  final marginX = math.max(rx, (width * .13).ceil());
  final marginY = math.max(verticalRadius, (height * .08).ceil());
  final originMargin = math.max(5.0, height * .023);
  // Compare against both sides of the band on smoothed color channels.
  // The side-to-side comparison suppresses plate edges and slopes in lighting.
  for (var y = marginY; y < height - marginY; y++) {
    for (var x = marginX; x < width - marginX; x++) {
      if ((origin != null && y >= origin.yAt(x) - originMargin) ||
          (front != null && y <= front.yAt(x) + 5)) {
        continue;
      }
      final index = y * width + x;
      var contrast = 0.0;
      for (final channel in channels) {
        final left = index - rx;
        final right = index + rx;
        final above = (channel[left - ry] + channel[right - ry]) / 2;
        final below = (channel[left + ry] + channel[right + ry]) / 2;
        final center = channel[index];
        final top = channel[index - verticalRadius * width];
        final bottom = channel[index + verticalRadius * width];
        final low = math.min(
          math.min(channel[left], channel[right]),
          math.min(above, below),
        );
        final high = math.max(
          math.max(channel[left], channel[right]),
          math.max(above, below),
        );
        final dark = math.min(
          low - center,
          2 * (math.min(top, bottom) - center),
        );
        final bright = math.min(
          center - high,
          2 * (center - math.max(top, bottom)),
        );
        contrast = math.max(
          contrast,
          fluorescentGreen ? low - center : math.max(dark, bright),
        );
      }
      if (contrast >= minContrast) score[index] = contrast;
    }
  }

  final spots = <RfPoint>[];
  final minArea = math.max(18, (width * height * .00038).round());
  for (var start = 0; start < score.length; start++) {
    if (score[start] == 0) continue;
    final pending = <int>[];
    var total = 0.0, sumX = 0.0, sumY = 0.0, peak = 0.0;
    var touchesOrigin = false;
    var left = width, right = 0, top = height, bottom = 0;

    void add(int index) {
      final weight = score[index];
      if (weight == 0) return;
      score[index] = 0;
      pending.add(index);
      final (x, y) = (index % width, index ~/ width);
      if (origin != null && y >= origin.yAt(x) - originMargin - 2) {
        touchesOrigin = true;
      }
      peak = math.max(peak, weight);
      total += weight;
      sumX += weight * x;
      sumY += weight * y;
      left = math.min(left, x);
      right = math.max(right, x);
      top = math.min(top, y);
      bottom = math.max(bottom, y);
    }

    add(start);
    for (var i = 0; i < pending.length; i++) {
      final index = pending[i];
      // The image margins above leave a zero score at every outer pixel.
      add(index - width);
      add(index + width);
      add(index - 1);
      add(index + 1);
    }
    final spotWidth = right - left + 1;
    final spotHeight = bottom - top + 1;
    if (!touchesOrigin &&
        pending.length >= minArea &&
        peak >= minPeak &&
        left > marginX &&
        right < width - marginX - 1 &&
        top > marginY &&
        bottom < height - marginY - 1 &&
        spotWidth >= 5 &&
        spotHeight >= 4 &&
        spotWidth <= width * (narrowStrip ? .46 : .22) &&
        spotHeight <= height * .18 &&
        spotWidth / spotHeight <= 9 &&
        spotHeight / spotWidth <= 4 &&
        pending.length > .42 * spotWidth * spotHeight) {
      spots.add((x: sumX / total, y: sumY / total));
    }
  }
  return spots;
}

bool _hasGreenBackground(_Pixels pixels) {
  final _Pixels(:width, :height, :red, :green, :blue) = pixels;
  var greenSamples = 0;
  var count = 0;
  for (var y = height ~/ 5; y < height * .8; y += 4) {
    for (var x = width ~/ 5; x < width * .8; x += 4) {
      final index = y * width + x;
      if (green[index] - math.max(red[index], blue[index]) >= 45) {
        greenSamples++;
      }
      count++;
    }
  }
  return greenSamples > count * .7;
}

double _backgroundTexture(
  _Pixels pixels,
  List<Uint8List> raw,
  List<Float32List> blurred,
) {
  final _Pixels(:width, :height) = pixels;
  final samples = <double>[];
  for (var y = height ~/ 6; y < height * 5 / 6; y += 4) {
    for (var x = width ~/ 6; x < width * 5 / 6; x += 4) {
      final index = y * width + x;
      var deviation = 0.0;
      for (var i = 0; i < raw.length; i++) {
        deviation = math.max(
          deviation,
          (raw[i][index] - blurred[i][index]).abs(),
        );
      }
      samples.add(deviation);
    }
  }
  // Isolated bands and pencil marks should not raise the noise floor.
  samples.sort();
  return samples[samples.length ~/ 2];
}

Float32List _boxBlur(
  List<num> values,
  int width,
  int height, {
  required int radiusX,
  required int radiusY,
}) {
  final horizontal = Float32List(values.length);
  final result = Float32List(values.length);
  for (var y = 0; y < height; y++) {
    final row = y * width;
    var sum = 0.0;
    for (var dx = -radiusX; dx < radiusX; dx++) {
      sum += values[row + dx.clamp(0, width - 1)];
    }
    for (var x = 0; x < width; x++) {
      sum += values[row + math.min(x + radiusX, width - 1)];
      horizontal[row + x] = sum / (radiusX * 2 + 1);
      sum -= values[row + math.max(x - radiusX, 0)];
    }
  }
  for (var x = 0; x < width; x++) {
    var sum = 0.0;
    for (var dy = -radiusY; dy < radiusY; dy++) {
      sum += horizontal[dy.clamp(0, height - 1) * width + x];
    }
    for (var y = 0; y < height; y++) {
      sum += horizontal[math.min(y + radiusY, height - 1) * width + x];
      result[y * width + x] = sum / (radiusY * 2 + 1);
      sum -= horizontal[math.max(y - radiusY, 0) * width + x];
    }
  }
  return result;
}

class _SpotGroup {
  _SpotGroup(this.across, RfPoint first) : spots = [first];

  double across;
  final List<RfPoint> spots;

  void add(double position, RfPoint spot) {
    across = (across * spots.length + position) / (spots.length + 1);
    spots.add(spot);
  }
}

List<_SpotGroup> _groupSpots(List<RfPoint> spots, double slope, int width) {
  double across(RfPoint point) => point.x + slope * point.y;
  double along(RfPoint point) => point.y - slope * point.x;
  spots.sort((a, b) => across(a).compareTo(across(b)));
  final groups = <_SpotGroup>[];
  final tolerance = math.max(4, width * .035);
  for (final spot in spots) {
    final position = across(spot);
    if (groups.isEmpty || position - groups.last.across > tolerance) {
      groups.add(_SpotGroup(position, spot));
    } else {
      groups.last.add(position, spot);
    }
  }
  for (final group in groups) {
    group.spots.sort((a, b) => along(b).compareTo(along(a)));
  }
  return groups;
}
