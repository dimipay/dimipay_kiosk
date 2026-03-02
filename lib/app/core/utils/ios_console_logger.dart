import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class IosConsoleLogger {
  static const MethodChannel _channel =
      MethodChannel('dimipay_kiosk/ios_console');

  static void info(String tag, String message) {
    _log(tag: tag, level: 'INFO', message: message);
  }

  static void warn(String tag, String message) {
    _log(tag: tag, level: 'WARN', message: message);
  }

  static void error(
    String tag,
    Object error,
    StackTrace? stackTrace, {
    String? message,
  }) {
    final String body =
        message == null ? '$error' : '$message | error=$error';
    _log(tag: tag, level: 'ERROR', message: body);
    if (stackTrace != null) {
      _log(tag: tag, level: 'ERROR', message: 'stack=$stackTrace');
    }
  }

  static void _log({
    required String tag,
    required String level,
    required String message,
  }) {
    debugPrint('[$tag][$level] $message');
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.iOS) {
      return;
    }
    unawaited(
      _channel.invokeMethod<void>('log', <String, String>{
        'tag': tag,
        'level': level,
        'message': message,
      }).catchError((_) {
        return;
      }),
    );
  }
}
