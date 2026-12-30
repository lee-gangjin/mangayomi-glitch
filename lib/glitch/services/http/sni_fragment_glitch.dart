import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:mangayomi/glitch/services/atomic_json_glitch.dart';

import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/repositories/db_write_queue.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/glitch/services/http/sni_webview_proxy_glitch.dart';
import 'package:mangayomi/glitch/services/http/certificate_policy_glitch.dart';
import 'package:mangayomi/glitch/services/wireguard/exit_route_glitch.dart';
import 'package:mangayomi/services/http/doh/doh_custom_store.dart';
import 'package:mangayomi/services/http/doh/doh_providers.dart';
import 'package:mangayomi/services/http/doh/doh_resolver.dart';
import 'package:mangayomi/services/http/rhttp/src/model/settings.dart';
import 'package:path_provider/path_provider.dart';
import 'package:mangayomi/glitch/services/engine_workers_glitch.dart';

const int glitchSniProxyPort = 48798;
const _tunnelResponse = 'HTTP/1.1 200 Connection Established\r\n\r\n';

Future<void> openSniTunnelGlitch(
  Socket socket,
  Uri uri, {
  InternetAddress? pin,
}) async {
  final target = Uri(host: uri.host, port: uri.port).authority;
  final header = pin == null ? '' : 'X-Glitch-Pin: ${pin.address}\r\n';
  socket.write('CONNECT $target HTTP/1.1\r\n$header\r\n');
  final reply = StreamIterator(socket);
  var head = '';
  while (head != _tunnelResponse) {
    if (!await reply.moveNext()) throw const SocketException.closed();
    head += String.fromCharCodes(reply.current);
    if (!_tunnelResponse.startsWith(head)) {
      throw const SocketException('SNI proxy rejected tunnel');
    }
  }
}

class SniFragmentConfig {
  const SniFragmentConfig({
    this.enabled = true,
    this.fragments = 3,
    this.delayMs = 2,
    this.ignoreCertificateErrors = true,
  });

  static const defaults = SniFragmentConfig();

  final bool enabled;

  final int fragments;

  final int delayMs;

  final bool ignoreCertificateErrors;

  SniFragmentConfig copyWith({
    bool? enabled,
    int? fragments,
    int? delayMs,
    bool? ignoreCertificateErrors,
  }) => SniFragmentConfig(
    enabled: enabled ?? this.enabled,
    fragments: (fragments ?? this.fragments).clamp(2, 8),
    delayMs: (delayMs ?? this.delayMs).clamp(0, 50),
    ignoreCertificateErrors:
        ignoreCertificateErrors ?? this.ignoreCertificateErrors,
  );

  Map<String, dynamic> toJson() => {
    'enabled': enabled,
    'fragments': fragments,
    'delayMs': delayMs,
    'ignoreCertificateErrors': ignoreCertificateErrors,
  };

  factory SniFragmentConfig.fromJson(Map<String, dynamic> json) =>
      const SniFragmentConfig().copyWith(
        enabled: json['enabled'] as bool?,
        fragments: json['fragments'] as int?,
        delayMs: json['delayMs'] as int?,
        ignoreCertificateErrors: json['ignoreCertificateErrors'] as bool?,
      );

  @override
  bool operator ==(Object other) =>
      other is SniFragmentConfig &&
      other.enabled == enabled &&
      other.fragments == fragments &&
      other.delayMs == delayMs &&
      other.ignoreCertificateErrors == ignoreCertificateErrors;

  @override
  int get hashCode =>
      Object.hash(enabled, fragments, delayMs, ignoreCertificateErrors);
}

class SniFragmentConfigStore {
  SniFragmentConfigStore(this.directory);

  final Future<Directory> Function() directory;
  static const fileName = 'glitch_network.json';

  Future<File> _file() async =>
      File('${(await directory()).path}${Platform.pathSeparator}$fileName');

  Future<bool> saved() async => (await _file()).exists();

  Future<SniFragmentConfig> load() async {
    try {
      final file = await _file();
      if (!await file.exists()) return SniFragmentConfig.defaults;
      final json = jsonDecode(await file.readAsString());
      if (json is Map<String, dynamic>) return SniFragmentConfig.fromJson(json);
    } catch (_) {}
    return SniFragmentConfig.defaults;
  }

