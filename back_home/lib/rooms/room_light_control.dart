import 'package:flutter/material.dart';

/// A compact action next to the light, with a full-size touch target.
class RoomLightControl extends StatelessWidget {
  const RoomLightControl({
    super.key,
    required this.isOn,
    required this.action,
    required this.semanticLabel,
    required this.onPressed,
    required this.onDismiss,
  });

  final bool isOn;
  final String action, semanticLabel;
  final VoidCallback onPressed, onDismiss;

  static const width = 100.0;
  static const height = 44.0;

  @override
  Widget build(BuildContext context) => TapRegion(
    onTapOutside: (_) => onDismiss(),
    child: Semantics(
      button: true,
      label: semanticLabel,
      excludeSemantics: true,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(22),
          child: SizedBox(
            width: width,
            height: height,
            child: Center(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8EFE4),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: const Color(0xFFE2CDBA)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      isOn
                          ? Icons.lightbulb_rounded
                          : Icons.lightbulb_outline_rounded,
                      size: 14,
                      color: const Color(0xFFAF6948),
                    ),
                    const SizedBox(width: 5),
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          action,
                          style: const TextStyle(
                            fontSize: 11,
                            height: 1,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF5B4034),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

Offset roomLightControlPosition(
  Rect light,
  Size viewport,
  EdgeInsets safeArea,
) {
  const width = RoomLightControl.width, height = RoomLightControl.height;
  final right = viewport.width - safeArea.right - 8 - width;
  final left = safeArea.left + 8;
  final x = light.right + 8 + width <= viewport.width - safeArea.right - 8
      ? light.right + 8
      : light.left - 8 - width;
  return Offset(
    x.clamp(left, right < left ? left : right).toDouble(),
    (light.center.dy - height / 2)
        .clamp(safeArea.top + 8, viewport.height - safeArea.bottom - height - 8)
        .toDouble(),
  );
}
