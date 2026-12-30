import 'dart:async';
import 'dart:convert';
import 'dart:ffi';

import 'package:flutter_qjs/flutter_qjs.dart';
import 'package:flutter_qjs/quickjs/ffi.dart';
import 'package:mangayomi/glitch/services/http/extension_client_glitch.dart';

class JavascriptRuntimeGlitch extends QuickJsRuntime2 {
  final httpClient = ExtensionClientGlitch();
  Timer? _pump;
  final Set<Timer> _timers = {};
  int _pendingMessages = 0;
  bool _disposing = false;
  bool _closed = false;
  Pointer<JSRuntime>? _nativeRuntime;

  @override
  void initChannelFunctions() {
    final existingRuntimes = Map.of(runtimeOpaques);
    final channels = <String, dynamic Function(dynamic)>{};
    JavascriptRuntime.channelFunctionsRegistered[getEngineInstanceId()] =
        channels;
    final setter =
        evaluate('(key, value) => { globalThis[key] = value; }').rawResult
            as JSInvokable;
    _nativeRuntime = runtimeOpaques.keys.singleWhere(
      (key) => !identical(existingRuntimes[key], runtimeOpaques[key]),
    );
    try {
      setter.invoke([
        'sendMessage',
        (String channel, String message) =>
            channels[channel]?.call(jsonDecode(message)),
      ]);
    } finally {
      setter.free();
    }
  }

  void _schedulePump() {
    if (_closed || _pump != null) return;
    _pump = Timer(Duration.zero, () {
      _pump = null;
      if (_disposing && _pendingMessages == 0) {
        _closed = true;
        JavascriptRuntime.channelFunctionsRegistered.remove(
          getEngineInstanceId(),
        );
        try {
          super.dispose();
        } finally {
          runtimeOpaques.remove(_nativeRuntime);
          httpClient.close();
        }
      } else {
        executePendingJob();
      }
    });
  }

  @override
  JsEvalResult evaluate(
    String command, {
    String? name,
    int? evalFlags,
    String? sourceUrl,
  }) {
    if (_closed) throw StateError('JavaScript runtime is disposed');
    final result = super.evaluate(
      command,
      name: name,
      evalFlags: evalFlags,
      sourceUrl: sourceUrl,
    );
    _schedulePump();
    return result;
  }

  @override
  Future<JsEvalResult> evaluateAsync(String code, {String? sourceUrl}) async {
    final result = evaluate(code, sourceUrl: sourceUrl);
    if (result.rawResult is! Future) return result;
    final value = await (result.rawResult as Future);
    return JsEvalResult(value?.toString() ?? 'null', value);
  }

  @override
  void onMessage(String channelName, dynamic Function(dynamic args) fn) {
    if (channelName == 'SetTimeout') {
      super.onMessage(channelName, (dynamic args) {
        if (_disposing) return;
        late final Timer timer;
        timer = Timer(Duration(milliseconds: args['timeout'] ?? 0), () {
          _timers.remove(timer);
          final index = int.parse(args['timeoutIndex']);
          evaluate('''
            __NATIVE_FLUTTER_JS__setTimeoutCallbacks[$index].call();
            delete __NATIVE_FLUTTER_JS__setTimeoutCallbacks[$index];
          ''');
        });
        _timers.add(timer);
      });
      return;
    }
    super.onMessage(channelName, (dynamic args) {
      if (_disposing) throw StateError('JavaScript runtime is disposed');
      final result = fn(args);
      if (result is! Future) return result;
      _pendingMessages++;
      return result.whenComplete(() {
        _pendingMessages--;
        _schedulePump();
      });
    });
  }

  @override
  void dispose() {
    if (_disposing) return;
    _disposing = true;
    for (final timer in _timers) {
      timer.cancel();
    }
    _timers.clear();
    _schedulePump();
  }
}
