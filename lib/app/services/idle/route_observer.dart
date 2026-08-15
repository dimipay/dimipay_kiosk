import 'package:dimipay_kiosk/app/services/idle/service.dart';
import 'package:flutter/widgets.dart';
import 'package:get/get.dart';

/// IdleService 정책의 **유일한** writer.
///
/// 자체 라우트 스택을 유지하므로 GetX 내부(GetObserver 등록 순서,
/// Get.routing.current 갱신 시점)에 대한 가정이 없다. PageRoute 가 아닌 것
/// (다이얼로그, 팝오버, 스낵바)은 정책 해석에서 제외한다.
class IdleRouteObserver extends NavigatorObserver {
  final List<Route<dynamic>> _stack = <Route<dynamic>>[];
  bool _scheduled = false;

  /// 한 프레임 안의 여러 이벤트(offAllNamed = didPush + N x didRemove)를
  /// 한 번의 적용으로 합친다. post-frame 인 이유는 Navigator 가 build 중에도
  /// 통지할 수 있어(초기 라우트) 그 시점의 Rx 쓰기가 "setState during build"가
  /// 되기 때문.
  void _schedule() {
    if (_scheduled) return;
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      _apply();
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _apply() {
    if (!Get.isRegistered<IdleService>()) return;

    String? topPageRouteName;
    for (int i = _stack.length - 1; i >= 0; i--) {
      final Route<dynamic> route = _stack[i];
      if (route is PageRoute && route.settings.name != null) {
        topPageRouteName = route.settings.name;
        break;
      }
    }
    Get.find<IdleService>().applyPolicy(topPageRouteName);
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _stack.add(route);
    _schedule();
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _stack.remove(route);
    _schedule();
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _stack.remove(route);
    _schedule();
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    final int index = oldRoute == null ? -1 : _stack.indexOf(oldRoute);
    if (newRoute == null) {
      if (index >= 0) _stack.removeAt(index);
    } else if (index >= 0) {
      _stack[index] = newRoute;
    } else {
      _stack.add(newRoute);
    }
    _schedule();
  }
}
