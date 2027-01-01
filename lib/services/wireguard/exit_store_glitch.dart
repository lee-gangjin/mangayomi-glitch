import 'dart:convert';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/services/file_setting_glitch.dart';
import 'package:mangayomi/services/wireguard/exit_route_glitch.dart';
import 'package:mangayomi/services/wireguard/exit_tunnels_glitch.dart';
import 'package:mangayomi/models/page.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/models/video.dart';
import 'package:mangayomi/services/secure_storage.dart';

class ExitNodeGlitch {
  const ExitNodeGlitch({required this.id, required this.name});

  final String id;
  final String name;

  String get exit => exitNodeGlitch(name);

  Map<String, String> toJson() => {'id': id, 'name': name};
}

class ExitSecretsGlitch {
  static Future<String?> Function(String key) read = (key) =>
      secureStorage.read(key: key);
  static Future<void> Function(String key, String? value) write =
      (key, value) => value == null
      ? secureStorage.delete(key: key)
      : secureStorage.write(key: key, value: value);

  static String node(String id) => 'glitch_exit_node_$id';
}

final exitNodesFileGlitch = FileSettingGlitch<List<ExitNodeGlitch>>(
  'glitch_exit_nodes.json',
  const [],
  (text) {
    final raw = jsonDecode(text);
    return List.unmodifiable([
      if (raw is List)
        for (final item in raw)
          if (item is Map && item['id'] is String && item['name'] is String)
            ExitNodeGlitch(id: item['id'], name: item['name']),
    ]);
  },
  (nodes) => [for (final node in nodes) node.toJson()],
);

final sourceExitFileGlitch = FileSettingGlitch<Map<int, String>>(
  'glitch_source_exit.json',
  const {},
  (text) {
    final raw = jsonDecode(text);
    return Map.unmodifiable({
      if (raw is Map)
        for (final entry in raw.entries)
          if (int.tryParse('${entry.key}') case final id?)
            if (validExitGlitch(entry.value)) id: entry.value as String,
    });
  },
  (choices) => {
    for (final entry in choices.entries) '${entry.key}': entry.value,
  },
);

bool validExitGlitch(Object? exit) =>
    exit == exitAssistantGlitch ||
    exit is String &&
        exit.startsWith(exitNodePrefixGlitch) &&
        exit.length > exitNodePrefixGlitch.length;

class SourceExitGlitch {
  static Map<int, String> get current => sourceExitFileGlitch.current;

  static Future<void> load() async {
    ExitRouteGlitch.start = (exit) => ExitTunnelsGlitch.instance.portFor(exit);
    await Future.wait([
      sourceExitFileGlitch.load(),
      exitNodesFileGlitch.load(),
    ]);
  }
}

bool exitSupportedGlitch(Source source) =>
    source.sourceCodeLanguage != SourceCodeLanguage.mihon;

String? exitForSourceGlitch(Source? source) =>
    source == null || !exitSupportedGlitch(source)
    ? null
    : SourceExitGlitch.current[source.id];

Map<String, String> exitMarkerGlitch(Source? source) =>
    ExitRouteGlitch.stamp(null, exitForSourceGlitch(source));

Map<String, String> exitMarkerForIdGlitch(int? sourceId, [Ref? ref]) {
  ref?.watch(sourceExitGlitchProvider);
  return ExitRouteGlitch.stamp(null, SourceExitGlitch.current[sourceId]);
}

T stampExitResultGlitch<T>(T result, String? exit) {
  if (exit == null) return result;
  if (result is Map<String, String>) {
    return ExitRouteGlitch.stamp(result, exit) as T;
  }
  if (result is List) {
    for (final item in result) {
      if (item is Video) {
        item.headers = ExitRouteGlitch.stamp(item.headers, exit);
      } else if (item is PageUrl) {
        item.headers = ExitRouteGlitch.stamp(item.headers, exit);
      }
    }
  }
  return result;
}

Future<String?> ensureExitGlitch(Source? source) async {
  final exit = exitForSourceGlitch(source);
  if (exit != null) await ExitRouteGlitch.port(exit);
  return exit;
}

Future<T> exitScopeGlitch<T>(Source source, Future<T> Function() body) async =>
    ExitRouteGlitch.run(await ensureExitGlitch(source), body);

