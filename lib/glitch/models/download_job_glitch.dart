import 'package:mangayomi/models/download.dart';

enum DownloadStageGlitch {
  queued,
  preparing,
  transferring,
  finalizing,
  handed,
  waiting,
  paused,
  failed,
  complete;

  bool get running =>
      this == preparing || this == transferring || this == finalizing;

  bool get pending =>
      this == queued || this == waiting || this == handed || running;

  static DownloadStageGlitch of(Download row) {
    if (row.isDownload == true) return complete;
    if (row.isStartDownload != true) {
      return (row.failed ?? 0) > 0 ? failed : paused;
    }
    return switch (row.phase) {
      'preparing' => preparing,
      'transferring' => transferring,
      'finalizing' => finalizing,
      'handed' => handed,
      'waiting' => waiting,
      _ => queued,
    };
  }
}

enum DownloadWaitGlitch {
  retry,
  network,
  wifi;

  static DownloadWaitGlitch of(String? detail) {
    final name = detail?.split('|').first;
    return values.firstWhere((wait) => wait.name == name, orElse: () => retry);
  }

  static String? message(String? detail) {
    final split = detail?.indexOf('|') ?? -1;
    return split < 0 ? null : detail!.substring(split + 1);
  }
}

class DownloadJobGlitch {
  const DownloadJobGlitch({
    required this.id,
    required this.generation,
    required this.stage,
    required this.source,
    this.wait = DownloadWaitGlitch.retry,
    this.retryAt = 0,
    this.attempts = 0,
    this.prepared = false,
  });
  final int id;
  final int generation;
  final DownloadStageGlitch stage;
  final String source;
  final DownloadWaitGlitch wait;
  final int retryAt;
  final int attempts;
  final bool prepared;
}

sealed class DownloadFaultGlitch implements Exception {
  const DownloadFaultGlitch(this.message);
  final String message;
  @override
  String toString() => message;
}

class DownloadCancelledGlitch extends DownloadFaultGlitch {
  const DownloadCancelledGlitch() : super('Download cancelled');
}

class DownloadHandedGlitch extends DownloadFaultGlitch {
  const DownloadHandedGlitch()
    : super('Download delegated to Glitch Assistant');
}

class DownloadRetryGlitch extends DownloadFaultGlitch {
  const DownloadRetryGlitch(super.message, {this.refresh = false});
  final bool refresh;
}

class DownloadFatalGlitch extends DownloadFaultGlitch {
  const DownloadFatalGlitch(super.message);
}

const downloadMaxAttemptsGlitch = 5;

Duration downloadBackoffGlitch(int attempts) =>
    Duration(seconds: const [5, 15, 45, 120, 300][(attempts - 1).clamp(0, 4)]);
