import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/services/live_sync/e2ee_hpke_glitch.dart';

void main() {
  test('RFC 9180 Appendix A.1.2, first message', () async {
    List<int> hex(String text) => [
      for (var i = 0; i < text.length; i += 2)
        int.parse(text.substring(i, i + 2), radix: 16),
    ];
    final sender = await X25519().newKeyPairFromSeed(
      hex('463426a9ffb42bb17dbe6044b9abd1d4e4d95f9041cef0e99d7824eef2b6f588'),
    );
    final receiver = await X25519().newKeyPairFromSeed(
      hex('c5eb01eb457fe6c6f57577c5413b931550a162c71a03ac8d196babbd4e5ce0fd'),
    );
    final pt = hex(
      '4265617574792069732074727574682c20747275746820626561757479',
    );
    final ct = hex(
      'e52c6fed7f758d0cf7145689f21bc1be6ec9ea097fef4e959440012f4feb73fb611b946199e681f4cfc34db8ea',
    );
    for (final seal in [true, false]) {
      expect(
        await hpkePskGlitch(
          local: seal ? sender : receiver,
          remote: (await (seal ? receiver : sender).extractPublicKey()).bytes,
          psk: hex(
            '0247fd33b913760fa1fa51e1892d9f307fbe65eb171e8132c2af18555a738b82',
          ),
          id: hex('456e6e796e20447572696e206172616e204d6f726961'),
          info: hex('4f6465206f6e2061204772656369616e2055726e'),
          aad: hex('436f756e742d30'),
          input: seal ? pt : ct,
          seal: seal,
        ),
        seal ? ct : pt,
      );
    }
  });
}
