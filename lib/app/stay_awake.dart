import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// `SendService.kt` listens here.
const sendChannel = MethodChannel('plainfix/send');

/// Keeps the app going behind other apps, and with the screen off, while [on].
/// Only Android stops an app there.
Future<void> stayAwake({required bool on}) async {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
  await sendChannel.invokeMethod<void>(on ? 'start' : 'stop');
}