  Future<void> save(SniFragmentConfig config, {bool strict = false}) async {
    try {
      final file = await _file();
      await writeJsonFileGlitch(file, config.toJson());
    } catch (_) {
      if (strict) rethrow;
    }
  }
}

class SniFragmentConfigNotifier extends Notifier<SniFragmentConfig> {
  SniFragmentConfigNotifier({SniFragmentConfigStore? store})
    : _store = store ?? SniFragmentConfigStore(getApplicationSupportDirectory);

  final SniFragmentConfigStore _store;
  Future<void>? _loaded;
  final _writes = DbWriteQueue();
  Future<void> get ready => _loaded ?? Future.value();

  @override
  SniFragmentConfig build() {
    _loaded ??= _store.load().then((loaded) {
      if (ref.mounted && loaded != state) state = loaded;
    });
    return GlitchSniProxy.lastConfig ?? SniFragmentConfig.defaults;
  }

  Future<void> update(SniFragmentConfig config, {bool strict = false}) async {
    final result = _writes.run(() async {
      await ready;
      await _store.save(config, strict: true);
      await GlitchSniProxy.apply(config, GlitchSniProxy.dnsFromSettings());
      final applied = config.enabled && GlitchSniProxy.port == null
          ? config.copyWith(enabled: false)
          : config;
      if (applied != config) await _store.save(applied, strict: true);
      if (ref.mounted) state = applied;
    });
    try {
      await result;
    } catch (_) {
      if (strict) rethrow;
    }
  }
}

final sniFragmentConfigProvider =
    NotifierProvider<SniFragmentConfigNotifier, SniFragmentConfig>(
      SniFragmentConfigNotifier.new,
    );

class SniProxyDns {
  const SniProxyDns({this.dohProviderId, this.customDohUrl});

  final int? dohProviderId;
  final String? customDohUrl;

  Map<String, dynamic> toMap() => {
    'dohProviderId': dohProviderId,
    'customDohUrl': customDohUrl,
  };

  factory SniProxyDns.fromMap(Map<String, dynamic> map) => SniProxyDns(
    dohProviderId: map['dohProviderId'] as int?,
    customDohUrl: map['customDohUrl'] as String?,
  );

  DoHProvider? get provider {
    final id = dohProviderId;
    if (id == null) return null;
    if (id == DoHProviders.customId) {
      final url = customDohUrl?.trim() ?? '';
      return url.isEmpty ? null : DoHProviders.custom(url);
    }
    return DoHProviders.byId[id];
  }

  @override
  bool operator ==(Object other) =>
      other is SniProxyDns &&
      other.dohProviderId == dohProviderId &&
      other.customDohUrl == customDohUrl;

  @override
  int get hashCode => Object.hash(dohProviderId, customDohUrl);
}

class GlitchSniProxy {
  GlitchSniProxy._();

  static Isolate? _isolate;
  static SendPort? _control;
  static int? _port;
  static SniProxyDns? _dns;
  static SniFragmentConfig? lastConfig;

  static bool _managedHere = false;
  static bool _wasBackgrounded = false;
  static Future<void> _changes = Future.value();

