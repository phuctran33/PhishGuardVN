import 'package:flutter/material.dart';

import 'guard_theme.dart';

enum ScanPhase {
  idle,
  ready,
  connecting,
  waking,
  scanning,
  benign,
  phishing,
  error,
}

/// A vector identity shared by the small brand mark and the reactive illustration.
class ScanShield extends StatefulWidget {
  const ScanShield({
    super.key,
    this.phase = ScanPhase.idle,
    this.compact = false,
  });

  final ScanPhase phase;
  final bool compact;

  @override
  State<ScanShield> createState() => _ScanShieldState();
}

class _ScanShieldState extends State<ScanShield>
    with SingleTickerProviderStateMixin {
  late final _sweep = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncMotion();
  }

  @override
  void didUpdateWidget(ScanShield oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.phase != widget.phase ||
        oldWidget.compact != widget.compact) {
      _syncMotion();
    }
  }

  void _syncMotion() {
    final shouldSweep =
        !widget.compact &&
        widget.phase == ScanPhase.scanning &&
        !MediaQuery.disableAnimationsOf(context);
    if (shouldSweep) {
      if (!_sweep.isAnimating) _sweep.repeat(reverse: true);
    } else if (_sweep.isAnimating) {
      _sweep.stop();
    }
  }

  @override
  void dispose() {
    _sweep.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: RepaintBoundary(
      child: CustomPaint(
        painter: _ShieldPainter(
          GuardPalette.of(context),
          widget.phase,
          widget.compact,
          MediaQuery.disableAnimationsOf(context) ? null : _sweep,
        ),
        child: const SizedBox.expand(),
      ),
    ),
  );
}

class _ShieldPainter extends CustomPainter {
  _ShieldPainter(this.palette, this.phase, this.compact, this.sweep)
    : super(repaint: sweep);

  final GuardPalette palette;
  final ScanPhase phase;
  final bool compact;
  final Animation<double>? sweep;

