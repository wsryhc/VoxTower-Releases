import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:voxtower/call_options.dart';
import 'package:voxtower/updates.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('V33 preferences survive opting into startup features', () async {
    final options = CallOptions()
      ..read(
        jsonEncode({
          'input': 'usb-in',
          'output': 'usb-out',
          'gain': 186,
          'volume': 77,
          'adaptive': true,
          'githubUpdates': true,
        }),
      );
    expect(options.autoConnect, isFalse);
    expect(options.tray, isFalse);
    const channel = MethodChannel('voxtower/startup');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var launch = false;
    bool? tray;
    final writes = <bool>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'tray') {
        tray = call.arguments as bool;
        return true;
      }
      expect(call.method, 'launch');
      if (call.arguments != null) {
        launch = call.arguments as bool;
        writes.add(launch);
      }
      return launch;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    String snapshot = '';
    final settings = ReleaseManager(options, () async {
      snapshot = options.encode();
    });
    addTearDown(settings.dispose);
    await settings.initializeStartup();
    expect(writes, isEmpty);
    if (Platform.isWindows) {
      expect(tray, isFalse);
      expect(settings.launch, isFalse);
      await settings.changeStartup('tray', true);
      expect(tray, isTrue);
      await settings.changeStartup('launch', true);
      expect(settings.launch, isTrue);
      await settings.changeStartup('launch', false);
      expect(writes, [true, false]);
    }
    await settings.changeStartup('connect', true);
    final restored = CallOptions()..read(snapshot);
    expect(restored.autoConnect, isTrue);
    expect(restored.tray, Platform.isWindows);
    expect(restored.input, 'usb-in');
    expect(restored.output, 'usb-out');
    expect(restored.gain, 186);
    expect(restored.volume, 77);
    expect(restored.adaptive, isTrue);
    expect(restored.githubUpdates, isTrue);
  });
}
