import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';

/// 无动画按钮：只在 onTap 时回调，不做按压动画，避免与输入框的焦点重建冲突。
class SheetActionButton extends StatelessWidget {
  const SheetActionButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.filled = true,
    this.expand = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool filled;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    final colorScheme = context.colorScheme;
    final background = filled ? colorScheme.primary : null;
    final foreground = filled ? colorScheme.onPrimary : colorScheme.onSurface;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onPressed,
      child: Container(
        width: expand ? double.infinity : null,
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(24),
          border: filled ? null : Border.all(color: colorScheme.outlineVariant),
        ),
        child: Opacity(
          opacity: enabled ? 1 : 0.4,
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: AppTextStyle.callout
                .of(context)
                .copyWith(color: foreground, fontWeight: FontWeight.w600),
          ),
        ),
      ),
    );
  }
}

/// 无动画选项块：用于等级、提现方式这类单选。
class SheetChoiceChip extends StatelessWidget {
  const SheetChoiceChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        decoration: BoxDecoration(
          color: selected
              ? context.colorScheme.secondaryContainer
              : context.colorScheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(
          label,
          style: AppTextStyle.footnote
              .of(context)
              .copyWith(
                color: selected
                    ? context.colorScheme.onSecondaryContainer
                    : context.colorScheme.onSurfaceVariant,
              ),
        ),
      ),
    );
  }
}
