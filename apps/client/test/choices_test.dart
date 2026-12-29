import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:voxtower/choices.dart';

void main() {
  for (final width in [320.0, 1120.0]) {
    testWidgets('Device list and disabled controls at $width', (tester) async {
      tester.view.physicalSize = Size(width, 620);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var value = 1;
      const usb = '外接耳机 USB Audio Device (High Definition Audio Controller)';
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, update) => Column(
                children: [
                  VoxPicker<int>(
                    initialValue: value,
                    decoration: const InputDecoration(labelText: '播放设备'),
                    items: const [
                      DropdownMenuItem(value: 1, child: Text('默认')),
                      DropdownMenuItem(value: 2, child: Text(usb)),
                    ],
                    onChanged: (next) => update(() => value = next!),
                  ),
                  const ChoiceStrip<int>(
                    title: '声音模式',
                    items: [(0, Icons.mic, '原声'), (1, Icons.speaker, '增强')],
                    value: 0,
                    onChanged: null,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('默认'));
      await tester.pumpAndSettle();
      expect(
        find.byType(BottomSheet),
        width < 620 ? findsOneWidget : findsNothing,
      );
      await tester.tap(find.text(usb));
      await tester.pumpAndSettle();
      expect(value, 2);
      expect(find.text(usb), findsOneWidget);
      await tester.tap(find.text(usb));
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(value, 2);
      expect(find.text('默认'), findsNothing);
      final button = find.ancestor(
        of: find.text('增强'),
        matching: find.byType(InkWell),
      );
      expect(tester.widget<InkWell>(button.first).onTap, isNull);
    });
  }
}
