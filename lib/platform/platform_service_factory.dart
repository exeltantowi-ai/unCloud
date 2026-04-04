import 'dart:io';
import 'package:uncloud_app/platform/i_platform_service.dart';
import 'package:uncloud_app/platform/android/android_platform_service.dart';
import 'package:uncloud_app/platform/ios/ios_platform_service.dart';
import 'package:uncloud_app/platform/windows/windows_platform_service.dart';
import 'package:uncloud_app/platform/linux/linux_platform_service.dart';

/// Lazy singleton factory that returns the correct [IPlatformService] for the
/// current runtime platform.
///
/// Usage: `PlatformServiceFactory.instance.getStorageBasePath()`
///
/// No explicit initialization needed in main.dart — the instance is created on
/// first access. The same instance is reused for the lifetime of the app.
class PlatformServiceFactory {
  static IPlatformService? _instance;

  /// Returns the platform-appropriate [IPlatformService] implementation.
  ///
  /// Created lazily on first access; the result is cached for all subsequent
  /// calls. This means platform detection runs at most once per app lifecycle.
  static IPlatformService get instance {
    _instance ??= _create();
    return _instance!;
  }

  /// Selects the correct implementation based on the current platform.
  ///
  /// Falls through to [LinuxPlatformService] for macOS and any other platform
  /// not explicitly handled — they share the same POSIX-style stub behaviour.
  static IPlatformService _create() {
    if (Platform.isAndroid) return AndroidPlatformService();
    if (Platform.isIOS) return IOSPlatformService();
    if (Platform.isWindows) return WindowsPlatformService();
    return LinuxPlatformService(); // covers Linux and macOS
  }
}
