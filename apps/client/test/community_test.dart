import 'dart:io';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:voxtower/community_pass.dart';
import 'package:voxtower/public_node.dart';
import 'package:voxtower/session.dart';
import 'package:voxtower/main.dart';
import 'package:voxtower/invitation.dart';

void main() {
  test('select public sponsor, bound invitations only', () {
    expect(
      Invitation.parse(communityInvite('z' * 32)).site.origin,
      communitySite,
    );
    expect(
      () => communityInvite('https://other.example/#invite=${'z' * 32}'),
      throwsFormatException,
    );
  });
  test('community pass purpose and issuer validation', () async {
    await expectLater(
      readCommunityPass(
        File('../../plugins/board-signed.voxpack').readAsBytesSync(),
      ),
      throwsFormatException,
    );
    final signed = Platform.environment['VT_TEST_VOUCHER'];
    if (signed != null) {
      final key = await readCommunityPass(utf8.encode(signed));
      expect(key.document, signed);
      expect(key.expired, isFalse);
      await expectLater(
        readCommunityPass(utf8.encode(signed), now: key.expires),
        throwsFormatException,
      );
      expect(signed.contains('"key"'), isFalse);
      final doc = jsonDecode(signed);
      doc['payload'] = base64Encode(
        utf8.encode('{"origin":"https://other.example"}'),
      );
      await expectLater(
        readCommunityPass(utf8.encode(jsonEncode(doc))),
        throwsFormatException,
      );
    }
  });
  test('new admin actions require confirmation and server support', () {
    final node = Station('', '')
      ..admin = true
      ..accountTools = true
      ..managementTools = true;
    final a = AccessEditor(node, {
      'overview': {
        'coordination': {
          'available': true,
          'enabled': true,
          'public': true,
          'total': {},
        },
      },
    });
    expect(
      a.options.keys,
      containsAll(['nodeTraffic', 'serverPassword', 'hostSecret', 'community']),
    );
    expect(
      AccessEditor(node, {}).options.keys,
      isNot(contains('serverPassword')),
    );
    expect(
      a.sections.values.expand((group) => group.keys),
      unorderedEquals(a.options.keys),
    );
    a.select('communityLimits');
    expect(a.editable, isFalse);
    expect(a.section, '临时协调服务');
    expect(a.visibleOptions, contains('community'));
    expect(a.visibleOptions, isNot(contains('serverPassword')));
    expect(a.hint, contains('公网 IP'));
    final privateStation = AccessEditor(node, {
      'overview': {
        'coordination': {'public': true, 'available': false, 'total': {}},
      },
    })..select('nodeTraffic');
    expect(privateStation.visibleOptions.keys, ['nodeTraffic', 'hostSecret']);
    expect(privateStation.sectionNote, isNot(contains('公益')));
    a.select('nodeTraffic');
    expect(a.hint, contains('STUN'));
    expect(a.editable, isFalse);
    a.select('community');
    expect(a.submit, throwsFormatException);
    for (final f in a.fields) {
      if (f.id == 'adminKey') {
        f.value = 'test-admin';
      }
      if (f.id == 'confirm') {
        f.checked = true;
      }
      if (f.id == 'enabled') {
        f.checked = false;
      }
    }
    expect(a.submit(), {
      'type': 'account',
      'mode': 'community',
      'closed': true,
      'adminKey': 'test-admin',
    });
    a.select('serverPassword');
    for (final f in a.fields) {
      if (f.id == 'confirm') {
        f.checked = true;
      } else {
        f.value = 'new-demo-entry';
      }
    }
    expect(a.submit()['secret'], 'new-demo-entry');
  });
  testWidgets(
    'Windows host can choose sponsor without exposing a private key field',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      try {
        tester.view.physicalSize = const Size(1180, 850);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.pumpWidget(const VoxTower());
        await tester.tap(find.text('临时开房'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('公网开房'));
        await tester.pumpAndSettle();
        expect(find.text('私人开房密钥'), findsOneWidget);
        await tester.tap(find.text('自建协调站').last);
        await tester.pumpAndSettle();
        await tester.tap(find.text(communityName).last);
        await tester.pumpAndSettle();
        expect(find.text(communitySite), findsOneWidget);
        expect(find.text('导入凭据'), findsOneWidget);
        expect(find.textContaining('下载凭据'), findsNothing);
        expect(find.textContaining('GitHub'), findsNothing);
        expect(find.text('私人开房密钥'), findsNothing);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    },
  );
}
