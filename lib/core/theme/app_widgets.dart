import 'package:flutter/material.dart';
import 'package:rautrex_test/core/theme/app_colors.dart';
import 'package:rautrex_test/core/theme/app_theme.dart';
import 'package:rautrex_test/core/theme/app_typography.dart';
import 'package:rautrex_test/core/utils/currency_utils.dart';

/// Shared elevated surface with radius 20, 1px hairline border, and a soft 4% shadow.
class PremiumCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final Gradient? gradient;
  final Color? color;
  final VoidCallback? onTap;

  const PremiumCard({
    super.key,
    required this.child,
    this.padding,
    this.margin,
    this.gradient,
    this.color,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final radius = BorderRadius.circular(AppTheme.cardRadius);
    final inner = padding != null ? Padding(padding: padding!, child: child) : child;

    return Container(
      margin: margin,
      decoration: BoxDecoration(
        color: gradient == null ? (color ?? c.surface) : null,
        gradient: gradient,
        borderRadius: radius,
        boxShadow: [
          BoxShadow(
            color: c.cardShadow,
            blurRadius: 24,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Card(
        elevation: 0,
        margin: EdgeInsets.zero,
        color: AppColors.transparent,
        surfaceTintColor: AppColors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: BorderSide(color: c.borderHairline, width: 1),
        ),
        clipBehavior: Clip.antiAlias,
        child: onTap != null
            ? InkWell(
                borderRadius: radius,
                onTap: onTap,
                child: inner,
              )
            : inner,
      ),
    );
  }
}

/// Subtle uppercase section header following an 8pt layout rhythm.
class SectionHeader extends StatelessWidget {
  final String title;
  final Widget? trailing;

  const SectionHeader({
    super.key,
    required this.title,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Flexible(
          child: Text(
            title,
            style: AppTypography.sectionLabel(context),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        ?trailing,
      ],
    );
  }
}

/// Subtle 240ms fade + slight upward slide on initial appearance.
class FadeSlideIn extends StatelessWidget {
  final Widget child;
  final Duration duration;
  final int index;

  const FadeSlideIn({
    super.key,
    required this.child,
    this.duration = const Duration(milliseconds: 240),
    this.index = 0,
  });

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) {
      return child;
    }
    final delayMs = (index.clamp(0, 6)) * 20;
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: 1),
      duration: Duration(milliseconds: duration.inMilliseconds + delayMs),
      curve: Curves.easeOutCubic,
      builder: (context, value, widgetChild) {
        return Opacity(
          opacity: value.clamp(0.0, 1.0),
          child: Transform.translate(
            offset: Offset(0, (1 - value) * 8),
            child: widgetChild,
          ),
        );
      },
      child: child,
    );
  }
}

/// Counts smoothly to [paise] using Curves.easeOutCubic and tabular figures.
class AnimatedPaiseText extends StatelessWidget {
  final int paise;
  final TextStyle style;
  final bool showPositiveSign;

  const AnimatedPaiseText({
    super.key,
    required this.paise,
    required this.style,
    this.showPositiveSign = false,
  });

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) {
      return Text(
        CurrencyUtils.formatPaiseToRupees(
          paise,
          showPositiveSign: showPositiveSign,
        ),
        style: style,
      );
    }

    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: paise.toDouble()),
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
      builder: (context, animatedVal, _) {
        return Text(
          CurrencyUtils.formatPaiseToRupees(
            animatedVal.round(),
            showPositiveSign: showPositiveSign,
          ),
          style: style,
        );
      },
    );
  }
}

/// Zero-dependency silver shimmer sweep used instead of loading spinners.
class SilverShimmer extends StatefulWidget {
  final Widget child;

  const SilverShimmer({super.key, required this.child});

  @override
  State<SilverShimmer> createState() => _SilverShimmerState();
}

class _SilverShimmerState extends State<SilverShimmer>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.stop();
    } else if (!_controller.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final slide = -1.0 + (2.0 * _controller.value);
        return ShaderMask(
          blendMode: BlendMode.srcATop,
          shaderCallback: (bounds) {
            return LinearGradient(
              begin: Alignment(-1.0 + slide, -0.2),
              end: Alignment(1.0 + slide, 0.2),
              colors: [
                c.shimmerBase,
                c.shimmerHighlight,
                c.shimmerBase,
              ],
              stops: const [0.2, 0.5, 0.8],
            ).createShader(bounds);
          },
          child: child,
        );
      },
      child: widget.child,
    );
  }
}

class ShimmerBox extends StatelessWidget {
  final double? width;
  final double height;
  final double radius;

  const ShimmerBox({
    super.key,
    this.width,
    required this.height,
    this.radius = 12,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: c.shimmerBase,
        borderRadius: BorderRadius.circular(radius),
      ),
    );
  }
}

class HomeLoadingSkeleton extends StatelessWidget {
  const HomeLoadingSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return SilverShimmer(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: const [
          ShimmerBox(height: 156, radius: 20),
          SizedBox(height: 16),
          ShimmerBox(height: 190, radius: 20),
          SizedBox(height: 16),
          ShimmerBox(height: 120, radius: 20),
          SizedBox(height: 16),
          ShimmerBox(height: 160, radius: 20),
        ],
      ),
    );
  }
}

class RautrexFilterChip extends StatelessWidget {
  final String label;
  final bool selected;
  final ValueChanged<bool> onSelected;

  const RautrexFilterChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final bg = selected ? c.accent : c.surface;
    final fg = selected ? c.onAccent : c.textPrimary;
    final borderColor = selected ? c.accent : c.silver;

    final labelStyle = TextStyle(
      fontFamily: AppTypography.fontFamily,
      fontSize: 12.5,
      fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
      color: fg,
    );

    return FilterChip(
      label: Text(label, style: labelStyle),
      selected: selected,
      onSelected: onSelected,
      showCheckmark: false,
      visualDensity: VisualDensity.compact,
      backgroundColor: c.surface,
      selectedColor: c.accent,
      color: WidgetStateProperty.all(bg),
      side: BorderSide(color: borderColor, width: 1),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTheme.chipRadius),
      ),
      labelStyle: labelStyle,
    );
  }
}

class TransactionsLoadingSkeleton extends StatelessWidget {
  const TransactionsLoadingSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return SilverShimmer(
      child: ListView.separated(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
        itemCount: 6,
        separatorBuilder: (context, index) => const SizedBox(height: 12),
        itemBuilder: (context, index) => const ShimmerBox(height: 64, radius: 16),
      ),
    );
  }
}
