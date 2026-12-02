import 'dart:typed_data';
import 'package:image/image.dart' as img;
import 'ph_analyzer.dart';

/// Local acquisition checks. These do not establish strip identity or pH accuracy.
class StripValidatorService {
  /// [mask] (one byte per pixel, 1 = dye) limits the checks to the segmented
  /// pad, so bright paper around it is not mistaken for glare.
  static void checkPatch(img.Image patch, {Uint8List? mask}) {
    if (patch.width < 4 || patch.height < 4) {
      throw const MeasurementQualityException(
        'Selected region is too small. Select at least a 4 by 4 pixel patch.',
      );
    }
    var counted = 0;
    var clipped = 0;
    for (final p in patch) {
      if (mask != null && mask[p.y * patch.width + p.x] == 0) continue;
      counted++;
      if ((p.r >= 250 && p.g >= 250 && p.b >= 250) ||
          (p.r <= 5 && p.g <= 5 && p.b <= 5)) {
        clipped++;
      }
    }
    if (counted < 16) {
      throw const MeasurementQualityException(
        'Too little of the dye pad is inside the selected region. Select the pad itself.',
      );
    }
    if (clipped / counted > 0.2) {
      throw const MeasurementQualityException(
        'Too much glare or deep shadow in the selected dye region. Retake under even lighting.',
      );
    }
  }

  /// Reject a visibly clipped or colored reference. These checks are provisional.
  static void checkReference(img.Image patch) {
    if (patch.width < 4 || patch.height < 4) {
      throw const MeasurementQualityException(
        'Select a larger reference paper region.',
      );
    }
    var clipped = 0;
    var count = 0;
    double r = 0, g = 0, b = 0;
    for (final p in patch) {
      count++;
      r += p.r;
      g += p.g;
      b += p.b;
      if ((p.r >= 250 && p.g >= 250 && p.b >= 250) ||
          (p.r <= 5 && p.g <= 5 && p.b <= 5)) {
        clipped++;
      }
    }
    if (clipped / count > .2 ||
        (r - g).abs() / count > 30 ||
        (g - b).abs() / count > 30 ||
        (r - b).abs() / count > 30) {
      throw const MeasurementQualityException(
        'Reference paper is clipped or strongly colored. Select clean, evenly lit reference paper.',
      );
    }
  }
}
