import 'package:flutter/material.dart';

import 'airflow_theme.dart';

/// Lightweight interactive button with macOS pointer cursor and subtle hover fill.
class ZenHoverButton extends StatefulWidget {
  const ZenHoverButton({
    super.key,
    required this.onTap,
    required this.child,
    this.padding = const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
    this.borderRadius = 8,
    this.borderColor,
    this.restColor = Colors.transparent,
    this.hoverColor,
  });

  final VoidCallback? onTap;
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double borderRadius;
  final Color? borderColor;
  final Color restColor;
  final Color? hoverColor;

  @override
  State<ZenHoverButton> createState() => _ZenHoverButtonState();
}

class _ZenHoverButtonState extends State<ZenHoverButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.af;
    final enabled = widget.onTap != null;
    final bg = (_hovered && enabled)
        ? (widget.hoverColor ?? colors.hoverSurface)
        : widget.restColor;

    return MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        behavior: HitTestBehavior.opaque,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          curve: Curves.easeOut,
          padding: widget.padding,
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(widget.borderRadius),
            border: widget.borderColor != null
                ? Border.all(color: widget.borderColor!)
                : null,
          ),
          child: widget.child,
        ),
      ),
    );
  }
}

/// Sleek two-option segmented control with an elevated floating thumb.
class ZenSegmentedControl extends StatelessWidget {
  const ZenSegmentedControl({
    super.key,
    required this.leftLabel,
    required this.rightLabel,
    required this.isLeftSelected,
    required this.onSelectLeft,
    required this.onSelectRight,
  });

  final String leftLabel;
  final String rightLabel;
  final bool isLeftSelected;
  final VoidCallback onSelectLeft;
  final VoidCallback onSelectRight;

  @override
  Widget build(BuildContext context) {
    final colors = context.af;
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: colors.surfaceSubtle,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: colors.borderSubtle),
      ),
      child: Row(
        children: [
          Expanded(
            child: _SegmentItem(
              label: leftLabel,
              selected: isLeftSelected,
              onTap: onSelectLeft,
            ),
          ),
          Expanded(
            child: _SegmentItem(
              label: rightLabel,
              selected: !isLeftSelected,
              onTap: onSelectRight,
            ),
          ),
        ],
      ),
    );
  }
}

class _SegmentItem extends StatefulWidget {
  const _SegmentItem({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_SegmentItem> createState() => _SegmentItemState();
}

class _SegmentItemState extends State<_SegmentItem> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.af;
    final selected = widget.selected;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        behavior: HitTestBehavior.opaque,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(vertical: 7),
          decoration: BoxDecoration(
            color: selected
                ? colors.surface
                : (_hovered
                      ? colors.hoverSurface.withValues(alpha: 0.5)
                      : Colors.transparent),
            borderRadius: BorderRadius.circular(999),
            boxShadow: selected
                ? [
                    BoxShadow(
                      color: colors.foreground.withValues(alpha: 0.06),
                      blurRadius: 6,
                      offset: const Offset(0, 1),
                    ),
                  ]
                : null,
          ),
          child: Text(
            widget.label,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
              color: selected ? colors.foreground : colors.muted,
            ),
          ),
        ),
      ),
    );
  }
}

/// Unified minimalist sub-page header with back pill, centered title, and optional trailing widget.
class ZenSubHeader extends StatelessWidget {
  const ZenSubHeader({
    super.key,
    required this.title,
    required this.onBack,
    this.trailing,
  });

  final String title;
  final VoidCallback onBack;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final colors = context.af;
    return Container(
      padding: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: colors.borderSubtle)),
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: ZenHoverButton(
              onTap: onBack,
              padding: const EdgeInsets.fromLTRB(4, 4, 10, 4),
              borderRadius: 999,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.chevron_left_rounded,
                    size: 18,
                    color: colors.muted,
                  ),
                  Text(
                    '返回',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: colors.muted,
                    ),
                  ),
                ],
              ),
            ),
          ),
          Text(
            title,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              letterSpacing: -0.2,
              color: colors.foreground,
            ),
          ),
          if (trailing != null)
            Align(alignment: Alignment.centerRight, child: trailing!),
        ],
      ),
    );
  }
}

/// Focus-illuminated rounded input capsule.
class ZenTextField extends StatefulWidget {
  const ZenTextField({
    super.key,
    required this.controller,
    required this.hint,
    this.label,
    this.obscureText = false,
    this.trailing,
    this.leading,
    this.textAlign = TextAlign.start,
    this.keyboardType,
    this.textInputAction,
    this.onSubmitted,
    this.borderRadius = 14,
    this.verticalPadding = 12,
  });

  final TextEditingController controller;
  final String hint;
  final String? label;
  final bool obscureText;
  final Widget? trailing;
  final Widget? leading;
  final TextAlign textAlign;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final ValueChanged<String>? onSubmitted;
  final double borderRadius;
  final double verticalPadding;

  @override
  State<ZenTextField> createState() => _ZenTextFieldState();
}

class _ZenTextFieldState extends State<ZenTextField> {
  final FocusNode _focusNode = FocusNode();
  bool _focused = false;

  @override
  void initState() {
    super.initState();
    _focusNode.addListener(() {
      if (mounted) setState(() => _focused = _focusNode.hasFocus);
    });
  }

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.af;
    final capsule = AnimatedContainer(
      duration: const Duration(milliseconds: 160),
      curve: Curves.easeOut,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        color: _focused ? colors.surface : colors.surfaceSubtle,
        borderRadius: BorderRadius.circular(widget.borderRadius),
        border: Border.all(
          color: _focused
              ? colors.foreground.withValues(alpha: 0.35)
              : colors.borderSubtle,
        ),
        boxShadow: _focused
            ? [
                BoxShadow(
                  color: colors.foreground.withValues(alpha: 0.05),
                  blurRadius: 10,
                  offset: const Offset(0, 2),
                ),
              ]
            : null,
      ),
      child: Row(
        children: [
          if (widget.leading != null) ...[
            widget.leading!,
            const SizedBox(width: 8),
          ],
          Expanded(
            child: TextField(
              focusNode: _focusNode,
              controller: widget.controller,
              obscureText: widget.obscureText,
              textAlign: widget.textAlign,
              keyboardType: widget.keyboardType,
              textInputAction: widget.textInputAction,
              onSubmitted: widget.onSubmitted,
              style: TextStyle(fontSize: 12.5, color: colors.foreground),
              decoration: InputDecoration(
                isDense: true,
                border: InputBorder.none,
                hintText: widget.hint,
                hintStyle: TextStyle(fontSize: 12, color: colors.placeholder),
                contentPadding: EdgeInsets.symmetric(
                  vertical: widget.verticalPadding,
                ),
              ),
            ),
          ),
          if (widget.trailing != null) ...[
            const SizedBox(width: 6),
            widget.trailing!,
          ],
        ],
      ),
    );

    if (widget.label == null) return capsule;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          widget.label!,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w500,
            color: colors.muted,
          ),
        ),
        const SizedBox(height: 6),
        capsule,
      ],
    );
  }
}