  static Future<void> onLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      _wasBackgrounded = true;
    } else if (state == AppLifecycleState.resumed && _wasBackgrounded) {
      _wasBackgrounded = false;
      return _changes = _changes.then((_) async {
        final config = lastConfig;
        if (_managedHere && config != null && config.enabled) {
          await _apply(config, dnsFromSettings(), forceRestart: true);
        }
      });
    }
    return Future.value();
  }

  static DateTime? _probedAt;
  static bool _probeResult = false;
  static const _probeTtl = Duration(seconds: 15);

  static int? get port {
    if (_managedHere) {
      final p = _port;
      if (p != null && !_healthCheck()) return null;
      return p;
    }
    final now = DateTime.now();
    if (_probedAt == null || now.difference(_probedAt!) > _probeTtl) {
      _probedAt = now;
      _probeResult = _probe();
    }
    return _probeResult ? glitchSniProxyPort : null;
  }

  static bool get active => port != null;

  static int? get managedPort => _isolate == null ? null : _port;

  static const _requestSni = #glitchManagedSni;
  static bool get managedForRequest =>
      Zone.current[_requestSni] as bool? ?? managedPort == glitchSniProxyPort;

  static T withManagedSni<T>(bool enabled, T Function() request) =>
      runZoned(request, zoneValues: {_requestSni: enabled});

  static Future<String> route(String host) async {
    final control = _control;
    if (control == null) return '00';
    final reply = ReceivePort();
    control.send(['route', host, reply.sendPort]);
    try {
      return await reply.first.timeout(const Duration(seconds: 1)) as String;
    } catch (_) {
      return '00';
    } finally {
      reply.close();
    }
  }

  static DateTime? _checkedAt;
  static bool _restarting = false;

  static bool _healthCheck() {
    if (_restarting) return false;
    final now = DateTime.now();
    if (_checkedAt != null && now.difference(_checkedAt!) < _probeTtl) {
      return true;
    }
    if (_probe()) {
      _checkedAt = now;
      return true;
    }
    final config = lastConfig;
    final dns = _dns;
    if (config == null || dns == null) return false;
    _checkedAt = now;
    _restarting = true;
    if (kDebugMode) debugPrint('GlitchSniProxy: not answering, restarting');
    apply(config, dns, forceRestart: true).whenComplete(() {
      _restarting = false;
    });
    return false;
  }

  static bool _probe() {
    try {
      RawSynchronousSocket.connectSync(
        InternetAddress.loopbackIPv4.address,
        glitchSniProxyPort,
      ).closeSync();
      return true;
    } catch (_) {
      return false;
    }
  }

  static SniProxyDns dnsFromSettings() {
    try {
      final s = settingsRepository.currentOrNull;
      if (s == null || !(s.doHEnabled ?? false)) return const SniProxyDns();
      final id = s.doHProviderId;
      if (id == null) return const SniProxyDns();
      return SniProxyDns(
        dohProviderId: id,
        customDohUrl: id == DoHProviders.customId ? DohCustomStore.url : null,
      );
    } catch (_) {
      return const SniProxyDns();
    }
  }

  static Future<Directory> Function() supportDirectory =
      getApplicationSupportDirectory;

  static Future<void> initFromStore({bool fresh = false}) async {
    _managedHere = true;
    final store = SniFragmentConfigStore(supportDirectory);
    var config = await store.load();
    if (fresh && !await store.saved()) {
      config = config.copyWith(enabled: true);
      await store.save(config);
    }
    await apply(config, dnsFromSettings());
  }

  static Future<void> apply(
    SniFragmentConfig config,
    SniProxyDns dns, {
    bool forceRestart = false,
  }) {
    _managedHere = true;
    lastConfig = config;
    return _changes = _changes.then(
      (_) => _apply(config, dns, forceRestart: forceRestart),
    );
  }

  static Future<void> _apply(
    SniFragmentConfig config,
    SniProxyDns dns, {
    bool forceRestart = false,
  }) async {
    GlitchCertificatePolicy.configure(config.ignoreCertificateErrors);
    if (!config.enabled) {
      await stop();
      return;
    }
    if (!forceRestart &&
        _port != null &&
        _dns == dns &&
        _runningConfig?.copyWith(ignoreCertificateErrors: false) ==
            config.copyWith(ignoreCertificateErrors: false)) {
      _runningConfig = config;
      return;
    }
    await stop();
    try {
      await start(config, dns);
      lastError = null;
    } catch (e) {
      lastError = e.toString();
      if (kDebugMode) debugPrint('GlitchSniProxy: $e');
    }
  }

  static String? lastError;

  static SniFragmentConfig? _runningConfig;
  static Timer? _dnsCheck;

  static void ensureDnsCurrent() {
    if (!_managedHere || _port == null || _dnsCheck != null) return;
    _dnsCheck = Timer(const Duration(seconds: 1), () {
      _dnsCheck = null;
      final dns = dnsFromSettings();
      final config = lastConfig;
      if (config != null && config.enabled && dns != _dns) {
        apply(config, dns);
      }
    });
  }

  static Future<int> start(SniFragmentConfig config, SniProxyDns dns) async {
    final ready = ReceivePort();
    final errors = ReceivePort();
    final exits = ReceivePort();
    final isolate = await Isolate.spawn<List<Object?>>(
      glitchSniProxyMain,
      [ready.sendPort, config.toJson(), dns.toMap(), glitchSniProxyPort],
      onError: errors.sendPort,
      onExit: exits.sendPort,
      debugName: 'glitch-sni-proxy',
    );
    try {
      final first = await ready.first.timeout(const Duration(seconds: 5));
      if (first is List && first.length == 2 && first[0] is int) {
        _isolate = engineWorkerGlitch(isolate);
        _port = first[0] as int;
        _control = first[1] as SendPort;
        _dns = dns;
        _runningConfig = config;
        errors.listen((_) {}, onDone: () {});
        exits.listen((_) {
          exits.close();
          errors.close();
          if (_isolate == isolate) {
            _isolate = null;
            _control = null;
            _port = null;
            _checkedAt = null;
            final config = lastConfig;
            final dns = _dns;
            if (config != null && dns != null && config.enabled) {
              _runningConfig = null;
              _dns = null;
              apply(config, dns);
            }
          }
        });
        if (kDebugMode) {
          debugPrint('GlitchSniProxy: listening on 127.0.0.1:$_port');
        }
        await applyWebviewProxyGlitch(_port);
        return _port!;
      }
      throw StateError('SNI proxy failed to start: $first');
    } catch (e) {
      isolate.kill(priority: Isolate.immediate);
      errors.close();
      exits.close();
      rethrow;
    } finally {
      ready.close();
    }
  }

  static Future<void> stop() async {
    _checkedAt = null;
    _dnsCheck?.cancel();
    _dnsCheck = null;
    final control = _control;
    final isolate = _isolate;
    _isolate = null;
    _control = null;
    _port = null;
    await applyWebviewProxyGlitch(null);
    _dns = null;
    _runningConfig = null;
    if (control != null) {
      final ack = ReceivePort();
      control.send(['stop', ack.sendPort]);
      try {
        await ack.first.timeout(const Duration(seconds: 2));
      } catch (_) {}
      ack.close();
    }
    isolate?.kill(priority: Isolate.immediate);
  }
}

