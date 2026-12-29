enum VoiceProfile {
  clear('清晰人声', '保留回声消除，关闭自动增益和降噪，适合安静房间。'),
  headset('耳机原声', '关闭回声消除、自动增益和降噪。请佩戴耳机，外放可能产生回声。'),
  noise('环境降噪', '开启回声消除、自动增益和降噪，适合风扇声或键盘声较大的环境。');

  const VoiceProfile(this.label, this.description);
  final String label;
  final String description;

  // flutter_webrtc on Windows reads recording devices from optional.sourceId.
  // Its top-level deviceId selects the playout device.
  Map<String, dynamic> windowsInput(String source) => {
    ...constraints(),
    if (source.isNotEmpty)
      'optional': [
        {'sourceId': source},
      ],
  };

  Map<String, dynamic> constraints([String? device]) => {
    'echoCancellation': this != headset,
    'autoGainControl': this == noise,
    'noiseSuppression': this == noise,
    if (device != null) 'sampleRate': {'ideal': 48000},
    if (device != null) 'channelCount': {'ideal': 1},
    if (device != null && device.isNotEmpty) 'deviceId': {'exact': device},
  };
}
