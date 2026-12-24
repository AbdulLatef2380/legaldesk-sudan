import 'dart:async';
import 'package:flutter/gestures.dart';
import '../platform/device_service.dart';
import 'reauth_gate.dart';

/// القيم المطبقة من إعدادات الأمان.
typedef SecurityPolicy = ({int autoLockMinutes, bool screenshotProtection});

/// يطبق القفل التلقائي بعد الخمول ومنع لقطة الشاشة ما دامت الخزينة مفتوحة.
/// يُعاد قراءة الإعدادات دورياً فتسري التغييرات خلال 15 ثانية.
class SessionGuard {
  SessionGuard({
    required this.loadPolicy,
    required this.isBusy,
    required this.onLock,
    this.device = const DeviceService(),
  });

  final Future<SecurityPolicy> Function() loadPolicy;
  final bool Function() isBusy;
  final void Function() onLock;
  final DeviceService device;

  Timer? _timer;
  DateTime _lastActivity = DateTime.now();
  bool _disposed = false;

  void _onPointer(PointerEvent _) => _lastActivity = DateTime.now();

  void start() {
    GestureBinding.instance.pointerRouter.addGlobalRoute(_onPointer);
    _timer = Timer.periodic(const Duration(seconds: 15), (_) => _tick());
    _tick();
  }

  Future<void> _tick() async {
    try {
      final policy = await loadPolicy();
      if (_disposed) return;
      final idle = DateTime.now().difference(_lastActivity);
      if (isBusy()) {
        _lastActivity = DateTime.now();
      } else if (ReauthGate.lockEnabled &&
          idle.inMinutes >= policy.autoLockMinutes) {
        onLock();
        return;
      }
      await device.setSecure(policy.screenshotProtection);
    } catch (_) {
      // قناة غير متاحة (اختبارات) أو قاعدة أُغلقت أثناء القفل.
    }
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_onPointer);
    unawaited(device.setSecure(false).catchError((_) {}));
  }
}
