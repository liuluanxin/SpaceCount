import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../utils/app_localizations_resolver.dart';
import '../automation/float_bill_capture_service.dart';

const _isGooglePlayBuild =
    bool.fromEnvironment('GOOGLE_PLAY', defaultValue: false);

/// Android 小悬浮：双击后截取当前屏幕并记账。
class FloatBillService {
  static const _channel = MethodChannel('com.tntlikely.beecount/float_bill');
  static const _enabledKey = 'float_bill_enabled';

  final ProviderContainer _container;
  late final FloatBillCaptureService _capture;
  bool _handling = false;

  static FloatBillService? _instance;

  factory FloatBillService(ProviderContainer container) {
    _instance ??= FloatBillService._(container);
    return _instance!;
  }

  FloatBillService._(this._container) {
    _capture = FloatBillCaptureService(_container);
    _channel.setMethodCallHandler(_onNativeCall);
  }

  bool get supported => Platform.isAndroid && !_isGooglePlayBuild;

  Future<bool> isEnabled() async {
    if (!supported) return false;
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_enabledKey) ?? false;
  }

  Future<bool> enable() async {
    if (!supported) return false;
    final overlay = await Permission.systemAlertWindow.request();
    if (!overlay.isGranted) return false;
    await Permission.notification.request();
    final l10n = resolveAppLocalizations(null);
    final started = await _channel.invokeMethod<bool>('enable', {
      'button': l10n.floatBillButton,
      'tapAgain': l10n.floatBillTapAgain,
      'recognizing': l10n.floatBillRecognizing,
      'permission': l10n.floatBillPermissionMissing,
      'notificationTitle': l10n.floatBillNotificationTitle,
      'notificationBody': l10n.floatBillNotificationBody,
    });
    if (started != true) return false;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_enabledKey, true);
    return true;
  }

  Future<void> disable() async {
    if (!Platform.isAndroid) return;
    await _channel.invokeMethod('disable');
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_enabledKey, false);
  }

  Future<void> restore() async {
    if (!await isEnabled()) return;
    final overlay = await Permission.systemAlertWindow.status;
    if (!overlay.isGranted) return;
    final l10n = resolveAppLocalizations(null);
    await _channel.invokeMethod('restore', {
      'button': l10n.floatBillButton,
      'tapAgain': l10n.floatBillTapAgain,
      'recognizing': l10n.floatBillRecognizing,
      'permission': l10n.floatBillPermissionMissing,
      'notificationTitle': l10n.floatBillNotificationTitle,
      'notificationBody': l10n.floatBillNotificationBody,
    });
  }

  Future<dynamic> _onNativeCall(MethodCall call) async {
    if (call.method == 'onPermissionMissing') {
      await _show(resolveAppLocalizations(null).floatBillPermissionMissing);
      return null;
    }
    if (call.method != 'onCaptured') return null;
    if (_handling) return null;
    _handling = true;
    final l10n = resolveAppLocalizations(null);
    try {
      final path = call.arguments as String;
      final outcome = await _capture.capture(path);
      await _show(_message(outcome, l10n));
    } finally {
      _handling = false;
    }
    return null;
  }

  String _message(FloatBillCaptureOutcome outcome, dynamic l10n) {
    switch (outcome.status) {
      case FloatBillCaptureStatus.saved:
        return l10n.floatBillSaved(outcome.savedCount);
      case FloatBillCaptureStatus.skipped:
        return l10n.floatBillAlreadySaved;
      case FloatBillCaptureStatus.empty:
        return l10n.floatBillNoBill;
      case FloatBillCaptureStatus.noLedger:
        return l10n.autoBillingNotifyNoLedgerBody;
      case FloatBillCaptureStatus.aiMissing:
        return l10n.aiNotConfiguredNotificationBody;
      case FloatBillCaptureStatus.failed:
        return l10n.floatBillFailed;
    }
  }

  Future<void> _show(String text) async {
    try {
      await _channel.invokeMethod('showResult', text);
    } catch (_) {}
  }
}
