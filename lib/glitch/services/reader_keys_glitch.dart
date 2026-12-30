import 'package:shiori/shiori.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:mangayomi/glitch/services/atomic_json_glitch.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/repositories/db_write_queue.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/utils/log/logger.dart';
import 'package:path_provider/path_provider.dart';

const readerKeysScrollPixelsMinGlitch = 50;
const readerKeysScrollPixelsMaxGlitch = 4000;
const readerKeysScrollPixelsDefaultGlitch = 400;

class ReaderKeysConfigGlitch {
  const ReaderKeysConfigGlitch({
    this.volumeKeys = false,
    this.invertVolumeKeys = false,
    this.scrollPixels = readerKeysScrollPixelsDefaultGlitch,
  });

  final bool volumeKeys;

  final bool invertVolumeKeys;

  final int scrollPixels;

  static const defaults = ReaderKeysConfigGlitch();

  factory ReaderKeysConfigGlitch.fromJson(Map<String, dynamic> json) {
    final pixels = json['scroll_pixels'];
    final parsed = pixels is int ? pixels : int.tryParse('$pixels');
    return ReaderKeysConfigGlitch(
      volumeKeys: json['volume_keys'] == true,
      invertVolumeKeys: json['invert_volume_keys'] == true,
      scrollPixels: (parsed ?? readerKeysScrollPixelsDefaultGlitch).clamp(
        readerKeysScrollPixelsMinGlitch,
        readerKeysScrollPixelsMaxGlitch,
      ),
    );
  }

  Map<String, dynamic> toJson() => {
    'volume_keys': volumeKeys,
    'invert_volume_keys': invertVolumeKeys,
    'scroll_pixels': scrollPixels,
  };

  ReaderKeysConfigGlitch copyWith({
    bool? volumeKeys,
    bool? invertVolumeKeys,
    int? scrollPixels,
  }) => ReaderKeysConfigGlitch(
    volumeKeys: volumeKeys ?? this.volumeKeys,
    invertVolumeKeys: invertVolumeKeys ?? this.invertVolumeKeys,
    scrollPixels: scrollPixels ?? this.scrollPixels,
  );

  @override
  bool operator ==(Object other) =>
      other is ReaderKeysConfigGlitch &&
      other.volumeKeys == volumeKeys &&
      other.invertVolumeKeys == invertVolumeKeys &&
      other.scrollPixels == scrollPixels;

  @override
  int get hashCode => Object.hash(volumeKeys, invertVolumeKeys, scrollPixels);
}

bool validReaderKeysSettingGlitch(dynamic value) =>
    value is Map &&
    value.length == 3 &&
    value['volume_keys'] is bool &&
    value['invert_volume_keys'] is bool &&
    value['scroll_pixels'] is int &&
    value['scroll_pixels'] >= readerKeysScrollPixelsMinGlitch &&
    value['scroll_pixels'] <= readerKeysScrollPixelsMaxGlitch;

class ReaderKeysConfigStoreGlitch {
  ReaderKeysConfigStoreGlitch(this.directory);

  final Future<Directory> Function() directory;
  static const fileName = 'glitch_reader_keys.json';

  Future<File> _file() async =>
      File('${(await directory()).path}${Platform.pathSeparator}$fileName');

  Future<ReaderKeysConfigGlitch> load() async {
    try {
      final file = await _file();
      if (!await file.exists()) {
        if (!ReaderVolumeKeyChannelGlitch.supported) {
          return ReaderKeysConfigGlitch.defaults;
        }
        final legacy = settingsRepository.current;
        return ReaderKeysConfigGlitch(
          volumeKeys: legacy.volumeKeysPaging ?? false,
          invertVolumeKeys: legacy.volumeKeysInverted ?? false,
        );
      }
      final json = jsonDecode(await file.readAsString());
      return ReaderKeysConfigGlitch.fromJson(json as Map<String, dynamic>);
    } catch (e) {
      AppLogger.log(
        'Reader keys: could not read config, using defaults: $e',
        logLevel: LogLevel.warning,
      );
      return ReaderKeysConfigGlitch.defaults;
    }
  }

  Future<void> save(ReaderKeysConfigGlitch config) async {
    final file = await _file();
    await writeJsonFileGlitch(file, config.toJson());
  }
}

class ReaderKeysConfigNotifierGlitch extends Notifier<ReaderKeysConfigGlitch> {
  ReaderKeysConfigNotifierGlitch([ReaderKeysConfigStoreGlitch? store])
    : _store =
          store ?? ReaderKeysConfigStoreGlitch(getApplicationSupportDirectory);

