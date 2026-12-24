import 'package:design_system/design_system.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';
import 'package:material_ui/material_ui.dart';
import 'package:plainfix/app/controller.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

/// Shows [screen] in an app of its own.
Future<void> show(WidgetTester tester, Widget screen) => tester.pumpWidget(
  MaterialApp(
    theme: buildLightTheme(),
    home: Scaffold(body: screen),
  ),
);

/// Taps [target] once it is in view, then lets all moves end.
Future<void> tap(WidgetTester tester, Object target) async {
  final finder = target is IconData
      ? find.byIcon(target)
      : target is Finder
      ? target
      : find.text(target as String);
  WidgetController.hitTestWarningShouldBeFatal = true;
  // In the middle, clear of a toast at the foot of the screen.
  await Scrollable.ensureVisible(tester.element(finder), alignment: 0.5);
  await tester.pump();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

/// Types into the box that shows [hint] as its hint or label.
Future<void> type(WidgetTester tester, String hint, String text) =>
    tester.enterText(
      find.byWidgetPredicate(
        (w) =>
            w is TextField &&
            [w.decoration?.hintText, w.decoration?.labelText].contains(hint),
      ),
      text,
    );

/// Unlinks the PC, so that no timer outlives the test.
Future<void> unlink(WidgetTester tester, AppController app) async {
  await app.disconnect();
  await tester.pumpAndSettle();
}

/// Hands out [next] for each pick; throws when [broken].
class FakePicker extends ImagePickerPlatform {
  FakePicker({this.camera = true}) {
    ImagePickerPlatform.instance = this;
  }

  final bool camera;
  List<XFile> next = [file('photo.jpg')];
  bool broken = false;

  static XFile file(String name) =>
      XFile.fromData(Uint8List.fromList([1, 2, 3]), name: name, path: name);

  List<XFile> _pick() =>
      broken ? throw PlatformException(code: 'no_access') : next;

  @override
  bool supportsImageSource(ImageSource source) => camera;

  @override
  Future<XFile?> getImageFromSource({
    required ImageSource source,
    ImagePickerOptions options = const ImagePickerOptions(),
  }) async => _pick().firstOrNull;

  @override
  Future<XFile?> getVideo({
    required ImageSource source,
    CameraDevice preferredCameraDevice = CameraDevice.rear,
    Duration? maxDuration,
  }) async => _pick().firstOrNull;

  @override
  Future<List<XFile>> getMedia({required MediaOptions options}) async =>
      _pick();
}

/// Notes each link the app opens.
class FakeLauncher extends UrlLauncherPlatform {
  FakeLauncher() {
    UrlLauncherPlatform.instance = this;
  }

  final opened = <String>[];

  @override
  Null get linkDelegate => null;

  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async {
    opened.add(url);
    return true;
  }
}

/// Catches what the app copies.
List<String> watchClipboard(WidgetTester tester) {
  final copied = <String>[];
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (call) async {
      if (call.method == 'Clipboard.setData') {
        copied.add((call.arguments as Map)['text'] as String);
      }
      return null;
    },
  );
  return copied;
}
