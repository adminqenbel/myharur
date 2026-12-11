import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'logo_outline.dart';

/// Writes one letter at a time, then settles each letter into its final ink.
class WritingWordmark extends StatelessWidget {
  final double progress;
  final double width;
  const WritingWordmark({super.key, required this.progress, this.width = 248});

  @override
  Widget build(BuildContext context) => Semantics(
        label: 'MyHarur',
        image: true,
        child: SizedBox(
          width: width,
          height: width / kLogoOutlineAspect,
          child: CustomPaint(
            painter: _WritingPainter(progress, Theme.of(context).brightness),
          ),
        ),
      );
}

class _WritingPainter extends CustomPainter {
  final double progress;
  final Brightness brightness;
  _WritingPainter(this.progress, this.brightness);
  static Size? _size;
  static List<ui.Path> _paths = [];

  @override
  void paint(Canvas canvas, Size size) {
    if (_size != size) {
      _size = size;
      _paths = buildWordmarkPaths(size);
    }
    final shader = ui.Gradient.linear(
        Offset.zero,
        Offset(size.width, 0),
        brightness == Brightness.dark
            ? const [Color(0xFF9BCBFF), Color(0xFF5AA5FF), Color(0xFF60CBFF)]
            : const [Color(0xFF092449), Color(0xFF0755AC), Color(0xFF058EE8)],
        const [0, .35, 1]);
    final ink = Paint()
      ..shader = shader
      ..isAntiAlias = true;
    final pen = Paint()
      ..shader = shader
      ..style = PaintingStyle.stroke
      ..strokeWidth = size.width / 150
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    for (var index = 0; index < _paths.length; index++) {
      final letter =
          (progress.clamp(0.0, 1.0) * _paths.length - index).clamp(0.0, 1.0);
      if (letter == 0) break;
      final path = _paths[index];
      if (letter == 1) {
        canvas.drawPath(path, ink);
        continue;
      }
      final metrics = path.computeMetrics().toList();
      var remaining =
          metrics.fold<double>(0, (sum, metric) => sum + metric.length) *
              (letter / .78).clamp(0.0, 1.0);
      for (final metric in metrics) {
        if (remaining <= 0) break;
        final end = remaining.clamp(0.0, metric.length);
        canvas.drawPath(metric.extractPath(0, end), pen);
        if (remaining <= metric.length && letter < .78) {
          final tip = metric.getTangentForOffset(end)?.position;
          if (tip != null) {
            canvas.drawCircle(tip, size.width / 110,
                Paint()..color = const Color(0xFF159AE8));
          }
        }
        remaining -= metric.length;
      }
      if (letter > .65) {
        canvas.saveLayer(
            Offset.zero & size,
            Paint()
              ..color = Colors.white
                  .withValues(alpha: ((letter - .65) / .35).clamp(0.0, 1.0)));
        canvas.drawPath(path, ink);
        canvas.restore();
      }
    }
  }

  @override
  bool shouldRepaint(covariant _WritingPainter old) =>
      old.progress != progress || old.brightness != brightness;
}
