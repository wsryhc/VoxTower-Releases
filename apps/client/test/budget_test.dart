import 'package:flutter_test/flutter_test.dart';
import 'package:voxtower/link_quality.dart';

void main() {
  test('Congestion acts quickly but recovers gradually on real feedback', () {
    final b = VoiceBudget();
    expect(b.observe(rtt: .15), false);
    expect(b.observe(loss: .06), true);
    expect(b.cap, 24000);
    expect(b.observe(jitter: .11), true);
    expect(b.cap, 16000);
    for (int i = 0; i < 10; i++) {
      b.observe();
    }
    expect(b.cap, 16000);
    b.observe(loss: 0);
    b.observe(rtt: .24);
    b.observe(rtt: .04);
    b.observe(rtt: .05);
    expect(b.cap, 16000);
    b.observe(rtt: .10);
    expect(b.cap, 24000);
    for (int i = 0; i < 3; i++) {
      b.observe(loss: .01);
    }
    expect(b.level, 0);
    expect(b.observe(rtt: .65), true);
    expect(b.cap, 16000);
  });
}
