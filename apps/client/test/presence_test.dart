import 'package:flutter_test/flutter_test.dart';
import 'package:voxtower/session.dart';

void main() {
  test(
    'temporary room skips initial roster, pending requests and ICE retries',
    () {
      final log = PresenceLog();
      log.peer('host', '房主', incoming: false);
      log.left('pending');
      expect(log.recent, isEmpty);
      log.peer('a', '甲', incoming: true);
      log.peer('a', '甲', incoming: true);
      log.peer('a', '甲', incoming: false);
      expect(log.recent.single.message, '甲 加入了临时房');
      log.left('a');
      log.left('a');
      expect(log.recent.first.message, '甲 离开了临时房');
      expect(log.recent.length, 2);
      for (var i = 0; i < 110; i++) {
        log.peer('$i', '来客$i', incoming: true);
        log.left('$i');
      }
      expect(log.recent.length, 100);
      log.clear();
      expect(log.recent, isEmpty);
    },
  );

  test(
    'station compares member IDs, never seat or mic state, and drops private channels',
    () {
      final log = PresenceLog();
      final other = <String, dynamic>{
        'member': '123',
        'name': '乙',
        'voice': '',
      };
      void update({
        bool online = true,
        List<String> voices = const ['大厅', '游戏'],
      }) {
        log.station(
          [
            {'name': '我', 'voice': '游戏'},
            if (online) other,
          ],
          '我',
          voices,
        );
      }

      update();
      other['publish'] = true;
      other['seat'] = 'seat2';
      update();
      expect(log.recent, isEmpty);
      other['voice'] = '大厅';
      update();
      other['voice'] = '游戏';
      update();
      expect(log.recent.first.message, '乙 从「大厅」切换到「游戏」');
      update(voices: ['大厅']);
      expect(log.recent.single.message, '乙 进入了语音频道「大厅」');
      update(online: false);
      expect(log.recent.first.message, '乙 离开了服务器');
      update();
      expect(log.recent.first.message, '乙 加入了服务器');
      log.resetRoster();
      update(online: false);
      expect(log.recent.length, 3);
    },
  );
}
