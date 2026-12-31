import 'package:flutter/material.dart';

/// BizFlo's compact three-part mark, matching the selected royal-blue app icon.
class BizFloMark extends StatelessWidget {
  const BizFloMark({super.key, this.size = 48});

  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox.square(
        dimension: size,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: scheme.onSurface,
            borderRadius: BorderRadius.circular(size * 0.22),
          ),
          child: CustomPaint(painter: _BizFloMarkPainter(scheme.surface)),
        ),
      );
  }
}

class _BizFloMarkPainter extends CustomPainter {
  _BizFloMarkPainter(this.ink);
  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.width / 108;
    canvas.save();
    canvas.scale(scale);
    final white = Paint()..color = ink;
    final lightBlue = Paint()..color = ink.withValues(alpha: .6);
    canvas.drawRRect(
      RRect.fromRectAndRadius(const Rect.fromLTWH(29, 27, 14, 54), const Radius.circular(7)),
      white,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(const Rect.fromLTWH(54, 27, 25, 23), const Radius.circular(7)),
      lightBlue,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(const Rect.fromLTWH(51, 58, 28, 23), const Radius.circular(7)),
      white,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _BizFloMarkPainter oldDelegate) => oldDelegate.ink != ink;
}