  static const lime = Color(0xFFD9ED83);
  static const petrol = Color(0xFF17453F);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..isAntiAlias = true;
    canvas.save();
    if (compact) {
      canvas.scale(size.width / 64, size.height / 64);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTWH(0, 0, 64, 64),
          const Radius.circular(16),
        ),
        paint..color = petrol,
      );
      canvas.translate(32, 30);
      canvas.scale(.32);
    } else {
      const width = 344.0;
      const height = 204.0;
      final scale = (size.width / width).clamp(0.0, size.height / height);
      canvas.translate(
        (size.width - width * scale) / 2,
        (size.height - height * scale) / 2,
      );
      canvas.scale(scale);
      _field(canvas, paint);
      canvas.translate(169, 94);
    }

    final shield = Path()
      ..moveTo(0, -53)
      ..cubicTo(18, -44, 36, -37, 49, -36)
      ..quadraticBezierTo(55, -36, 55, -30)
      ..lineTo(55, 4)
      ..cubicTo(55, 31, 33, 51, 4, 64)
      ..quadraticBezierTo(0, 66, -4, 64)
      ..cubicTo(-33, 51, -55, 31, -55, 4)
      ..lineTo(-55, -30)
      ..quadraticBezierTo(-55, -36, -49, -36)
      ..cubicTo(-36, -37, -18, -44, 0, -53)
      ..close();

    if (compact) {
      canvas.drawPath(shield, paint..color = const Color(0xFF6BD4B0));
      _face(canvas, paint, petrol);
      canvas.restore();
      return;
    }

    // The shield's offset edge gives the illustration depth without a raster asset.
    canvas.drawOval(
      const Rect.fromLTWH(-62, 67, 124, 16),
      paint..color = palette.ink.withValues(alpha: .10),
    );
    canvas.drawPath(shield.shift(const Offset(11, 9)), paint..color = petrol);
    final shell = switch (phase) {
      ScanPhase.phishing => const Color(0xFFF5B5B8),
      ScanPhase.error => const Color(0xFFF1C991),
      ScanPhase.benign => const Color(0xFF8FDCB5),
      _ => const Color(0xFF81C9B0),
    };
    canvas.drawPath(shield, paint..color = shell);
    canvas.drawPath(
      shield,
      paint
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = petrol,
    );
    paint.style = PaintingStyle.fill;
    canvas.save();
    canvas.clipPath(shield);
    final bevel = Path()
      ..moveTo(-60, -45)
      ..lineTo(-6, -56)
      ..lineTo(-6, 68)
      ..lineTo(-28, 50)
      ..lineTo(-60, 13)
      ..close();
    canvas.drawPath(bevel, paint..color = Colors.white.withValues(alpha: .20));
    if (phase == ScanPhase.scanning) {
      final y = -46 + (sweep?.value ?? .5) * 102;
      canvas.drawRect(
        Rect.fromLTWH(-55, y - 13, 110, 13),
        paint..color = lime.withValues(alpha: .26),
      );
      canvas.drawLine(
        Offset(-55, y),
        Offset(55, y),
        paint
          ..color = lime
          ..strokeWidth = 2.5,
      );
    }
    canvas.restore();
    _face(canvas, paint, petrol);
    canvas.restore();
  }

  void _face(Canvas canvas, Paint paint, Color color) {
    paint.color = color;
    for (final x in [-19.0, 19.0]) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: Offset(x, 1),
            width: compact ? 10 : 7,
            height: 17,
          ),
          const Radius.circular(5),
        ),
        paint,
      );
    }
    if (compact) return;
    final expression = Path()..moveTo(-8, 20);
    if (phase == ScanPhase.phishing || phase == ScanPhase.error) {
      expression.lineTo(8, 20);
    } else {
      expression.quadraticBezierTo(0, 27, 8, 20);
    }
    canvas.drawPath(
      expression,
      paint
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 2.6
        ..style = PaintingStyle.stroke,
    );
    paint.style = PaintingStyle.fill;
  }

  void _field(Canvas canvas, Paint paint) {
    canvas.clipRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(0, 0, 344, 204),
        const Radius.circular(24),
      ),
    );
    canvas.drawColor(palette.panel, BlendMode.src);
    paint.color = palette.primary.withValues(alpha: .20);
    for (var x = 18; x < 344; x += 14) {
      for (var y = 16; y < 204; y += 14) {
        canvas.drawCircle(Offset(x.toDouble(), y.toDouble()), 1, paint);
      }
    }
    paint
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = palette.primary.withValues(alpha: .25);
    const center = Offset(169, 96);
    for (final radius in [64.0, 82.0]) {
      canvas.drawCircle(center, radius, paint);
    }
    for (final corner in [
      const Offset(63, 27),
      const Offset(275, 27),
      const Offset(63, 173),
      const Offset(275, 173),
    ]) {
      final dx = corner.dx < center.dx ? 17.0 : -17.0;
      final dy = corner.dy < center.dy ? 17.0 : -17.0;
      canvas.drawPath(
        Path()
          ..moveTo(corner.dx + dx, corner.dy)
          ..lineTo(corner.dx, corner.dy)
          ..lineTo(corner.dx, corner.dy + dy),
        paint..strokeWidth = 2,
      );
    }
    paint.style = PaintingStyle.fill;
    canvas.drawPath(
      Path()
        ..moveTo(282, 41)
        ..quadraticBezierTo(285, 56, 299, 58)
        ..quadraticBezierTo(285, 61, 282, 75)
        ..quadraticBezierTo(280, 61, 266, 58)
        ..quadraticBezierTo(280, 56, 282, 41)
        ..close(),
      paint..color = lime,
    );
  }

  @override
  bool shouldRepaint(_ShieldPainter oldDelegate) =>
      oldDelegate.palette != palette ||
      oldDelegate.phase != phase ||
      oldDelegate.compact != compact ||
      oldDelegate.sweep != sweep;
}
