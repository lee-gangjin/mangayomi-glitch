import 'package:shiori/shiori.dart';
import 'package:mangayomi/glitch/models/download_job_glitch.dart';
import 'package:mangayomi/glitch/modules/manga/download/providers/downloads_glitch.dart';
import 'package:mangayomi/glitch/services/download_manager/archive_upscale_glitch.dart';
import 'package:mangayomi/glitch/utils/locale_glitch.dart';
import 'package:mangayomi/models/download.dart';
import 'package:mangayomi/repositories/download_repository.dart';
import 'package:material_ui/material_ui.dart';

String? downloadStatusTextGlitch(
  Download? row, {
  required bool ko,
  bool delegated = false,
}) {
  if (row == null) return null;
  return switch (DownloadStageGlitch.of(row)) {
    DownloadStageGlitch.handed when delegated =>
      ko ? '어시스턴트에서 받는 중' : 'Downloading on Glitch Assistant',
    DownloadStageGlitch.preparing => ko ? '회차 준비 중' : 'Preparing chapter',
    DownloadStageGlitch.finalizing => ko ? '파일 마무리 중' : 'Finalizing files',
    DownloadStageGlitch.paused => ko ? '일시정지' : 'Paused',
    DownloadStageGlitch.waiting => switch (DownloadWaitGlitch.of(row.detail)) {
      DownloadWaitGlitch.network => ko ? '연결 대기' : 'Waiting for connection',
      DownloadWaitGlitch.wifi => ko ? 'Wi-Fi 대기' : 'Waiting for Wi-Fi',
      DownloadWaitGlitch.retry => [
        ko ? '재시도 대기' : 'Waiting to retry',
        ?DownloadWaitGlitch.message(row.detail),
      ].join(' · '),
    },
    _ => null,
  };
}

class DownloadStatusGlitch extends StatelessWidget {
  const DownloadStatusGlitch({
    super.key,
    required this.id,
    required this.child,
  });
  final int? id;
  final Widget child;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<Set<int>>(
    valueListenable: DownloadsGlitch.assistant.delegated,
    child: child,
    builder: (context, delegated, child) => ValueListenableBuilder(
      valueListenable: archiveUpscaleStagesGlitch,
      child: child,
      builder: (context, stages, fallback) =>
          _text(context, stages, delegated, fallback!),
    ),
  );

  Widget _text(
    BuildContext context,
    Map<int, String> stages,
    Set<int> delegated,
    Widget fallback,
  ) {
    final ko = context.koGlitch;
    final text =
        switch (stages[id]) {
          'queued' => ko ? '원본 저장 · 업스케일 대기' : 'Saved · Upscale queued',
          'upload' => ko ? '원본 저장 · 전송 중' : 'Saved · Uploading CBZ',
          'processing' => ko ? '원본 저장 · 업스케일 중' : 'Saved · Upscaling',
          'replace' => ko ? '업스케일 결과 검증 중' : 'Verifying upscale result',
          _ => null,
        } ??
        downloadStatusTextGlitch(
          id == null ? null : downloadRepository.getById(id!),
          ko: ko,
          delegated: delegated.contains(id),
        );
    return text == null
        ? fallback
        : Text(text, style: context.shiori.text.meta);
  }
}
