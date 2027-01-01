import 'dart:convert';
import 'audio_mix.dart';
import 'voice_profile.dart';

const bindingNames = [
  '按住说话',
  '麦克风静音切换',
  '扬声器静音切换',
  '音效 1',
  '音效 2',
  '音效 3',
  '音效 4',
];
const defaultBindings = [119, 120, 121, 0, 0, 0, 0]; // VK_F8, VK_F9, VK_F10
final bindings = <int, String>{
  0: '不绑定',
  for (int i = 1; i <= 11; i++) 111 + i: 'F$i',
  for (final mod in [2, 1, 6, 3, 5])
    for (final key in [
      for (int i = 65; i <= 90; i++) i,
      for (int i = 48; i <= 57; i++) i,
      for (int i = 112; i <= 122; i++) i,
    ])
      mod * 256 + key:
          '${mod & 2 != 0 ? "Ctrl + " : ""}${mod & 1 != 0 ? "Alt + " : ""}${mod & 4 != 0 ? "Shift + " : ""}${key >= 112 ? "F${key - 111}" : String.fromCharCode(key)}',
};

/// V1 extensions are data only. Never load scripts or remote assets.
class QuickPack {
  QuickPack._(this.name, this.replies);
  final String name;
  final List<String> replies;
  Map<String, dynamic> toJson() => {
    'api': 1,
    'kind': 'quick-replies',
    'name': name,
    'replies': replies,
  };
  static QuickPack parse(String input) {
    if (input.length > 8192) throw const FormatException('插件描述过长。');
    final data = jsonDecode(input);
    bool valid(dynamic s, int count) =>
        s is String &&
        s.trim().isNotEmpty &&
        s.runes.length <= count &&
        !RegExp(r'[\x00-\x1f\u202a-\u202e]').hasMatch(s);
    if (data is! Map ||
        data.length != 4 ||
        data['api'] != 1 ||
        data['kind'] != 'quick-replies' ||
        !valid(data['name'], 32)) {
      throw const FormatException('仅支持 v1 快捷回复包。');
    }
    final list = data['replies'];
    if (list is! List ||
        list.isEmpty ||
        list.length > 12 ||
        !list.every((s) => valid(s, 160))) {
      throw const FormatException('需要 1～12 条快捷回复，每条最多 160 字。');
    }
    return QuickPack._(data['name'], List<String>.from(list));
  }
}

class CallOptions {
  List<int> keys = [...defaultBindings];
  QuickPack? pack;
  bool adaptive = false;
  bool githubUpdates = false;
  bool updateMirror = false;
  bool autoFetch = false;
  bool autoConnect = false, tray = false;
  String androidRoute = 'auto';
  String lastStation = '';
  List<String> pads = List.filled(4, '');
  int threshold = -46;
  int noise = 0;
  int gain = 100, volume = 100, padVolume = 35;
  bool push = false, microphone = true;
  bool? _gateChoice;
  bool get gate => _gateChoice ?? !push;
  set gate(bool enabled) => _gateChoice = enabled;
  VoiceProfile? profile;
  String input = '', inputLabel = '', output = '', outputLabel = '';

  List<String> missingDevices(
    Iterable<String> inputs,
    Iterable<String> outputs, {
    bool checkInput = true,
  }) => [
    if (checkInput && input.isNotEmpty && !inputs.contains(input))
      '麦克风 · ${inputLabel.isEmpty ? "已保存的设备" : inputLabel}',
    if (output.isNotEmpty && !outputs.contains(output))
      '扬声器 · ${outputLabel.isEmpty ? "已保存的设备" : outputLabel}',
  ];
  void read(String data) {
    final m = jsonDecode(data);
    if (m is! Map) return;
    int bounded(String key, int fallback, int max) =>
        m[key] is int ? (m[key] as int).clamp(0, max) : fallback;
    String text(String key) =>
        m[key] is String && (m[key] as String).length <= 1024
        ? m[key] as String
        : '';
    gain = bounded('gain', 100, AudioMix.maxMic);
    volume = bounded('volume', 100, AudioMix.maxVolume);
    padVolume = bounded('padVolume', 35, 100);
    adaptive = m['adaptive'] == true;
    autoConnect = m['autoConnect'] == true;
    androidRoute = switch (m['androidRoute']) {
      'media' => 'media',
      'call' => 'call',
      _ => 'auto',
    };
    tray = m['tray'] == true;
    lastStation = text('lastStation');
    githubUpdates = m['githubUpdates'] == true;
    updateMirror = m['updateMirror'] == true;
    autoFetch = githubUpdates && m['autoFetch'] == true;
    pads = List.generate(4, (i) => text('pad$i'));
    // V38 wrote false even when the switch was never touched. Keep old
    // opt-ins and distinguish new manual choices from mode defaults.
    final manual = m['gateManual'] ?? (m['gate'] == true);
    _gateChoice = manual == true && m['gate'] is bool
        ? m['gate'] as bool
        : null;
    push = m['push'] == true;
    microphone = m['microphone'] != false;
    profile = VoiceProfile.values
        .where((p) => p.name == m['profile'])
        .firstOrNull;
    input = text('input');
    inputLabel = text('inputLabel');
    output = text('output');
    outputLabel = text('outputLabel');
    if (m['noise'] is int) noise = (m['noise'] as int).clamp(0, 2);
    final list = m['keys'];
    if (list is List &&
        (list.length == 3 || list.length == defaultBindings.length) &&
        list.every((k) => k is int && bindings.containsKey(k))) {
      final used = list.where((k) => k != 0);
      if (used.toSet().length == used.length) {
        keys = [...List<int>.from(list), ...defaultBindings.skip(list.length)];
      }
    }
    if (m['threshold'] is int) {
      threshold = (m['threshold'] as int).clamp(-60, -24);
    }
    if (m['pack'] != null) pack = QuickPack.parse(jsonEncode(m['pack']));
  }

  bool rebind(int index, int next) {
    if (!bindings.containsKey(next) ||
        next != 0 && keys[index] != next && keys.contains(next)) {
      return false;
    }
    keys[index] = next;
    return true;
  }

  String encode() => jsonEncode({
    'adaptive': adaptive,
    'githubUpdates': githubUpdates,
    'updateMirror': updateMirror,
    'autoConnect': autoConnect,
    'androidRoute': androidRoute,
    'lastStation': lastStation,
    'tray': tray,
    'autoFetch': autoFetch,
    for (int i = 0; i < 4; i++) 'pad$i': pads[i],
    'gain': gain,
    'volume': volume,
    'padVolume': padVolume,
    'gate': gate,
    'gateManual': _gateChoice != null,
    'push': push,
    'microphone': microphone,
    'profile': profile?.name,
    'input': input,
    'inputLabel': inputLabel,
    'output': output,
    'outputLabel': outputLabel,
    'noise': noise,
    'keys': keys,
    'threshold': threshold,
    'pack': pack,
  });
}