class SourceExitNotifierGlitch extends AsyncNotifier<Map<int, String>>
    with SerialWritesGlitch<Map<int, String>> {
  @override
  Future<Map<int, String>> build() async {
    await sourceExitFileGlitch.load();
    return sourceExitFileGlitch.current;
  }

  Future<void> set(int sourceId, String? exit) {
    if (exit != null && !validExitGlitch(exit)) {
      throw FormatException('Invalid exit', exit);
    }
    return _save((current) {
      final next = Map<int, String>.of(current);
      exit == null ? next.remove(sourceId) : next[sourceId] = exit;
      return next;
    });
  }

  Future<void> replace(Map<int, String> choices) => _save(
    (_) => {
      for (final entry in choices.entries)
        if (validExitGlitch(entry.value)) entry.key: entry.value,
    },
  );

  Future<void> _rename(String from, String to) => _save(
    (current) => {
      for (final entry in current.entries)
        entry.key: entry.value == from ? to : entry.value,
    },
  );

  Future<void> _save(Map<int, String> Function(Map<int, String>) change) =>
      writeGlitch(() async {
        final saved = await sourceExitFileGlitch.save(
          Map.unmodifiable(change(sourceExitFileGlitch.current)),
        );
        ExitTunnelsGlitch.instance.retain(saved.values.toSet());
        return saved;
      });
}

final sourceExitGlitchProvider =
    AsyncNotifierProvider<SourceExitNotifierGlitch, Map<int, String>>(
      SourceExitNotifierGlitch.new,
    );

class ExitNodesNotifierGlitch extends AsyncNotifier<List<ExitNodeGlitch>>
    with SerialWritesGlitch<List<ExitNodeGlitch>> {
  @override
  Future<List<ExitNodeGlitch>> build() async {
    await exitNodesFileGlitch.load();
    return exitNodesFileGlitch.current;
  }

  String _name(String value, [String? id]) {
    final name = value.trim();
    if (name.isEmpty ||
        utf8.encode(name).length > 100 ||
        RegExp(r'[\x00-\x1f\x7f-\x9f]').hasMatch(name)) {
      throw const FormatException('Invalid exit node name');
    }
    if (exitNodesFileGlitch.current.any(
      (node) => node.name == name && node.id != id,
    )) {
      throw const FormatException('An exit node with this name exists');
    }
    return name;
  }

  Future<ExitNodeGlitch> add(String name, String config) async {
    late ExitNodeGlitch added;
    await writeGlitch(() async {
      final random = Random.secure();
      added = ExitNodeGlitch(
        id: [
          for (var i = 0; i < 8; i++)
            random.nextInt(256).toRadixString(16).padLeft(2, '0'),
        ].join(),
        name: _name(name),
      );
      await ExitSecretsGlitch.write(ExitSecretsGlitch.node(added.id), config);
      ExitTunnelsGlitch.instance.stop(added.exit);
      return exitNodesFileGlitch.save(
        List.unmodifiable([...exitNodesFileGlitch.current, added]),
      );
    });
    return added;
  }

  Future<void> edit(String id, {String? name, String? config}) =>
      writeGlitch(() async {
        final old = exitNodesFileGlitch.current.firstWhere(
          (node) => node.id == id,
          orElse: () => throw StateError('Exit node not found'),
        );
        final next = ExitNodeGlitch(
          id: id,
          name: name == null ? old.name : _name(name, id),
        );
        if (config != null) {
          await ExitSecretsGlitch.write(ExitSecretsGlitch.node(id), config);
        }
        ExitTunnelsGlitch.instance
          ..stop(old.exit)
          ..stop(next.exit);
        final saved = await exitNodesFileGlitch.save(
          List.unmodifiable([
            for (final node in exitNodesFileGlitch.current)
              node.id == id ? next : node,
          ]),
        );
        if (old.exit != next.exit) {
          await ref
              .read(sourceExitGlitchProvider.notifier)
              ._rename(old.exit, next.exit);
        }
        return saved;
      });

  Future<String?> config(String id) =>
      ExitSecretsGlitch.read(ExitSecretsGlitch.node(id));

  Future<void> remove(String id) => writeGlitch(() async {
    final saved = await exitNodesFileGlitch.save(
      List.unmodifiable(
        exitNodesFileGlitch.current.where((node) => node.id != id),
      ),
    );
    await ExitSecretsGlitch.write(ExitSecretsGlitch.node(id), null);
    final names = {for (final node in saved) node.exit};
    ExitTunnelsGlitch.instance.retain({
      for (final exit in ExitTunnelsGlitch.instance.running)
        if (!exit.startsWith(exitNodePrefixGlitch) || names.contains(exit))
          exit,
    });
    return saved;
  });
}

final exitNodesGlitchProvider =
    AsyncNotifierProvider<ExitNodesNotifierGlitch, List<ExitNodeGlitch>>(
      ExitNodesNotifierGlitch.new,
    );
