import 'package:flutter_test/flutter_test.dart';
import 'package:voxtower/session.dart';

class _TestStation extends Station {
  _TestStation() : super('', '');
  @override
  final chat = Session(Uri.parse('https://fixture.example'), 'me').chat;
}

void main() {
  test('V37 server-only actions are capability gated and session specific', () {
    final node = _TestStation()
      ..admin = true
      ..managementTools = true;
    node.chat.self = 'this-id';
    expect(AccessEditor(node, {}).options.containsKey('maintenance'), isFalse);
    final m = AccessEditor(node, {
      'overview': {
        'system': {
          'version': 37,
          'platform': 'linux/amd64',
          'web': '37',
          'free': 500 << 20,
          'reserve': 256 << 20,
          'maintenance': '',
          'sessions': [
            {'name': 'me', 'id': 'this-id'},
            {
              'name': 'friend',
              'id': 'their-id',
              'since': 10,
              'rtt': 33,
              'device': 'Android',
            },
          ],
        },
      },
    });
    m.select('security');
    expect(m.hint, contains('核心 V37'));
    expect(m.compareVersion('{"tag_name":"v38"}'), contains('有更新'));
    m.select('signOut');
    expect(m.targets.keys, ['friend']);
    expect(m.submit, throwsFormatException);
    m.fields.last.checked = true;
    expect(m.submit(), {
      'type': 'account',
      'mode': 'signOut',
      'member': 'their-id',
      'to': 'friend',
    });
    m.select('rotateAdmin');
    expect(m.fields.where((f) => f.sensitive).length, 3);
    expect(m.submit, throwsFormatException);
    m.select('maintenance');
    expect(m.fields.any((f) => f.sensitive), isFalse);
    expect(m.submit, throwsFormatException);
    for (final f in m.fields) {
      if (f.checked != null) {
        f.checked = true;
      } else {
        f.value = '准备升级';
      }
    }
    expect(m.submit(), {
      'type': 'account',
      'mode': 'maintenance',
      'text': '准备升级',
      'closed': true,
    });
  });
}
