import 'package:dimipay_kiosk/app/services/idle/service.dart';
import 'package:dimipay_kiosk/app/widgets/idle_warning_overlay.dart';
import 'package:flutter/widgets.dart';
import 'package:get/get.dart';

/// 앱 전체의 활동 캡처 + 경고 오버레이 호스트.
/// GetMaterialApp.builder 안에서 Navigator 를 감싼다.
class IdleScope extends StatelessWidget {
  const IdleScope({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final IdleService idle = Get.find<IdleService>();

    return Listener(
      // translucent 라 제스처 아레나에 참여하지 않으므로, 버튼/스크롤과
      // 경쟁하지 않으면서도 모든 터치를 관측한다.
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => idle.poke(),
      onPointerMove: (_) => idle.poke(),
      child: Stack(
        textDirection: TextDirection.ltr,
        children: <Widget>[
          child,
          Positioned.fill(
            child: Obx(
              () => idle.warning.value
                  ? IdleWarningOverlay(
                      remainingSeconds: idle.remainingSeconds,
                      onContinue: idle.poke,
                    )
                  : const SizedBox.shrink(),
            ),
          ),
        ],
      ),
    );
  }
}
