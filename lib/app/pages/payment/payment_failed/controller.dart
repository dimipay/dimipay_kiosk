import 'package:get/get.dart';
import 'package:audioplayers/audioplayers.dart';

/// 이 화면에는 의도적으로 자동 복귀 타이머가 없다.
/// 직원이 실패 원인을 확인할 때까지 유지되며, 탈출구는 page.dart 의 수동 탭이다.
/// (IdlePolicies.byRoute 의 Routes.PAYMENT_FAILED 참고)
class PaymentFailedPageController extends GetxController {
  final AudioPlayer audioPlayer = AudioPlayer();

  @override
  void onInit() {
    super.onInit();
    _playErrorSound();
  }

  Future<void> _playErrorSound() async {
    await audioPlayer.play(AssetSource('/audio/bell.mp3'));
  }

  @override
  void onClose() {
    audioPlayer.dispose();
    super.onClose();
  }
}
