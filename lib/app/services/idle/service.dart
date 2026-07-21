import 'dart:async';

import 'package:dimipay_kiosk/app/routes/routes.dart';
import 'package:dimipay_kiosk/app/services/face_sign/service.dart';
import 'package:dimipay_kiosk/app/services/fingerprint/service.dart';
import 'package:dimipay_kiosk/app/services/idle/policy.dart';
import 'package:dimipay_kiosk/app/widgets/snackbar.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:get/get.dart';

/// 키오스크의 유일한 카운트다운. 벽시계 데드라인 기반이므로 isolate 정체나
/// 앱 백그라운드 전환이 창을 늘리지 못한다.
///
/// 변경 가능한 표면은 세 개뿐이다: applyPolicy()(IdleRouteObserver 전용),
/// poke()(IdleScope 전용), hold()/release()(임계 구간 전용).
class IdleService extends GetxService with WidgetsBindingObserver {
  static const Duration _tickInterval = Duration(milliseconds: 250);

  final RxInt _remainingSeconds = 0.obs;
  final RxDouble _progress = 1.0.obs;
  final RxBool _warning = false.obs;

  IdlePolicy _policy = const IdlePolicy.off();
  String? _route;
  DateTime? _deadline;
  DateTime? _holdStartedAt;
  Timer? _ticker;

  RxInt get remainingSeconds => _remainingSeconds;
  RxDouble get progress => _progress;
  RxBool get warning => _warning;
  String? get policyRoute => _route;
  bool get isArmed => _deadline != null;
  bool get isHeld => _holdStartedAt != null;

  Future<IdleService> init() async {
    WidgetsBinding.instance.addObserver(this);
    // false 를 반환해 이벤트가 BarcodeScanner 의 KeyboardListener 로 계속
    // 전달되게 하면서, 모든 키스트로크를 활동으로도 인정한다.
    HardwareKeyboard.instance.addHandler(_onKeyEvent);
    return this;
  }

  @override
  void onClose() {
    HardwareKeyboard.instance.removeHandler(_onKeyEvent);
    WidgetsBinding.instance.removeObserver(this);
    _ticker?.cancel();
    _ticker = null;
    super.onClose();
  }

  bool _onKeyEvent(KeyEvent event) {
    if (event is KeyDownEvent) poke();
    return false;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // 서스펜드 중에도 데드라인은 흐르므로, 복귀 즉시 재평가해 이미 지났으면
    // 그 자리에서 만료시킨다.
    if (state == AppLifecycleState.resumed) _onTick();
  }

  /// 조기 리턴 없이 **항상** 재무장한다. 같은 라우트 재진입에서 이전 방문의
  /// 데드라인이 이어지는 것을 막기 위함이다.
  void applyPolicy(String? routeName) {
    _route = routeName;
    _policy = IdlePolicies.of(routeName);
    _holdStartedAt = null;

    if (!_policy.isArmed) {
      _disarm();
      return;
    }
    _arm();
  }

  void poke() {
    if (_deadline == null || !_policy.extendsOnActivity) return;
    if (_holdStartedAt != null) return; // 임계 구간 동안은 동결 유지
    _arm();
  }

  /// 사용자가 개입할 수 없는 구간(지문 캡처/서버 매칭) 동안 카운트다운을
  /// 얼린다. 멱등이며 policy.maxHold 로 상한이 걸린다.
  void hold() {
    if (_deadline == null || !_policy.allowsHold) return;
    _holdStartedAt ??= DateTime.now();
  }

  /// 동결 시점의 잔여 시간이 보존되도록 데드라인을 경과 시간만큼 민다. 멱등.
  void release() {
    final DateTime? startedAt = _holdStartedAt;
    if (startedAt == null) return;
    _holdStartedAt = null;

    final DateTime? deadline = _deadline;
    if (deadline != null) {
      _deadline = deadline.add(DateTime.now().difference(startedAt));
    }
  }

  void _arm() {
    _deadline = DateTime.now().add(_policy.timeout);
    if (_warning.value) _warning.value = false;
    _remainingSeconds.value = _policy.timeout.inSeconds;
    _progress.value = 1.0;
    _ticker ??= Timer.periodic(_tickInterval, (_) => _onTick());
  }

  void _disarm() {
    _ticker?.cancel();
    _ticker = null;
    _deadline = null;
    _holdStartedAt = null;
    if (_warning.value) _warning.value = false;
    _progress.value = 1.0;
    _remainingSeconds.value = 0;
  }

  void _onTick() {
    final DateTime? deadline = _deadline;
    if (deadline == null) return;

    final DateTime now = DateTime.now();

    final DateTime? heldSince = _holdStartedAt;
    if (heldSince != null) {
      if (now.difference(heldSince) < _policy.maxHold) {
        return; // 동결 중: 데드라인도 표시값도 움직이지 않는다.
      }
      release(); // 상한 초과 -> 강제 해제. 다음 틱부터 정상 평가.
      return;
    }

    final int msLeft = deadline.difference(now).inMilliseconds;

    final int secLeft = msLeft <= 0 ? 0 : (msLeft / 1000).ceil();
    if (_remainingSeconds.value != secLeft) _remainingSeconds.value = secLeft;

    final double p =
        (msLeft / _policy.timeout.inMilliseconds).clamp(0.0, 1.0).toDouble();
    if ((_progress.value - p).abs() > 0.002) _progress.value = p;

    final bool shouldWarn = _policy.warnBefore > Duration.zero &&
        msLeft <= _policy.warnBefore.inMilliseconds;
    if (_warning.value != shouldWarn) _warning.value = shouldWarn;

    if (msLeft <= 0) _expire();
  }

  void _expire() {
    final IdlePolicy policy = _policy;
    _disarm();

    final String? message = policy.expireMessage;
    if (message != null) DPAlertModal.open(message);

    if (policy.action == IdleAction.back &&
        (Get.key.currentState?.canPop() ?? false)) {
      Get.back();
      return;
    }

    // IdleAction.toOnboarding, 그리고 pop 할 것이 없는 IdleAction.back.
    // 후자에서 조용히 아무것도 하지 않으면 키오스크가 그 화면에 갇힌다.
    _clearVolatileCredentials();
    Get.offAllNamed(Routes.ONBOARDING);
  }

  /// FingerprintService 는 permanent: true 라서, 지우지 않으면 결제 OTP 가
  /// 다음 고객 세션까지 살아남는다.
  void _clearVolatileCredentials() {
    if (Get.isRegistered<FingerprintService>()) {
      Get.find<FingerprintService>().resetPaymentOtp();
    }
    if (Get.isRegistered<FaceSignService>()) {
      Get.find<FaceSignService>().resetOTP();
    }
  }
}
