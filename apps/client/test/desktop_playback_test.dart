import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:voxtower/desktop_playback.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('voxtower/audio');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test(
    'mute covers existing and new receivers, restore preserves member gain',
    () async {
      final gains = <String, double>{};
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'receiverGain');
        final args = call.arguments as List;
        gains[args.first as String] = args.last as double;
        return null;
      });
      final mix = DesktopPlayback();
      await mix.bind('a', 1);
      await mix.bind('b', 0.4);
      await mix.master(150);
      expect(gains, {'a': 1.5, 'b': 0.6});
      await mix.master(0);
      expect(gains, {'a': 0, 'b': 0});
      await mix.bind('b', 0.25);
      await mix.bind('c', 1);
      await mix.bind('d', 0);
      expect(gains, {'a': 0, 'b': 0, 'c': 0, 'd': 0});
      mix.remove('a');
      gains.clear();
      await mix.master(300);
      expect(gains, {'b': 0.75, 'c': 3, 'd': 0});
    },
  );

  test(
    'failed mute can be retried without changing the requested volume',
    () async {
      var attempts = 0;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if ((call.arguments as List).last == 0 && ++attempts == 1) {
          throw PlatformException(code: 'receiver');
        }
        return null;
      });
      final mix = DesktopPlayback();
      await mix.bind('a', 1);
      await expectLater(mix.master(0), throwsA(isA<PlatformException>()));
      await mix.master(0);
      expect(attempts, 2);
    },
  );
}