  final ReaderKeysConfigStoreGlitch _store;
  Future<void>? _loaded;
  final _writes = DbWriteQueue();

  @override
  ReaderKeysConfigGlitch build() {
    _loaded = _store.load().then((c) {
      if (ref.mounted) state = c;
    });
    return ReaderKeysConfigGlitch.defaults;
  }

  Future<void> get ready => _loaded ?? Future.value();

  Future<void> update(ReaderKeysConfigGlitch config) => _update((_) => config);

  Future<void> updateValues({
    bool? volumeKeys,
    bool? invertVolumeKeys,
    int? scrollPixels,
  }) => _update(
    (current) => current.copyWith(
      volumeKeys: volumeKeys,
      invertVolumeKeys: invertVolumeKeys,
      scrollPixels: scrollPixels,
    ),
  );

  Future<void> _update(
    ReaderKeysConfigGlitch Function(ReaderKeysConfigGlitch) change,
  ) async {
    final result = _writes.run(() async {
      await ready;
      final config = change(state);
      await _store.save(config);
      if (ref.mounted) state = config;
    });
    await result;
  }
}

final readerKeysConfigGlitchProvider =
    NotifierProvider<ReaderKeysConfigNotifierGlitch, ReaderKeysConfigGlitch>(
      ReaderKeysConfigNotifierGlitch.new,
    );

class ReaderVolumeKeyChannelGlitch {
  ReaderVolumeKeyChannelGlitch._() {
    _channel.setMethodCallHandler(_onCall);
  }
  static final instance = ReaderVolumeKeyChannelGlitch._();
  static const _channel = MethodChannel(
    'com.kodjodevf.mangayomi.glitch/volume_keys',
  );

  @visibleForTesting
  static bool? supportedOverride;
  static bool get supported =>
      supportedOverride ?? (!kIsWeb && Platform.isAndroid);

  Object? _owner;
  void Function(bool down)? _handler;
  bool _enabled = false;

  Future<dynamic> _onCall(MethodCall call) async {
    if (call.method == 'volume') {
      _handler?.call(call.arguments == 'down');
    }
    return null;
  }

  void claim(Object owner, bool enabled, void Function(bool down) handler) {
    _owner = owner;
    _handler = handler;
    unawaited(_setEnabled(enabled));
  }

  void release(Object owner) {
    if (!identical(_owner, owner)) return;
    _owner = null;
    _handler = null;
    unawaited(_setEnabled(false));
  }

  Future<void> _setEnabled(bool enabled) async {
    if (!supported || _enabled == enabled) return;
    _enabled = enabled;
    try {
      await _channel.invokeMethod<void>('setEnabled', enabled);
    } catch (e) {
      AppLogger.log(
        'Reader keys: volume key channel unavailable: $e',
        logLevel: LogLevel.warning,
      );
    }
  }
}

class ReaderVolumeKeysGlitch extends ConsumerStatefulWidget {
  const ReaderVolumeKeysGlitch({
    super.key,
    required this.child,
    required this.onPage,
    this.scroll,
    this.channel,
  });

  final Widget child;
  final void Function(bool forward) onPage;
  final ScrollController? scroll;
  final ReaderVolumeKeyChannelGlitch? channel;

  @override
  ConsumerState<ReaderVolumeKeysGlitch> createState() =>
      _ReaderVolumeKeysGlitchState();
}

class _ReaderVolumeKeysGlitchState
    extends ConsumerState<ReaderVolumeKeysGlitch> {
  late final _channel = widget.channel ?? ReaderVolumeKeyChannelGlitch.instance;

  void _onKey(bool down) {
    if (!mounted) return;
    final config = ref.read(readerKeysConfigGlitchProvider);
    if (!config.volumeKeys) return;
    final forward = down != config.invertVolumeKeys;
    final scroll = widget.scroll;
    if (scroll == null || !scroll.hasClients) {
      widget.onPage(forward);
      return;
    }
    final position = scroll.position;
    final target = (scroll.offset + (forward ? 1 : -1) * config.scrollPixels)
        .clamp(position.minScrollExtent, position.maxScrollExtent)
        .toDouble();
    if (target == scroll.offset) return;
    scroll.animateTo(
      target,
      duration: ShioriMotion.fast,
      curve: ShioriMotion.standardCurve,
    );
  }

  @override
  Widget build(BuildContext context) {
    final enabled = ref.watch(
      readerKeysConfigGlitchProvider.select((c) => c.volumeKeys),
    );
    _channel.claim(this, enabled, _onKey);
    return widget.child;
  }

  @override
  void dispose() {
    _channel.release(this);
    super.dispose();
  }
}
