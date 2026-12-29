import 'package:mangayomi/glitch/utils/locale_glitch.dart';
import 'package:shiori/shiori.dart';

import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/glitch/services/desktop_update_glitch.dart';
import 'package:mangayomi/glitch/services/app_exit_glitch.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:window_manager/window_manager.dart';

class DesktopUpdateDialogGlitch extends StatefulWidget {
  final String version;
  @visibleForTesting
  final DesktopUpdaterGlitch? updater;
  @visibleForTesting
  final Future<AppExitStateGlitch> Function()? prepareExit;
  @visibleForTesting
  final VoidCallback? cancelExit;
  @visibleForTesting
  final Future<void> Function()? closeExit;
  const DesktopUpdateDialogGlitch({
    super.key,
    required this.version,
    this.updater,
    this.prepareExit,
    this.cancelExit,
    this.closeExit,
  });

  @override
  State<DesktopUpdateDialogGlitch> createState() =>
      _DesktopUpdateDialogGlitchState();
}

class _DesktopUpdateDialogGlitchState extends State<DesktopUpdateDialogGlitch> {
  DesktopUpdaterGlitch? _updater;
  bool _busy = false;
  bool _ready = false;
  bool _installing = false;
  bool _preparing = false;
  int _request = 0;
  double? _progress;
  String? _error;
  String? _saved;

  String tr(String ko, String en) => context.koGlitch ? ko : en;

  @override
  void dispose() {
    _request++;
    if (_preparing) _releaseExit();
    unawaited(_updater?.cancel());
    super.dispose();
  }

  Future<void> _download() async {
    final updater = widget.updater ?? DesktopUpdaterGlitch();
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
    if (_busy || _preparing || _installing) return;
    final request = ++_request;
    var released = false;
    setState(() {
      _preparing = true;
      _error = null;
    });
    try {
      final state =
          await (widget.prepareExit?.call() ??
              AppExitGlitch.prepare(limit: const Duration(seconds: 30)));
      if (!mounted || request != _request) return;
      released = state == AppExitStateGlitch.cancelled;
      if (state != AppExitStateGlitch.ready) {
        throw const DesktopUpdateErrorGlitch('install');
      }
      setState(() {
        _preparing = false;
        _installing = true;
      });
      await _updater!.install();
      await (widget.closeExit ??
          (Platform.isLinux ? AppExitGlitch.close : windowManager.close))();
    } catch (_) {
      if (!mounted || request != _request) return;
      if (_installing) _updater?.abortInstall();
      if (!released) _releaseExit();
      setState(() {
        _preparing = false;
        _installing = false;
        _error = 'install';
      });
    }
  }

  void _releaseExit() {
    try {
      (widget.cancelExit ?? AppExitGlitch.cancel)();
    } catch (_) {}
  }

  void _cancelPreparation() {
    _request++;
    _releaseExit();
    setState(() => _preparing = false);
  }

  Future<void> _save() async {
    if (_busy || _preparing || _installing) return;
    setState(() {
      _busy = true;
      _error = null;
      _progress = null;
    });
    try {
      final directory = await FilePicker.getDirectoryPath();
      if (directory == null || !mounted) return;
      final path = await _updater!.saveLinux(directory);
      if (mounted) setState(() => _saved = path);
    } catch (_) {
      if (mounted) setState(() => _error = 'save');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final errors = {
      'metadata': tr(
        '검증 가능한 업데이트 정보가 아직 없습니다. 나중에 다시 시도하세요.',
        'Verified update information is not available yet. Try again later.',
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
      'architecture': tr(
        '이 기기에 맞는 업데이트가 없습니다.',
        'No update is available for this architecture.',
      ),
      'save': tr(
        '파일을 저장하지 못했습니다. 다른 폴더를 선택하세요.',
        'Could not save the file. Choose another folder.',
      ),
    };
    return PopScope(
      canPop: !_installing && !(_busy && _ready),
      child: ShioriDialog(
        title: tr('앱 업데이트', 'App update'),
        content: SizedBox(
          width: ShioriLayout.contentWidth,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('툰뷰어 ${widget.version}'),
              const SizedBox(height: ShioriSpace.s16),
              Text(
                _preparing
                    ? tr('종료를 준비합니다.', 'Preparing to restart.')
                    : _installing
                    ? tr('앱을 다시 시작합니다.', 'Restarting the app.')
                    : _ready
                    ? _updater!.canInstall
                          ? tr('설치 준비가 끝났습니다.', 'Ready to install.')
                          : tr(
                              '현재 앱을 안전하게 교체할 수 없습니다. 파일을 저장한 뒤 앱을 닫고 기존 AppImage를 수동으로 교체하세요.',
                              'This app cannot be replaced safely. Save the file, close this app, then replace the original AppImage manually.',
                            )
                    : tr(
                        '업데이트를 다운로드한 뒤 설치하고 다시 시작합니다.',
                        'Download the update, then install and restart.',
                      ),
              ),
              if (_saved != null) ...[
                const SizedBox(height: ShioriSpace.s16),
                SelectableText(_saved!),
              ],
              if (_busy || _preparing || _installing) ...[
                const SizedBox(height: ShioriSpace.s16),
                ShioriProgressBar(
                  value: _preparing || _installing ? null : _progress,
                ),
                const SizedBox(height: ShioriSpace.s8),
                Text(
                  _preparing || _installing || _progress == null
                      ? tr('준비 중', 'Preparing')
                      : '${(_progress! * 100).round()}%',
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: ShioriSpace.s16),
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
            onPressed: _installing || (_busy && _ready)
                ? null
                : () {
                    if (_installing || (_busy && _ready)) return;
                    if (_preparing) {
                      _cancelPreparation();
                    } else {
                      Navigator.pop(context);
                    }
                  },
            label: tr('취소', 'Cancel'),
          ),
          if (Platform.isLinux && _ready && _updater!.canInstall)
            ShioriButton.quiet(
              onPressed: _busy || _preparing || _installing ? null : _save,
              label: tr('파일 저장', 'Save file'),
            ),
          ShioriButton(
            onPressed: _busy || _preparing || _installing
                ? null
                : _ready
                ? _updater!.canInstall
                      ? _install
                      : _save
                : _download,
            label: _ready
                ? _updater!.canInstall
                      ? tr('설치 후 재시작', 'Install and restart')
                      : tr('파일 저장', 'Save file')
                : tr('다운로드', 'Download'),
          ),
        ],
      ),
    );
  }
}
