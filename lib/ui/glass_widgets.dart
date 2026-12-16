import 'dart:ui';

import 'package:flutter/material.dart';

import '../services/theme_controller.dart';

class GlassColors {
  final bool isDark;
  final GlassAccent palette;
  final bool oled;

  GlassColors(this.isDark, [GlassAccent? overridePalette, bool? overrideOled])
      : palette = overridePalette ?? ThemeController.instance.accent.value,
        oled = overrideOled ?? ThemeController.instance.oledBlack.value;

  // Authentic iOS systemGroupedBackground
  Color get canvasTop => isDark
      ? (oled ? const Color(0xFF000000) : const Color(0xFF0C0C0E))
      : const Color(0xFFF2F2F7);
  Color get canvasBottom => canvasTop;

  // Clean elevated iOS secondarySystemGroupedBackground
  Color get surface =>
      isDark ? const Color(0xFF1C1C1E) : const Color(0xFFFFFFFF);
  Color get surfaceStrong => isDark
      ? const Color(0xFF1C1C1E).withOpacity(0.84)
      : const Color(0xFFF9F9FB).withOpacity(0.86);

  // Subtle iOS hairline separators
  Color get border => isDark
      ? const Color(0xFFFFFFFF).withOpacity(0.08)
      : const Color(0xFF3C3C43).withOpacity(0.10);
  Color get subtleBorder => isDark
      ? const Color(0xFF38383A)
      : const Color(0xFFC6C6C8).withOpacity(0.55);

  // Apple HIG label colors
  Color get textPrimary =>
      isDark ? const Color(0xFFFFFFFF) : const Color(0xFF000000);
  Color get textSecondary =>
      isDark ? const Color(0xFF8E8E93) : const Color(0xFF6C6C70);
  Color get accent => isDark ? palette.primaryDark : palette.primaryLight;
}

class GlassBackdrop extends StatelessWidget {
  final Widget child;

  const GlassBackdrop({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<GlassAccent>(
      valueListenable: ThemeController.instance.accent,
      builder: (_, palette, __) {
        return ValueListenableBuilder<bool>(
          valueListenable: ThemeController.instance.oledBlack,
          builder: (_, oled, __) {
            final g = GlassColors(
              Theme.of(context).brightness == Brightness.dark,
              palette,
              oled,
            );
            return ColoredBox(
              color: g.canvasTop,
              child: child,
            );
          },
        );
      },
    );
  }
}

class GlassContainer extends StatelessWidget {
  final Widget child;
  final double borderRadius;
  final double? blur;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final bool strong;
  final Color? borderColor;

  const GlassContainer({
    super.key,
    required this.child,
    this.borderRadius = 16,
    this.blur,
    this.padding,
    this.margin,
    this.strong = false,
    this.borderColor,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final g = GlassColors(isDark);
    final effectiveBlur =
        strong ? (blur ?? ThemeController.instance.glassBlur.value) : 0.0;

    final inner = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: strong ? g.surfaceStrong : g.surface,
        borderRadius: BorderRadius.circular(borderRadius),
        border: Border.all(
          color: borderColor ?? g.border,
          width: 0.6,
        ),
      ),
      child: child,
    );

    return Container(
      margin: margin,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(borderRadius),
        boxShadow: isDark
            ? null
            : [
                BoxShadow(
                  color: Colors.black.withOpacity(0.035),
                  blurRadius: 12,
                  offset: const Offset(0, 2),
                ),
              ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(borderRadius),
        child: effectiveBlur > 0.5
            ? BackdropFilter(
                filter: ImageFilter.blur(
                    sigmaX: effectiveBlur, sigmaY: effectiveBlur),
                child: inner,
              )
            : inner,
      ),
    );
  }
}

class GlassShimmerCard extends StatefulWidget {
  final double height;
  const GlassShimmerCard({super.key, this.height = 180});

  @override
  State<GlassShimmerCard> createState() => _GlassShimmerCardState();
}

class _GlassShimmerCardState extends State<GlassShimmerCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1000),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (_, __) {
        final base = isDark ? const Color(0xFF1C1C1E) : const Color(0xFFE5E5EA);
        final hi = isDark ? const Color(0xFF2C2C2E) : const Color(0xFFF2F2F7);
        return Container(
          height: widget.height,
          margin: const EdgeInsets.only(bottom: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            color: Color.lerp(base, hi, _ctrl.value),
          ),
        );
      },
    );
  }
}

class PriceHistoryChart extends StatelessWidget {
  final double normalPrice;
  final double currentPrice;
  final double allTimeLow;
  final Color accentColor;

  const PriceHistoryChart({
    super.key,
    required this.normalPrice,
    required this.currentPrice,
    required this.allTimeLow,
    required this.accentColor,
  });

  @override
  Widget build(BuildContext context) {
    final g = GlassColors(Theme.of(context).brightness == Brightness.dark);
    final safeNormal = normalPrice > 0 ? normalPrice : (currentPrice * 1.5 + 1);
    final points = <double>[
      safeNormal,
      safeNormal * 0.88,
      safeNormal * 0.65,
      allTimeLow,
      safeNormal * 0.72,
      currentPrice,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: 82,
          width: double.infinity,
          child: CustomPaint(
            painter: _PriceSparklinePainter(
              values: points,
              maxVal: safeNormal,
              lineColor: accentColor,
            ),
          ),
        ),
        const SizedBox(height: 4),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text('Launch', style: TextStyle(fontSize: 11, color: g.textSecondary)),
            const Text('All-Time Low',
                style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF34C759))),
            Text('Today',
                style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: accentColor)),
          ],
        ),
      ],
    );
  }
}

class _PriceSparklinePainter extends CustomPainter {
  final List<double> values;
  final double maxVal;
  final Color lineColor;

  const _PriceSparklinePainter({
    required this.values,
    required this.maxVal,
    required this.lineColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (values.length < 2 || maxVal <= 0) return;
    final path = Path();
    final fillPath = Path();
    final stepX = size.width / (values.length - 1);

    for (var i = 0; i < values.length; i++) {
      final x = i * stepX;
      final norm = (values[i] / maxVal).clamp(0.0, 1.0);
      final y = size.height - (norm * (size.height - 14)) - 7;
      if (i == 0) {
        path.moveTo(x, y);
        fillPath.moveTo(x, size.height);
        fillPath.lineTo(x, y);
      } else {
        path.lineTo(x, y);
        fillPath.lineTo(x, y);
      }
    }
    fillPath.lineTo(size.width, size.height);
    fillPath.close();

    final fillPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [lineColor.withOpacity(0.22), lineColor.withOpacity(0.0)],
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height));
    canvas.drawPath(fillPath, fillPaint);

    final strokePaint = Paint()
      ..color = lineColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(path, strokePaint);

    final lastNorm = (values.last / maxVal).clamp(0.0, 1.0);
    final lastY = size.height - (lastNorm * (size.height - 14)) - 7;
    canvas.drawCircle(Offset(size.width, lastY), 4.0, Paint()..color = lineColor);
  }

  @override
  bool shouldRepaint(covariant _PriceSparklinePainter oldDelegate) =>
      oldDelegate.values != values || oldDelegate.lineColor != lineColor;
}
