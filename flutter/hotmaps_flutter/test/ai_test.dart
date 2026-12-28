import 'package:flutter_test/flutter_test.dart';
import 'package:hotmaps_flutter/src/ai.dart';

void main() {
  test('ask/answer sends metadata only, with latency and turn numbers', () {
    final sent = <Map<String, Object?>>[];
    var now = 1000;
    final ai = HotMapsAi((name, p) { expect(name, '__hm_ai'); sent.add(p); }, clock: () => now);
    final t = ai.ask(conversationId: 'c1', length: 42, agent: 'bot');
    now = 1800;
    t.answer(length: 300);
    t.answer(length: 1); // ignored
    final t2 = ai.ask(conversationId: 'c1');
    t2.fail('HTTP 500!');
    ai.feedback(false, conversationId: 'c1');
    ai.handoff(conversationId: 'c1');
    expect(sent, [
      {'p': 'ask', 'c': 'c1', 'n': 1, 'a': 'bot', 'len': 42},
      {'p': 'answer', 'c': 'c1', 'n': 1, 'a': 'bot', 'ms': 800, 'ok': true, 'len': 300},
      {'p': 'ask', 'c': 'c1', 'n': 2},
      {'p': 'answer', 'c': 'c1', 'n': 2, 'ms': 0, 'ok': false, 'e': 'HTTP_500_'},
      {'p': 'feedback', 'c': 'c1', 'n': 2, 'r': -1},
      {'p': 'handoff', 'c': 'c1', 'n': 2},
    ]);
  });

  test('a throwing sink never reaches the host', () {
    final ai = HotMapsAi((_, __) => throw StateError('x'));
    expect(() => ai.ask().answer(), returnsNormally);
  });
}
