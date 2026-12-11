/// Measures migration as a projection onto the lane from origin to solvent front.
double? calculateRf({
  required ({double x, double y}) origin,
  required ({double x, double y}) front,
  required ({double x, double y}) band,
}) {
  final dx = front.x - origin.x;
  final dy = front.y - origin.y;
  final lengthSquared = dx * dx + dy * dy;
  if (!lengthSquared.isFinite || lengthSquared == 0) return null;

  final projection = (band.x - origin.x) * dx + (band.y - origin.y) * dy;
  final rf = projection / lengthSquared;
  return rf.isFinite && rf >= 0 && rf <= 1 ? rf : null;
}
