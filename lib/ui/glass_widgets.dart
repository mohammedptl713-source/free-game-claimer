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

  Color get canvasTop => isDark
      ? (oled ? const Color(0xFF000000) : const Color(0xFF070A12))
      : const Color(0xFFEEF4FF);
  Color get canvasBottom => isDark
      ? (oled ? const Color(0xFF000000) : const Color(0xFF0D1322))
      : const Color(0xFFF8FAFC);

  Color get blobOne => palette.orbOne.withOpacity(isDark ? (oled ? 0.12 : 0.22) : 0.28);
  Color get blobTwo => palette.orbTwo.withOpacity(isDark ? (oled ? 0.10 : 0.20) : 0.24);
  Color get blobThree => palette.orbThree.withOpacity(isDark ? (oled ? 0.06 : 0.12) : 0.18);

  Color get surface => isDark
      ? Colors.white.withOpacity(oled ? 0.06 : 0.08)
      : Colors.white.withOpacity(0.68);
  Color get surfaceStrong => isDark
      ? (oled
          ? const Color(0xFF080A0F).withOpacity(0.88)
          : const Color(0xFF131A2A).withOpacity(0.80))
      : Colors.white.withOpacity(0.86);
  Color get border => isDark
      ? Colors.white.withOpacity(0.16)
      : Colors.white.withOpacity(0.92);
  Color get subtleBorder => isDark
      ? Colors.white.withOpacity(0.10)
      : const Color(0xFFCBD5E1).withOpacity(0.55);

  Color get textPrimary =>
      isDark ? const Color(0xFFF8FAFC) : const Color(0xFF0F172A);
  Color get textSecondary =>
      isDark ? const Color(0xFF94A3B8) : const Color(0xFF475569);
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
            return Stack(
              children: [
                Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [g.canvasTop, g.canvasBottom],
                      ),
                    ),
                  ),
                ),
                Positioned(
                    top: -90,
                    left: -70,
                    child: _GlowOrb(size: 260, color: g.blobOne)),
                Positioned(
                    top: 180,
                    right: -90,
                    child: _GlowOrb(size: 280, color: g.blobTwo)),
                Positioned(
                    bottom: -80,
                    left: 40,
                    child: _GlowOrb(size: 240, color: g.blobThree)),
                child,
              ],
            );
          },
        );
      },
    );
  }
}

class _GlowOrb extends StatelessWidget {
  final double size;
  final Color color;

  const _GlowOrb({required this.size, required this.color});

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: ImageFiltered(
        imageFilter: ImageFilter.blur(sigmaX: 60, sigmaY: 60),
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(shape: BoxShape.circle, color: color),
        ),
      ),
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
    this.borderRadius = 20,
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
    final effectiveBlur = blur ?? ThemeController.instance.glassBlur.value;

    final inner = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: strong ? g.surfaceStrong : g.surface,
        borderRadius: BorderRadius.circular(borderRadius),
        border: Border.all(color: borderColor ?? g.border, width: 1.0),
      ),
      child: child,
    );

    return Container(
      margin: margin,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(borderRadius),
        boxShadow: [
          BoxShadow(
            color: isDark
                ? Colors.black.withOpacity(0.28)
                : const Color(0xFF0F172A).withOpacity(0.07),
            blurRadius: isDark ? 20 : 24,
            offset: const Offset(0, 8),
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
    duration: const Duration(milliseconds: 1100),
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
        final alpha = isDark
            ? 0.06 + (_ctrl.value * 0.08)
            : 0.45 + (_ctrl.value * 0.25);
        return Container(
          height: widget.height,
          margin: const EdgeInsets.only(bottom: 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            color: Colors.white.withOpacity(alpha),
            border: Border.all(
              color: Colors.white.withOpacity(isDark ? 0.12 : 0.7),
            ),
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
            Text('Launch', style: TextStyle(fontSize: 10, color: g.textSecondary)),
            Text('All-Time Low',
                style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF16A34A))),
            Text('Today',
                style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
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
        colors: [lineColor.withOpacity(0.32), lineColor.withOpacity(0.02)],
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height));
    canvas.drawPath(fillPath, fillPaint);

    final strokePaint = Paint()
      ..color = lineColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(path, strokePaint);

    // Highlight last point
    final lastNorm = (values.last / maxVal).clamp(0.0, 1.0);
    final lastY = size.height - (lastNorm * (size.height - 14)) - 7;
    canvas.drawCircle(Offset(size.width, lastY), 4.5, Paint()..color = lineColor);
  }

  @override
  bool shouldRepaint(covariant _PriceSparklinePainter oldDelegate) =>
      oldDelegate.values != values || oldDelegate.lineColor != lineColor;
}
