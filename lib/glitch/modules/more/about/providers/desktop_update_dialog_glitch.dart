import 'package:mangayomi/glitch/utils/locale_glitch.dart';
import 'package:shiori/shiori.dart';

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/repositories/db_write_queue.dart';
import 'package:mangayomi/glitch/services/desktop_update_glitch.dart';
import 'package:mangayomi/utils/window_geometry.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:window_manager/window_manager.dart';

class DesktopUpdateDialogGlitch extends StatefulWidget {
  final String version;
  const DesktopUpdateDialogGlitch({super.key, required this.version});

  @override
  State<DesktopUpdateDialogGlitch> createState() =>
      _DesktopUpdateDialogGlitchState();
}

class _DesktopUpdateDialogGlitchState extends State<DesktopUpdateDialogGlitch> {
  DesktopUpdaterGlitch? _updater;
  bool _busy = false;
  bool _ready = false;
  bool _installing = false;
  double? _progress;
  String? _error;

  String tr(String ko, String en) => context.koGlitch ? ko : en;

  @override
  void dispose() {
    unawaited(_updater?.cancel());
    super.dispose();
  }

  Future<void> _download() async {
    final updater = DesktopUpdaterGlitch();
    _updater = updater;
    setState(() {
      _busy = true;
      _error = null;
      _progress = null;
    });
    var last = DateTime.now();
    try {
      await updater.prepare(widget.version, (received, total) {
        if (mounted &&
            (total == 0 ||
                received == total ||
                DateTime.now().difference(last).inMilliseconds >= 100)) {
          last = DateTime.now();
          setState(() => _progress = total == 0 ? null : received / total);
        }
      });
      if (mounted) setState(() => _ready = true);
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = error is DesktopUpdateErrorGlitch
              ? error.code
              : 'network',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _install() async {
    setState(() {
      _installing = true;
      _error = null;
    });
    try {
      await WindowGeometryStore.save();
      WidgetsBinding.instance.handleAppLifecycleStateChanged(
        AppLifecycleState.paused,
      );
      await dbWriteQueue.run(() {});
      await _updater!.install();
      await windowManager.close();
    } catch (_) {
      _updater?.abortInstall();
      WidgetsBinding.instance.handleAppLifecycleStateChanged(
        AppLifecycleState.resumed,
      );
      if (mounted) {
        setState(() {
          _installing = false;
          _error = 'install';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final errors = {
      'metadata': tr(
        '앱 내 업데이트 정보를 확인할 수 없습니다. 다운로드 페이지를 이용하세요.',
        'In-app update information is unavailable. Use the download page.',
      ),
      'location': tr(
        '이 위치에는 업데이트를 설치할 수 없습니다. 앱을 쓰기 가능한 폴더로 옮겨 주세요.',
        'Move the app to a writable folder before updating.',
      ),
      'integrity': tr(
        '다운로드 파일 검증에 실패했습니다. 다시 시도하세요.',
        'The downloaded file could not be verified. Try again.',
      ),
      'archive': tr('올바른 업데이트 파일이 아닙니다.', 'The update package is invalid.'),
      'install': tr(
        '업데이트 설치 준비에 실패했습니다. 다시 시도하세요.',
        'Could not prepare the update installation. Try again.',
      ),
    };
    return PopScope(
      canPop: !_installing,
      child: ShioriDialog(
        title: tr('앱 업데이트', 'App update'),
        content: SizedBox(
          width: 380,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('툰뷰어 ${widget.version}'),
              const SizedBox(height: 16),
              Text(
                _installing
                    ? tr('앱을 다시 시작합니다.', 'Restarting the app.')
                    : _ready
                    ? tr('설치 준비가 끝났습니다.', 'Ready to install.')
                    : tr(
                        '업데이트를 다운로드한 뒤 설치하고 다시 시작합니다.',
                        'Download the update, then install and restart.',
                      ),
              ),
              if (_busy || _installing) ...[
                const SizedBox(height: 16),
                ShioriProgressBar(value: _installing ? null : _progress),
                const SizedBox(height: 8),
                Text(
                  _progress == null
                      ? tr('준비 중', 'Preparing')
                      : '${(_progress! * 100).round()}%',
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 16),
                Text(
                  errors[_error] ??
                      tr(
                        '다운로드하지 못했습니다. 네트워크를 확인하세요.',
                        'Download failed. Check your connection.',
                      ),
                  style: TextStyle(
                    color: context.shiori.color.error.foreground,
                  ),
                ),
              ],
            ],
          ),
        ),
        actions: [
          if (_error != null)
            ShioriButton.quiet(
              onPressed: () => launchUrl(
                Uri.parse(
                  'https://github.com/lee-gangjin/mangayomi-glitch/releases',
                ),
                mode: LaunchMode.externalApplication,
              ),
              label: tr('다운로드 페이지', 'Download page'),
            ),
          ShioriButton.quiet(
            onPressed: _installing ? null : () => Navigator.pop(context),
            label: tr('취소', 'Cancel'),
          ),
          ShioriButton(
            onPressed: _busy || _installing
                ? null
                : _ready
                ? _install
                : _download,
            label: _ready
                ? tr('설치 후 재시작', 'Install and restart')
                : tr('다운로드', 'Download'),
          ),
        ],
      ),
    );
  }
}
