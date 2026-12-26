import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// The Windows app window. Does nothing on other platforms.
class AppWindow {
  static const MethodChannel _channel = MethodChannel('streamkier/app');

  static bool get isSupported => !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;

  static final ValueNotifier<bool> _fullScreen = ValueNotifier(false);

  /// Whether the app covers the whole screen, however it got there.
  static ValueListenable<bool> get fullScreen => _fullScreen;

  static Future<void> setFullScreen(bool value) async {
    if (!isSupported || _fullScreen.value == value) return;
    _fullScreen.value = value;
    await _channel.invokeMethod('setFullScreen', value);
  }

  static Future<void> toggleFullScreen() => setFullScreen(!_fullScreen.value);
}
