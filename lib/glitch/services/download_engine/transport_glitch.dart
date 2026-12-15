import 'dart:collection';
import 'dart:io';
import 'dart:typed_data';

import 'package:mangayomi/glitch/services/translate/delegated_image_glitch.dart';
import 'package:mangayomi/glitch/services/download_manager/download_receipt_glitch.dart';
import 'package:mangayomi/models/page.dart';
import 'package:mangayomi/models/video.dart';
import 'package:mangayomi/utils/downloaded_page_file.dart';
import 'package:path/path.dart' as p;

import 'fetch_glitch.dart';
import 'hls_glitch.dart';

import 'package:mangayomi/glitch/models/download_job_glitch.dart';

typedef DownloadArchiveGlitch = ({
  String path,
  String directory,
  String? comicInfo,
});

typedef DownloadTranslateRequestGlitch = ({
  DelegatedImageGlitch? delegated,
  String source,
  String target,
  String ocr,
  String series,
  String chapter,
});

class DownloadTransferGlitch {
  const DownloadTransferGlitch({
    required this.kind,
    required this.files,
    this.temp,
    this.state,
    this.id = 0,
    this.generation = 0,
    this.title = '',
    this.series = '',
    this.identity = '',
    this.subtitles = const [],
    this.wifiOnly = false,
    this.system = true,
    this.archive,
    this.translate,
  });
  final String kind;
  final List<PageUrl> files;
  final Directory? temp;
  final int id;
  final int generation;
  final String title;
  final String series;
  final String identity;
  final List<Track> subtitles;
  final bool wifiOnly;
  final bool system;
  final DownloadArchiveGlitch? archive;
  final DownloadTranslateRequestGlitch? translate;
  final String? state;
}

abstract interface class DownloadTransportGlitch {
  bool get detached;
  bool accepts(DownloadTransferGlitch transfer);
  Future<void> transfer(
    DownloadTransferGlitch transfer,
    DownloadFetchGlitch fetch,
    void Function(double fraction) progress,
  );
}

class DartDownloadTransportGlitch implements DownloadTransportGlitch {
  const DartDownloadTransportGlitch({this.workers = 4});
  final int workers;

  @override
  bool get detached => false;

  @override
  bool accepts(DownloadTransferGlitch transfer) => true;

  @override
  Future<void> transfer(
    DownloadTransferGlitch transfer,
    DownloadFetchGlitch fetch,
    void Function(double fraction) progress,
  ) async {
    switch (transfer.kind) {
      case 'images':
        await _images(fetch, transfer.files, progress);
      case 'video' || 'file':
        await _video(fetch, transfer.files.single, progress);
      case 'hls':
        final page = transfer.files.single;
        final output = File(page.fileName!);
        if (_verified(page, output)) return;
        await transferHlsGlitch(
          fetch: fetch,
          url: page.url,
          headers: page.headers,
          output: output,
          temp: transfer.temp!,
          onProgress: progress,
          workers: workers,
        );
        await writeDownloadReceipt(page, output);
      default:
        throw DownloadFatalGlitch('Unknown transfer kind ${transfer.kind}');
    }
  }

  static bool _verified(PageUrl page, File file) =>
      file.existsSync() && verifiedDownloadFile(page, file);

  Future<void> _video(
    DownloadFetchGlitch fetch,
    PageUrl page,
    void Function(double) progress,
  ) async {
    final output = File(page.fileName!);
    if (_verified(page, output)) return;
    await fetch.file(
      page.url,
      page.headers,
      output,
      onBytes: (received, total) {
        if (total != null && total > 0) progress(received / total);
      },
    );
    await writeDownloadReceipt(page, output);
  }

  Future<void> _images(
    DownloadFetchGlitch fetch,
    List<PageUrl> pages,
    void Function(double) progress,
  ) async {
    var done = 0;
    final queue = Queue<PageUrl>();
    for (final page in pages) {
      if (verifiedDownloadImageGlitch(page) != null) {
        done++;
      } else {
        queue.add(page);
      }
    }
    progress(done / pages.length);
    Future<void> worker() async {
      while (queue.isNotEmpty) {
        final page = queue.removeFirst();
        await storeDownloadedPageGlitch(
          page,
          await fetch.bytes(page.url, page.headers),
        );
        done++;
        progress(done / pages.length);
      }
    }

    final failures = <Object>[];
    await Future.wait([
      for (var i = 0; i < workers.clamp(1, 8); i++)
        worker().catchError((Object error) {
          failures.add(error);
          queue.clear();
        }),
    ]);
    if (failures.isNotEmpty) throw failures.first;
  }
}

Future<File> storeDownloadedPageGlitch(PageUrl page, Uint8List bytes) async {
  if (!validDownloadImage(bytes)) {
    throw const DownloadRetryGlitch('Invalid image response', refresh: true);
  }
  final extension = detectImageExtension(bytes);
  final target = File(p.setExtension(page.fileName!, extension));
  await target.parent.create(recursive: true);
  final staged = File('${target.path}.part');
  await staged.writeAsBytes(bytes);
  await staged.rename(target.path);
  await writeDownloadReceipt(page, target, extension: extension);
  for (final other in knownPageImageExtensions) {
    if (other == extension) continue;
    final stale = File(p.setExtension(page.fileName!, other));
    if (stale.existsSync()) stale.deleteSync();
  }
  return target;
}
