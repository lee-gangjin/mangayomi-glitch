import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/services/fetch_gate.dart';

void main() {
  test('a newcomer cannot take a slot handed to an earlier waiter', () async {
    final gate = FetchGate(1);
    await gate.acquire();
    final first = gate.acquire();
    gate.release();
    var entered = false;
    final last = gate.acquire().then((_) => entered = true);
    await first;
    await pumpEventQueue();
    expect(entered, isFalse);
    gate.release();
    await last;
    expect(entered, isTrue);
    gate.release();
  });
}
