import 'dart:convert';
import 'dart:io';
import 'package:voxtower/voice_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:voxtower/call_options.dart';
import 'package:voxtower/voice_profile.dart';
import 'package:voxtower/audio_mix.dart';

void main() {
  test('voice preferences survive restart without restoring live mutes', () {
    final prefs = CallOptions()
      ..gain = 0
      ..volume = 215
      ..padVolume = 42
      ..push = true
      ..gate = true
      ..microphone = false
      ..profile = VoiceProfile.headset
      ..input = 'mic'
      ..inputLabel = 'USB A'
      ..output = 'phones'
      ..outputLabel = 'USB B';
    final restored = CallOptions()..read(prefs.encode());
    expect(restored.encode(), prefs.encode());
    expect(restored.missingDevices([], ['phones']), ['麦克风 · USB A']);
    expect(restored.missingDevices(['mic'], []), ['扬声器 · USB B']);
    expect(restored.missingDevices(['mic'], ['phones']), isEmpty);
    expect(restored.missingDevices([], [], checkInput: false), ['扬声器 · USB B']);
    expect(jsonDecode(restored.encode()).containsKey('muted'), false);
  });
  test('old options and corrupt audio values have safe defaults', () {
    final old = CallOptions()..read('{"threshold":-39,"noise":1}');
    expect(
      [old.volume, old.gain, old.gate, old.push, old.noise],
      [100, 100, false, false, 1],
    );
    old.read(
      '{"volume":999,"gain":-2,"padVolume":102,"profile":"unknown","input":42}',
    );
    expect(
      [old.volume, old.gain, old.padVolume, old.profile, old.input],
      [300, 0, 100, null, ''],
    );
  });
  test(
    'activity light holds briefly between words and clears instantly on mute',
    () {
      final light = SpeechLight();
      expect(light.sample(.001), isFalse);
      expect(light.sample(.04), isTrue);
      expect(light.sample(0), isTrue);
      expect(light.sample(0), isTrue);
      expect(light.sample(0), isFalse);
      light.sample(.2);
      light.clear();
      expect(light.active, isFalse);
    },
  );
  test(
    'native preferences survive a new store and rapid slider writes',
    () async {
      final dir = await Directory.systemTemp.createTemp('vox-settings-');
      final first = VoiceStore(directory: dir);
      first.options
        ..input = 'USB'
        ..gain = 250
        ..volume = 80;
      await first.save();
      await Future.wait([
        for (int i = 0; i <= 150; i++)
          (() {
            first.options.volume = i;
            return first.save();
          })(),
      ]);
      final second = VoiceStore(directory: dir);
      await second.load();
      expect(second.options.input, 'USB');
      expect(second.options.gain, 250);
      expect(second.options.volume, 150);
      expect(await dir.list().length, 2);
      second.options
        ..autoConnect = true
        ..lastStation = 'https://voice.invalid'
        ..tray = true;
      await second.save();
      final after = VoiceStore(directory: dir);
      await after.load();
      expect(after.options.autoConnect, isTrue);
      expect(after.options.tray, isTrue);
      expect(after.options.lastStation, 'https://voice.invalid');
      expect(after.options.input, 'USB');
      expect(after.options.volume, 150);
      await File('${dir.path}/voice-settings.json').writeAsString('{');
      final fallback = VoiceStore(directory: dir);
      await fallback.load();
      expect(fallback.recovered, isTrue);
      expect(fallback.options.input, 'USB');
      expect(fallback.options.gain, 250);
      expect(fallback.options.volume, 150);
      await File('${dir.path}/voice-settings.json.bak').delete();
      await File('${dir.path}/voice-settings.json').delete();
      await dir.delete();
    },
  );
  final sample = {
    'api': 1,
    'kind': 'quick-replies',
    'name': '示例',
    'replies': ['你好', '收到'],
  };
  test('shortcut conflicts, unbinding and local settings round trip', () {
    final initial = CallOptions();
    expect(initial.rebind(0, 120), isFalse);
    expect(initial.rebind(0, 6 * 256 + 65), isTrue);
    expect(initial.rebind(1, 0), isTrue);
    expect(initial.rebind(2, 0), isTrue);
    initial.threshold = -38;
    initial.pack = QuickPack.parse(jsonEncode(sample));
    final restored = CallOptions()..read(initial.encode());
    expect(restored.keys, initial.keys);
    expect(restored.threshold, -38);
    expect(restored.pack!.replies, ['你好', '收到']);
    restored.read('{"keys":[119,119,0],"threshold":25}');
    expect(restored.keys, initial.keys);
    expect(restored.threshold, -24);
  });
  test('v1 accepts only bounded data and rejects extra fields', () {
    for (final item in [
      {...sample, 'url': 'file:///example'},
      {...sample, 'api': 2},
      {...sample, 'kind': 'script'},
      {...sample, 'name': ' '},
      {
        ...sample,
        'replies': ['a\nb'],
      },
      {...sample, 'replies': List.filled(13, 'a')},
      {
        ...sample,
        'replies': ['x' * 161],
      },
      {...sample, 'replies': []},
    ]) {
      expect(() => QuickPack.parse(jsonEncode(item)), throwsFormatException);
    }
    expect(() => QuickPack.parse(' ' * 8193), throwsFormatException);
  });
}
