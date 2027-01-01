import 'dart:ffi';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/services/wireguard/wireguard_tunnel_glitch.dart';

void main() {
  group('service with fake native functions', () {
    late List<int> stopped;
    late WireguardTunnelsGlitch tunnels;

    setUp(() {
      var next = 0;
      stopped = [];
      tunnels = WireguardTunnelsGlitch(
        startNative: (config) async {
          if (config.isEmpty) {
            throw const WireguardExceptionGlitch(
              'missing PrivateKey in [Interface]',
            );
          }
          next++;
          return (handle: next, port: 40000 + next);
        },
        stopNative: (handle) {
          stopped.add(handle);
          return true;
        },
        statusNative: (handle) => WireguardStatusGlitch(
          handshakeAge: const Duration(seconds: 3),
          rxBytes: handle,
        ),
      );
    });

    test('start returns the handle and the proxy port', () async {
      final first = await tunnels.start('config');
      final second = await tunnels.start('config');
      expect(first, (handle: 1, port: 40001));
      expect(second, (handle: 2, port: 40002));
      final status = tunnels.status(2)!;
      expect(status.handshake, isTrue);
      expect(status.rxBytes, 2);
      expect(const WireguardStatusGlitch().handshake, isFalse);
    });

    test('a native error string reaches the caller', () async {
      await expectLater(
        tunnels.start(''),
        throwsA(
          isA<WireguardExceptionGlitch>().having(
            (e) => '$e',
            'message',
            'missing PrivateKey in [Interface]',
          ),
        ),
      );
      expect(tunnels.status(1), isNull);
    });

    test('stop is idempotent', () async {
      final tunnel = await tunnels.start('config');
      expect(tunnels.stop(tunnel.handle), isTrue);
      expect(tunnels.stop(tunnel.handle), isFalse);
      expect(tunnels.stop(99), isFalse);
      expect(stopped, [tunnel.handle]);
      expect(tunnels.status(tunnel.handle), isNull);
    });
  });

  group('native library', () {
    final library = File(switch (Platform.operatingSystem) {
      'macos' => 'rust/target/debug/librust_lib_mangayomi.dylib',
      'linux' => 'rust/target/debug/librust_lib_mangayomi.so',
      _ => 'rust/target/debug/rust_lib_mangayomi.dll',
    });
    final skip = library.existsSync()
        ? null
        : 'Build the Rust crate first: cargo build --lib in rust/';
    final key = '${'A' * 43}=';
    final config =
        '[Interface]\nPrivateKey = $key\nAddress = 10.2.0.2/32\n'
        '[Peer]\nPublicKey = $key\nEndpoint = 127.0.0.1:9\n';

    test('the WebView switch keeps one port for the process', () async {
      final native = WireguardNativeGlitch(
        DynamicLibrary.open(library.absolute.path),
      );
      final port = native.startSwitch();
      expect(port, isNotNull);
      expect(native.startSwitch(), port);
      native.setSwitch(port! == 1 ? 2 : 1);
      native.setSwitch(null);
      final socket = await Socket.connect(InternetAddress.loopbackIPv4, port);
      socket.destroy();
    }, skip: skip);

    test('an unreachable endpoint has no handshake', () async {
      final native = WireguardNativeGlitch(
        DynamicLibrary.open(library.absolute.path),
      );
      final tunnel = native.start(config);
      expect(tunnel.handle, isNot(0));
      expect(tunnel.port, greaterThan(0));
      final socket = await Socket.connect('127.0.0.1', tunnel.port);
      socket.destroy();
      await Future<void>.delayed(const Duration(milliseconds: 600));
      final status = native.status(tunnel.handle)!;
      expect(status.handshake, isFalse);
      expect(status.rxBytes, 0);
      expect(native.stop(tunnel.handle), isTrue);
      expect(native.stop(tunnel.handle), isFalse);
      expect(native.status(tunnel.handle), isNull);
    }, skip: skip);

    test('an invalid configuration is explained', () {
      final native = WireguardNativeGlitch(
        DynamicLibrary.open(library.absolute.path),
      );
      expect(
        () => native.start(config.replaceFirst('Endpoint', 'Endpoin')),
        throwsA(
          isA<WireguardExceptionGlitch>().having(
            (e) => e.message,
            'message',
            'missing Endpoint in [Peer]',
          ),
        ),
      );
    }, skip: skip);
  });
}
