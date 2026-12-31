import 'dart:ui';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

/// The spring of yfcm: what a finger let go of goes on with the same speed and settles.
final spring = SpringDescription.withDampingRatio(mass: 1, stiffness: 195, ratio: 20.9 / 27.93);

/// Time for something that has no finger on it. Calm people get a short fade.
Duration pace(BuildContext context, [int ms = 300]) => Duration(milliseconds: context.yfCalm ? 120 : ms);

/// A pane of glass over a picture. All panes of one page share one blur when they stand in a [BackdropGroup].
class Glass extends StatelessWidget {
  const Glass({super.key, required this.child, this.radius = 16, this.padding = EdgeInsets.zero, this.tint});
  final Widget child;
  final double radius;
  final EdgeInsets padding;
  final Color? tint;

  @override
  Widget build(BuildContext context) {
    final round = BorderRadius.circular(radius);
    final p = context.yf;
    // For people who asked for more contrast there is no glass.
    final plain = MediaQuery.highContrastOf(context);
    final body = DecoratedBox(
      decoration: BoxDecoration(
        color: (tint ?? p.raised).withValues(alpha: plain ? 1 : 0.55),
        borderRadius: round,
        border: Border.all(color: p.ink.withValues(alpha: plain ? 0.6 : 0.12), width: 0.5),
      ),
      child: Padding(padding: padding, child: child),
    );
    if (plain) return body;
    return ClipRRect(
      borderRadius: round,
      child: BackdropFilter.grouped(filter: ImageFilter.blur(sigmaX: 22, sigmaY: 22), child: body),
    );
  }
}

/// Anything a finger presses on the camera page: it shrinks to 0.94, has a name for screen readers and a ring for keys.
class Tap extends StatefulWidget {
  const Tap({
    super.key,
    required this.label,
    required this.child,
    this.onTap,
    this.onHold,
    this.value,
    this.selected,
    this.round = 999,
    this.tip = true,
  });
  final String label;
  final String? value;
  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onHold;
  final bool? selected;
  final double round;

  /// Shows the name when a mouse rests on it.
  final bool tip;

  @override
  State<Tap> createState() => _TapState();
}

class _TapState extends State<Tap> {
  bool _down = false;
  bool _focus = false;

  void _go() {
    HapticFeedback.selectionClick();
    widget.onTap!();
  }

  @override
  Widget build(BuildContext context) {
    final can = widget.onTap != null;
    final body = Semantics(
      container: true,
      button: true,
      enabled: can || widget.onHold != null,
      label: YfWords.of(widget.label),
      value: YfWords.of(widget.value),
      selected: widget.selected,
      onTap: can ? widget.onTap : null,
      onLongPress: widget.onHold,
      excludeSemantics: true,
      child: FocusableActionDetector(
        enabled: can,
        mouseCursor: can ? SystemMouseCursors.click : MouseCursor.defer,
        onShowFocusHighlight: (v) => setState(() => _focus = v),
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              widget.onTap?.call();
              return null;
            },
          ),
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => setState(() => _down = true),
          onTapCancel: () => setState(() => _down = false),
          onTapUp: (_) => setState(() => _down = false),
          onTap: can ? _go : null,
          onLongPress: widget.onHold,
          onSecondaryTap: widget.onHold,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
            child: AnimatedScale(
              scale: _down && !context.yfCalm ? 0.94 : 1,
              duration: const Duration(milliseconds: 110),
              curve: Curves.easeOut,
              child: DecoratedBox(
                position: DecorationPosition.foreground,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(widget.round),
                  border: _focus ? Border.all(color: context.yf.accentText, width: 2) : null,
                ),
                child: Center(widthFactor: 1, heightFactor: 1, child: widget.child),
              ),
            ),
          ),
        ),
      ),
    );
    return widget.tip ? Tooltip(message: YfWords.say(widget.label), excludeFromSemantics: true, child: body) : body;
  }
}

/// A round glass button with an icon.
class GlassButton extends StatelessWidget {
  const GlassButton({
    super.key,
    required this.icon,
    required this.label,
    this.onTap,
    this.onHold,
    this.size = 48,
    this.on = false,
    this.quarters = 0,
    this.value,
  });
  final IconData icon;
  final String label;
  final String? value;
  final VoidCallback? onTap;
  final VoidCallback? onHold;
  final double size;
  final bool on;

  /// Turns the icon, not the button, when the phone is held another way.
  final int quarters;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    return Tap(
      label: label,
      value: value,
      onTap: onTap,
      onHold: onHold,
      selected: on ? true : null,
      child: SizedBox.square(
        dimension: size,
        child: Glass(
          radius: size / 2,
          tint: on ? p.accentSoft : null,
          child: Center(
            child: Turned(
              quarters: quarters,
              child: Icon(
                icon,
                size: size * 0.46,
                color: onTap == null
                    ? p.inkFaint
                    : on
                    ? p.accentText
                    : p.ink,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Turns its child in place, the short way round.
class Turned extends StatefulWidget {
  const Turned({super.key, required this.quarters, required this.child});
  final int quarters;
  final Widget child;

  @override
  State<Turned> createState() => _TurnedState();
}

class _TurnedState extends State<Turned> {
  late double _at = widget.quarters / 4;

  @override
  void didUpdateWidget(Turned old) {
    super.didUpdateWidget(old);
    var by = (widget.quarters - old.quarters) % 4;
    if (by == 3) by = -1;
    _at += by / 4;
  }

  @override
  Widget build(BuildContext context) =>
      AnimatedRotation(turns: _at, duration: pace(context), curve: YfMotion.curve, child: widget.child);
}
