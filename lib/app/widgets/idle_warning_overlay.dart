import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

/// 비활성 경고. 라우트가 아니라 트리 내 오버레이라서 포커스 스코프를 뺏지
/// 않는다 — 하드웨어 바코드 스캐너가 경고 중에도 계속 동작한다.
class IdleWarningOverlay extends StatelessWidget {
  const IdleWarningOverlay({
    super.key,
    required this.remainingSeconds,
    required this.onContinue,
  });

  final RxInt remainingSeconds;
  final VoidCallback onContinue;

  @override
  Widget build(BuildContext context) {
    return Material(
      type: MaterialType.transparency,
      child: Stack(
        textDirection: TextDirection.ltr,
        children: <Widget>[
          // opaque 로 아래 페이지 탭을 흡수하지만, 조상 IdleScope 의 Listener 는
          // raw pointer 라 제스처 아레나 결과와 무관하게 여전히 poke() 를 받는다.
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onContinue,
              child: const ColoredBox(color: Color(0x59000000)),
            ),
          ),
          Center(
            child: CupertinoAlertDialog(
              title: const Text('아직 사용하고 계신가요?'),
              content: Obx(
                () => Text('${remainingSeconds.value}초 후에 초기 화면으로 돌아갑니다.'),
              ),
              actions: <Widget>[
                CupertinoDialogAction(
                  onPressed: onContinue,
                  child: const Text('계속하기'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