String Function(Uri) exitFindProxyGlitch(int? exitPort) => exitPort == null
    ? glitchFindProxy
    : (uri) => ExitRouteGlitch.loopback(uri.host)
          ? 'DIRECT'
          : 'PROXY 127.0.0.1:$exitPort';

String glitchFindProxy(Uri uri) {
  if (uri.scheme != 'https') return 'DIRECT';
  if (uri.host == '127.0.0.1' || uri.host == 'localhost') return 'DIRECT';
  final port = GlitchSniProxy.port;
  return port == null ? 'DIRECT' : 'PROXY 127.0.0.1:$port';
}

ClientSettings glitchApplySniProxy(ClientSettings settings) {
  final exitPort = Zone.current[exitPortZoneGlitch];
  if (exitPort is int) {
    return settings.copyWith(
      proxySettings: CustomProxyList([
        StaticProxy.all('http://127.0.0.1:$exitPort'),
      ]),
      dnsSettings: null,
    );
  }
  final port = GlitchSniProxy.port;
  if (port == null) return settings;
  GlitchSniProxy.ensureDnsCurrent();
  if (settings.proxySettings is NoProxy) return settings;
  return settings.copyWith(
    proxySettings: CustomProxyList([
      StaticProxy.https('http://127.0.0.1:$port'),
    ]),
  );
}

