import 'dart:async';

import 'package:dimipay_design_kit/dimipay_design_kit.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

class DPAlertModal {
  static OverlayEntry? _entry;
  static Timer? _dismissTimer;

  static void open(String message) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final OverlayState? overlay = Get.key.currentState?.overlay;
      if (overlay == null) {
        debugPrint('DPAlertModal skipped: root overlay is not ready.');
        return;
      }

      _show(overlay, message);
    });
  }

  static void close() {
    _dismissTimer?.cancel();
    _dismissTimer = null;

    final OverlayEntry? current = _entry;
    _entry = null;
    if (current?.mounted == true) {
      current!.remove();
    }
  }

  static void _show(OverlayState overlay, String message) {
    close();

    _entry = OverlayEntry(
      builder: (context) {
        final DPColors? colorTheme = Theme.of(context).extension<DPColors>();
        final DPTypography? textTheme =
            Theme.of(context).extension<DPTypography>();
        final Color foregroundColor =
            colorTheme?.grayscale100 ?? Colors.white;
        final Color backgroundColor =
            colorTheme?.primaryNegative ?? Colors.red.shade600;
        final TextStyle messageStyle =
            textTheme?.header1.copyWith(color: foregroundColor) ??
                TextStyle(
                  color: foregroundColor,
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                );

        return Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: IgnorePointer(
            child: SafeArea(
              bottom: false,
              minimum: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: TweenAnimationBuilder<double>(
                duration: const Duration(milliseconds: 200),
                curve: Curves.easeOut,
                tween: Tween<double>(begin: 0, end: 1),
                builder: (context, value, child) {
                  return Opacity(
                    opacity: value,
                    child: Transform.translate(
                      offset: Offset(0, -12 * (1 - value)),
                      child: child,
                    ),
                  );
                },
                child: Material(
                  color: Colors.transparent,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 16,
                    ),
                    decoration: BoxDecoration(
                      color: backgroundColor,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.info_rounded, color: foregroundColor),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(message, style: messageStyle),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
    overlay.insert(_entry!);
    _dismissTimer = Timer(const Duration(seconds: 3), close);
  }
}
