import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:mangayomi/glitch/providers/neural_engine_glitch.dart';

import 'model_store_glitch.dart';
import 'upscale_glitch.dart';

const _channel = MethodChannel('glitch/image_metalfx');
const _npuChannel = MethodChannel('glitch/image_npu');
int _nextId = 0;
bool get metalFXPlatformGlitch => Platform.isIOS || Platform.isMacOS;

String? neuralModelGlitch(int mode) =>
    MangaUpscaleModeGlitch.fromNative(mode).neural;

bool neuralEngineAppliesGlitch(int mode) =>
    NeuralEngineGlitch.current &&
    NeuralEngineGlitch.platform &&
    NeuralEngineGlitch.ready &&
    neuralModelGlitch(mode) != null;

bool coreMLAppliesGlitch(int mode) => NeuralEngineGlitch.android
    ? neuralEngineAppliesGlitch(mode)
    : NeuralEngineGlitch.platform && neuralModelGlitch(mode) != null;

void pauseMetalFXGlitch(bool paused) {
  if (!metalFXPlatformGlitch && !NeuralEngineGlitch.android) return;
  unawaited(
    (NeuralEngineGlitch.android ? _npuChannel : _channel)
        .invokeMethod<void>('pause', {'paused': paused})
        .catchError((_) {}),
  );
}

Future<int> upscaleNeuralGlitch(
  String source,
  String target,
  int mode,
  int limit,
  Future<void> cancelled,
) => NeuralEngineGlitch.android
    ? upscaleNpuGlitch(source, target, mode, limit, cancelled)
    : upscaleCoreMLGlitch(source, target, mode, limit, cancelled);

Future<int> upscaleNpuGlitch(
  String source,
  String target,
  int mode,
  int limit,
  Future<void> cancelled,
) => _run(
  _npuChannel,
  source,
  target,
  limit,
  cancelled,
  neuralModelGlitch(mode),
  dir: NeuralEngineGlitch.npuDir,
);

Future<int> upscaleCoreMLGlitch(
  String source,
  String target,
  int mode,
  int limit,
  Future<void> cancelled,
) async {
  final directory = await UpscaleModelStoreGlitch.instance.pathFor(mode);
  if (directory == null) return -5;
  return upscaleMetalFXGlitch(
    source,
    target,
    limit,
    cancelled,
    model: neuralModelGlitch(mode),
    ane: NeuralEngineGlitch.current,
    dir: '$directory/neural',
  );
}

Future<int> upscaleMetalFXGlitch(
  String source,
  String target,
  int limit,
  Future<void> cancelled, {
  String? model,
  bool? ane,
  String? dir,
}) => metalFXPlatformGlitch
    ? _run(
        _channel,
        source,
        target,
        limit,
        cancelled,
        model,
        ane: ane,
        dir: dir,
      )
    : Future.value(-3);

Future<int> _run(
  MethodChannel channel,
  String source,
  String target,
  int limit,
  Future<void> cancelled,
  String? model, {
  bool? ane,
  String? dir,
}) async {
  final id = ++_nextId;
  var finished = false;
  unawaited(
    cancelled.then((_) async {
      if (!finished) {
        try {
          await channel.invokeMethod<void>('cancel', {'id': id});
        } catch (_) {}
      }
    }),
  );
  try {
    return await channel.invokeMethod<int>('run', {
          'id': id,
          'source': source,
          'target': target,
          'limit': limit,
          'model': ?model,
          'ane': ?ane,
          'dir': ?dir,
        }) ??
        -1;
  } on MissingPluginException {
    return -3;
  } on PlatformException {
    return -1;
  } finally {
    finished = true;
  }
}
