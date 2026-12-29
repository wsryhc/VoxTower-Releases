import 'package:flutter_test/flutter_test.dart';
import 'package:voxtower/media.dart';
import 'package:voxtower/session.dart';

void main() {
  MemberMix station(String address, [String listener = '本机']) =>
      MemberMix(Uri.parse(address), listener, station: true);
  const home = 'https://example.test';
  test(
    'personal mute keeps previous gain across relogin and reset clears it',
    () {
      final a = station(home);
      final gain = a.get('成员甲').withVolume(35).withVolume(0);
      a.remember('成员甲', gain);
      expect(a.encode(), isNot(contains('成员甲')));
      final b = station('$home:443/')..restore(a.encode());
      final saved = b.get('成员甲');
      expect(saved.effective, 0);
      expect(saved.level, 35);
      expect(saved.withVolume(saved.level).effective, 35);
      expect(b.get('成员乙').effective, 100);
      b.remember('成员甲', const PeerGain());
      expect(b.empty, isTrue);
    },
  );
  test('partition by origin, port, local nick and temporary invitation', () {
    final a = station(home)..remember('B', const PeerGain(level: 40));
    expect(a.get('b').effective, 40);
    for (final b in [
      station('https://other.test'),
      station('$home:4433'),
      station(home, '小满'),
      MemberMix(Uri.parse(home), '本机', station: false, invite: 'temp'),
    ]) {
      expect(b.key, isNot(a.key));
      b.restore(a.encode());
      expect(b.get('B').effective, 100);
    }
    final tmp = MemberMix(
      Uri.parse(home),
      '本机',
      station: false,
      invite: 'temp',
    );
    expect(tmp.key, isNot(contains('temp')));
    expect(
      tmp.key,
      isNot(
        MemberMix(Uri.parse(home), '本机', station: false, invite: 'other').key,
      ),
    );
    expect(
      MemberMix(Uri.parse(home), '房主', station: false).persistent,
      isFalse,
    );
  });
  test('malformed levels ignored and preferences bounded', () {
    final a = station(home)..remember('user', const PeerGain(level: 50));
    final b = station(home)..restore(a.encode().replaceFirst('[50,', '[200,'));
    expect(b.empty, isTrue);
    for (int i = 0; i < 300; i++) {
      b.remember('p$i', const PeerGain(level: 50));
    }
    expect(b.get('p0').effective, 100);
    expect(b.get('p299').effective, 50);
  });
  test('old core hides channel layout and stale links are ignored', () {
    final station = Station('', '')
      ..texts = ['综合']
      ..voices = ['大厅'];
    final state = {
      'topics': {'综合': '说明'},
      'linkedText': {'大厅': '综合', '旧频道': '综合'},
    };
    station.readLayout(state);
    expect(station.topics, isEmpty);
    station.layoutTools = true;
    station.readLayout(state);
    expect(station.topics['综合'], '说明');
    expect(station.linkedText, {'大厅': '综合'});
    station.readLayout({
      'linkedText': {'大厅': '已删除'},
    });
    expect(station.linkedText, isEmpty);
  });
}
