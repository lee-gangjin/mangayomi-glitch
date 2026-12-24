import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/modules/more/download_queue/download_status_glitch.dart';
import 'package:mangayomi/models/download.dart';

void main() {
  Download row({
    String? phase,
    String? detail,
    bool started = true,
    int failed = 0,
  }) =>
      Download(
          id: 1,
          succeeded: 0,
          failed: failed,
          total: 100,
          isDownload: false,
          isStartDownload: started,
        )
        ..phase = phase
        ..detail = detail;

  test('each waiting reason and working stage has its own label', () {
    String? text(Download value) => downloadStatusTextGlitch(value, ko: false);
    expect(text(row(phase: 'queued')), null);
    expect(text(row(phase: 'transferring')), null);
    expect(text(row(phase: 'preparing')), 'Preparing chapter');
    expect(text(row(phase: 'finalizing')), 'Finalizing files');
    expect(
      text(row(phase: 'waiting', detail: 'network')),
      'Waiting for connection',
    );
    expect(text(row(phase: 'waiting', detail: 'wifi')), 'Waiting for Wi-Fi');
    expect(text(row(phase: 'waiting', detail: 'retry')), 'Waiting to retry');
    expect(
      text(row(phase: 'waiting', detail: 'retry|HTTP 503')),
      'Waiting to retry · HTTP 503',
    );
    expect(text(row(phase: 'handed')), null);
    expect(
      downloadStatusTextGlitch(
        row(phase: 'handed'),
        ko: false,
        delegated: true,
      ),
      'Downloading on Glitch Assistant',
    );
    expect(
      downloadStatusTextGlitch(row(phase: 'handed'), ko: true, delegated: true),
      '어시스턴트에서 받는 중',
    );
    expect(text(row(phase: 'paused', started: false)), 'Paused');
    expect(text(row(phase: 'failed', started: false, failed: 1)), null);
    expect(downloadStatusTextGlitch(null, ko: true), null);
    expect(
      downloadStatusTextGlitch(row(phase: 'waiting', detail: 'wifi'), ko: true),
      'Wi-Fi 대기',
    );
  });
}
