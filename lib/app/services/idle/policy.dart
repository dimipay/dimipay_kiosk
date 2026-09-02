import 'package:dimipay_kiosk/app/routes/routes.dart';

enum IdleMode {
  off,

  /// 포인터/키 입력이 창을 연장한다.
  idle,

  /// 라우트 진입 기준 고정 데드라인. poke()로 연장되지 않는다.
  hard,
}

enum IdleAction { toOnboarding, back }

class IdlePolicy {
  final IdleMode mode;
  final Duration timeout;

  /// Duration.zero == 경고 없음.
  final Duration warnBefore;

  final IdleAction action;

  /// null == 표시 안 함.
  final String? expireMessage;

  /// Duration.zero == hold 불허.
  final Duration maxHold;

  const IdlePolicy.off()
      : mode = IdleMode.off,
        timeout = Duration.zero,
        warnBefore = Duration.zero,
        action = IdleAction.toOnboarding,
        expireMessage = null,
        maxHold = Duration.zero;

  const IdlePolicy.idle({
    required this.timeout,
    this.warnBefore = const Duration(seconds: 10),
    this.action = IdleAction.toOnboarding,
    this.expireMessage,
    this.maxHold = Duration.zero,
  }) : mode = IdleMode.idle;

  const IdlePolicy.hard({
    required this.timeout,
    this.warnBefore = Duration.zero,
    this.action = IdleAction.toOnboarding,
    this.expireMessage,
    this.maxHold = Duration.zero,
  }) : mode = IdleMode.hard;

  bool get isArmed => mode != IdleMode.off;
  bool get extendsOnActivity => mode == IdleMode.idle;
  bool get allowsHold => maxHold > Duration.zero;
}

/// 키오스크의 모든 타임아웃이 선언되는 단 하나의 장소.
/// "타이머 없음"도 명시적으로 적어, 의도적인 것과 빠뜨린 것을 구별한다.
abstract class IdlePolicies {
  static const Map<String, IdlePolicy> byRoute = <String, IdlePolicy>{
    Routes.TEST: IdlePolicy.off(),

    // 타임아웃의 종착지. 타이머를 가지면 자기 자신으로 재내비게이션하는 루프가 된다.
    Routes.ONBOARDING: IdlePolicy.off(),

    // [의도적] 활성화 코드/결제 PIN 입력 중에는 절대 끊지 않는다.
    Routes.PIN: IdlePolicy.off(),

    Routes.PRODUCT: IdlePolicy.idle(
      timeout: Duration(seconds: 30),
      warnBefore: Duration(seconds: 10),
    ),

    // 만료 시 장바구니로 되돌아간다(back). 스캐너를 기다리는 화면이라 hard.
    // maxHold 는 지문 캡처/서버 매칭 구간의 상한.
    Routes.PAYMENT: IdlePolicy.hard(
      timeout: Duration(seconds: 30),
      action: IdleAction.back,
      maxHold: Duration(seconds: 20),
    ),

    // [의도적] 결제수단을 고를 때까지 기다린다.
    Routes.PAYMENT_SELECT: IdlePolicy.off(),

    // [의도적] 서버 승인을 기다리는 화면이라 hard.
    Routes.PAYMENT_PENDING: IdlePolicy.hard(
      timeout: Duration(seconds: 10),
      expireMessage: '결제 시간이 초과되었습니다.',
    ),

    Routes.PAYMENT_SUCCESS: IdlePolicy.hard(timeout: Duration(seconds: 2)),

    // [의도적] 직원이 실패 원인을 확인할 때까지 유지한다.
    // 탈출구는 payment_failed/page.dart 의 수동 탭뿐이다.
    Routes.PAYMENT_FAILED: IdlePolicy.off(),

    // [의도적] 펌웨어 전송/재부팅 대기는 분 단위가 될 수 있다. 끝나면
    // FingerprintFirmwareUpdateService 가 직접 온보딩으로 되돌린다.
    Routes.FIRMWARE_UPDATE: IdlePolicy.off(),
  };

  static const IdlePolicy _fallback = IdlePolicy.off();

  static IdlePolicy of(String? route) {
    if (route == null) return _fallback;
    final IdlePolicy? policy = byRoute[route];
    assert(
      policy != null,
      'Route "$route" 에 IdlePolicy 가 없습니다. IdlePolicies.byRoute 에 명시적으로 '
      '추가하세요 (의도적으로 타이머가 없다면 IdlePolicy.off()).',
    );
    return policy ?? _fallback;
  }
}