Future<void> glitchSniProxyMain(List<Object?> args) async {
  final ready = args[0] as SendPort;
  final config = SniFragmentConfig.fromJson(
    (args[1] as Map).cast<String, dynamic>(),
  );
  final dns = SniProxyDns.fromMap((args[2] as Map).cast<String, dynamic>());
  final port = args[3] as int;
  ServerSocket? server;
  Object? bindError;
  for (var attempt = 0; attempt < 10 && server == null; attempt++) {
    try {
      server = await ServerSocket.bind(
        InternetAddress.loopbackIPv4,
        port,
        shared: true,
      );
    } catch (e) {
      bindError = e;
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
  }
  if (server == null) {
    ready.send('bind failed: $bindError');
    return;
  }
  final control = ReceivePort();
  final connections = <Socket>{};
  void track(Socket socket) {
    connections.add(socket);
    socket.done.then(
      (_) => connections.remove(socket),
      onError: (Object _) => connections.remove(socket),
    );
  }

  ready.send([server.port, control.sendPort]);
  final resolver = _Resolver(dns);
  control.listen((message) async {
    if (message is List && message.first == 'route') {
      final (own, pinned) = resolver.routes[message[1]] ?? (0, 0);
      (message[2] as SendPort).send('$own$pinned');
      return;
    }
    final isStop =
        message == 'stop' || (message is List && message.first == 'stop');
    if (isStop) {
      for (final socket in connections.toList()) {
        socket.destroy();
      }
      connections.clear();
      await server!.close();
      control.close();
      if (message is List && message.length > 1) {
        (message[1] as SendPort).send('stopped');
      }
    }
  });
  server.listen((client) {
    track(client);
    _serve(client, config, resolver, track).catchError((_) {
      client.destroy();
    });
  });
}

class _Resolver {
  _Resolver(this.dns);
  final SniProxyDns dns;
  final _pending = <String, Future<InternetAddress?>>{};
  final routes = <String, (int own, int pinned)>{};

  void note(String host, InternetAddress address, {required bool pinned}) {
    final family = address.type == InternetAddressType.IPv6 ? 6 : 4;
    final last = routes.remove(host) ?? (0, 0);
    routes[host] = pinned ? (last.$1, family) : (family, last.$2);
    if (routes.length > 256) routes.remove(routes.keys.first);
  }

  Future<InternetAddress?> resolve(String host) {
    final literal = InternetAddress.tryParse(host);
    if (literal != null) return Future.value(literal);
    return _pending.putIfAbsent(
      host,
      () => _resolve(host).whenComplete(() {
        _pending.remove(host);
      }),
    );
  }

  Future<InternetAddress?> _resolve(String host) async {
    final provider = dns.provider;
    if (provider != null) {
      try {
        final ips = await DoHResolver.resolve(host, provider: provider);
        for (final ip in ips) {
          final parsed = InternetAddress.tryParse(ip);
          if (parsed != null) return parsed;
        }
      } catch (_) {}
    }
    try {
      final list = await InternetAddress.lookup(host);
      if (list.isNotEmpty) return list.first;
    } catch (_) {}
    return null;
  }
}

(String, int)? glitchParseConnect(String requestLine) {
  final parts = requestLine.trim().split(RegExp(r'\s+'));
  if (parts.length < 2 || parts[0].toUpperCase() != 'CONNECT') return null;
  var target = parts[1];
  String host;
  String portText;
  if (target.startsWith('[')) {
    final end = target.indexOf(']');
    if (end < 0) return null;
    host = target.substring(1, end);
    portText = target.substring(end + 1).replaceFirst(':', '');
  } else {
    final colon = target.lastIndexOf(':');
    if (colon < 0) return null;
    host = target.substring(0, colon);
    portText = target.substring(colon + 1);
  }
  final port = int.tryParse(portText);
  if (host.isEmpty || port == null || port <= 0 || port > 65535) return null;
  return (host, port);
}

(String, int, String)? glitchParsePlain(String head) {
  final lines = head.split('\r\n');
  final parts = lines.first.split(' ');
  if (parts.length != 3 || !parts[1].toLowerCase().startsWith('http://')) {
    return null;
  }
  final uri = Uri.tryParse(parts[1]);
  if (uri == null || uri.host.isEmpty || uri.userInfo.isNotEmpty) return null;
  final path = parts[1].indexOf('/', 7);
  final query = parts[1].indexOf('?', 7);
  final target = path >= 0 && (query < 0 || path < query)
      ? parts[1].substring(path)
      : '/${query < 0 ? '' : parts[1].substring(query)}';
  final kept = lines.skip(1).where((line) {
    final name = line.split(':').first.trim().toLowerCase();
    return name != 'connection' &&
        name != 'x-glitch-pin' &&
        !name.startsWith('proxy-');
  });
  return (
    uri.host,
    uri.port,
    [
      '${parts[0]} $target ${parts[2]}',
      ...kept,
      'Connection: close',
      '',
      '',
    ].join('\r\n'),
  );
}

Future<void> _serve(
  Socket client,
  SniFragmentConfig config,
  _Resolver resolver,
  void Function(Socket) track,
) async {
  client.setOption(SocketOption.tcpNoDelay, true);
  final headerBuf = BytesBuilder(copy: false);
  final tlsBuf = BytesBuilder(copy: false);
  Socket? upstream;
  var phase = 0;
  // ignore: cancel_subscriptions
  late StreamSubscription<Uint8List> sub;

  Future<void> fail(String status) async {
    try {
      client.write('HTTP/1.1 $status\r\nConnection: close\r\n\r\n');
      await client.flush();
    } catch (_) {}
    client.destroy();
  }

  Future<void> relayUp(Uint8List data) async {
    upstream!.add(data);
    await upstream!.flush();
  }

  Future<void> onTls(Uint8List data) async {
    tlsBuf.add(data);
    final bytes = tlsBuf.takeBytes();
    if (bytes.isEmpty) return;
    final isHandshake = bytes[0] == 0x16;
    if (!isHandshake || bytes.length > 64 * 1024) {
      phase = 2;
      await relayUp(bytes);
      return;
    }
    if (bytes.length < 5) {
      tlsBuf.add(bytes);
      return;
    }
    final recordLen = (bytes[3] << 8) | bytes[4];
    if (bytes.length < 5 + recordLen) {
      tlsBuf.add(bytes);
      return;
    }
    final record = bytes.sublist(0, 5 + recordLen);
    final tail = bytes.sublist(5 + recordLen);
    phase = 2;
    final pieces = glitchSplitClientHello(record, parts: config.fragments);
    for (var i = 0; i < pieces.length; i++) {
      upstream!.add(pieces[i]);
      await upstream!.flush();
      if (i < pieces.length - 1 && config.delayMs > 0) {
        await Future<void>.delayed(Duration(milliseconds: config.delayMs));
      }
    }
    if (tail.isNotEmpty) await relayUp(tail);
  }

  Future<void> onHeaders(Uint8List data) async {
    headerBuf.add(data);
    if (headerBuf.length > 16 * 1024) {
      await fail('431 Request Header Fields Too Large');
      return;
    }
    final bytes = headerBuf.takeBytes();
    final end = _indexOfHeaderEnd(bytes);
    if (end < 0) {
      headerBuf.add(bytes);
      return;
    }
    final head = latin1.decode(bytes.sublist(0, end));
    final rest = bytes.sublist(end + 4);
    final plain = glitchParsePlain(head);
    final target = plain == null
        ? glitchParseConnect(head.split('\n').first)
        : (plain.$1, plain.$2);
    if (target == null) {
      await fail('405 Method Not Allowed');
      return;
    }
    final pins = const LineSplitter()
        .convert(head)
        .skip(1)
        .where(
          (line) =>
              line.split(':').first.trim().toLowerCase() == 'x-glitch-pin',
        );
    final address = pins.isEmpty
        ? await resolver.resolve(target.$1)
        : await _pinned(
            pins.single.substring(pins.single.indexOf(':') + 1).split(','),
            () => resolver.resolve(target.$1),
          );
    if (address == null) {
      await fail('502 DNS Failed');
      return;
    }
    try {
      upstream = await Socket.connect(
        address,
        target.$2,
        timeout: const Duration(seconds: 15),
      );
    } catch (_) {
      await fail('502 Connect Failed');
      return;
    }
    resolver.note(target.$1, address, pinned: pins.isNotEmpty);
    track(upstream!);
    upstream!.setOption(SocketOption.tcpNoDelay, true);
    if (plain == null) {
      client.write(_tunnelResponse);
      await client.flush();
    }
    phase = plain == null ? 1 : 2;
    unawaited(
      client.addStream(upstream!).then((_) => client.close()).catchError((_) {
        client.destroy();
      }),
    );
    if (plain != null) {
      await relayUp(Uint8List.fromList([...latin1.encode(plain.$3), ...rest]));
    } else if (rest.isNotEmpty) {
      await onTls(Uint8List.fromList(rest));
    }
  }

  sub = client.listen(
    (data) {
      sub.pause();
      final handled = switch (phase) {
        0 => onHeaders(data),
        1 => onTls(data),
        _ => relayUp(data),
      };
      handled
          .catchError((_) {
            upstream?.destroy();
            client.destroy();
          })
          .whenComplete(sub.resume);
    },
    onDone: () {
      upstream?.close();
      if (upstream == null) client.destroy();
    },
    onError: (_) {
      upstream?.destroy();
      client.destroy();
    },
    cancelOnError: true,
  );
}

Future<InternetAddress?> _pinned(
  List<String> pins,
  Future<InternetAddress?> Function() own,
) async {
  final allowed = [
    for (final pin in pins) InternetAddress.tryParse(pin.trim()),
  ];
  if (allowed.contains(null)) return null;
  if (allowed.every((ip) => ip!.type == allowed.first!.type)) {
    return allowed.first;
  }
  final family = (await own())?.type;
  return allowed.firstWhere(
    (ip) => ip!.type == family,
    orElse: () => allowed.first,
  );
}

int _indexOfHeaderEnd(Uint8List bytes) {
  for (var i = 0; i + 3 < bytes.length; i++) {
    if (bytes[i] == 13 &&
        bytes[i + 1] == 10 &&
        bytes[i + 2] == 13 &&
        bytes[i + 3] == 10) {
      return i;
    }
  }
  return -1;
}

List<Uint8List> glitchSplitClientHello(Uint8List record, {int parts = 3}) {
  if (record.length < 6 || record[0] != 0x16) return [record];
  final len = (record[3] << 8) | record[4];
  if (record.length != 5 + len) return [record];
  final payload = record.sublist(5);
  parts = parts.clamp(2, 8);
  if (payload.length < parts) return [record];

  final sni = glitchFindSniRange(payload);
  final cuts = <int>{};
  if (sni != null && sni.$2 >= 2) {
    for (var k = 1; k < parts; k++) {
      cuts.add(sni.$1 + (sni.$2 * k ~/ parts));
    }
    if (parts == 2) cuts.add(sni.$1);
  } else {
    for (var k = 1; k < parts; k++) {
      cuts.add(payload.length * k ~/ parts);
    }
  }
  final points = cuts.where((c) => c > 0 && c < payload.length).toList()
    ..sort();
  if (points.isEmpty) return [record];

  final out = <Uint8List>[];
  var start = 0;
  for (final p in [...points, payload.length]) {
    if (p <= start) continue;
    final piece = payload.sublist(start, p);
    final header = Uint8List(5)
      ..[0] = 0x16
      ..[1] = record[1]
      ..[2] = record[2]
      ..[3] = piece.length >> 8
      ..[4] = piece.length & 0xff;
    out.add(Uint8List.fromList([...header, ...piece]));
    start = p;
  }
  return out;
}

(int, int)? glitchFindSniRange(Uint8List hs) {
  try {
    if (hs.length < 4 || hs[0] != 0x01) return null;
    var i = 4;
    i += 2 + 32;
    final sidLen = hs[i];
    i += 1 + sidLen;
    final csLen = (hs[i] << 8) | hs[i + 1];
    i += 2 + csLen;
    final compLen = hs[i];
    i += 1 + compLen;
    if (i + 2 > hs.length) return null;
    final extLen = (hs[i] << 8) | hs[i + 1];
    i += 2;
    final extEnd = i + extLen;
    while (i + 4 <= extEnd && i + 4 <= hs.length) {
      final type = (hs[i] << 8) | hs[i + 1];
      final len = (hs[i + 2] << 8) | hs[i + 3];
      i += 4;
      if (type == 0) {
        var j = i + 2;
        while (j + 3 <= i + len) {
          final nameType = hs[j];
          final nameLen = (hs[j + 1] << 8) | hs[j + 2];
          j += 3;
          if (nameType == 0) return (j, nameLen);
          j += nameLen;
        }
        return null;
      }
      i += len;
    }
  } catch (_) {}
  return null;
}

Map<String, Object?>? assistantNetworkGlitch() {
  final config = GlitchSniProxy.lastConfig;
  final sni = GlitchSniProxy.active ? config : null;
  final doh = GlitchSniProxy.dnsFromSettings().provider;
  final insecure = config?.ignoreCertificateErrors ?? false;
  if (sni == null && doh == null && !insecure) return null;
  return {
    if (sni != null) ...{
      'sni_fragments': sni.fragments,
      'sni_delay_ms': sni.delayMs,
    },
    if (doh != null) 'doh': doh.url,
    if (insecure) 'insecure': true,
  };
}
