import 'dart:math' as math;

/// Non-linear pointer acceleration with sub-pixel remainder preservation.
/// Slow finger movements remain 1:1 for precision; fast flicks cross dual monitors effortlessly.
class PointerAccelerator {
  double _remX = 0.0;
  double _remY = 0.0;

  void reset() {
    _remX = 0.0;
    _remY = 0.0;
  }

  (int, int) transform(double rawDx, double rawDy, double sensitivity) {
    final speed = math.sqrt(rawDx * rawDx + rawDy * rawDy);
    if (speed == 0) return (0, 0);

    final curve = (0.75 + 0.06 * math.pow(speed, 1.25)).clamp(0.75, 3.8);
    final gain = sensitivity * curve;

    final scaledX = rawDx * gain + _remX;
    final scaledY = rawDy * gain + _remY;

    final outX = scaledX.truncate();
    final outY = scaledY.truncate();

    _remX = scaledX - outX;
    _remY = scaledY - outY;

    return (outX, outY);
  }
}
