import 'package:mangayomi/utils/locale_glitch.dart';
import 'package:shiori/shiori.dart';

import 'dart:convert';

import 'package:mangayomi/services/live_sync/runtime_glitch.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:mangayomi/services/live_sync/account_glitch.dart';

class LiveSyncWorksScreenGlitch extends ConsumerStatefulWidget {
  const LiveSyncWorksScreenGlitch({super.key, required this.scope});
  final String scope;

  @override
  ConsumerState<LiveSyncWorksScreenGlitch> createState() =>
      _LiveSyncWorksScreenGlitchState();
}

class _LiveSyncWorksScreenGlitchState
    extends ConsumerState<LiveSyncWorksScreenGlitch> {
  final _works = <Map<String, dynamic>>[];
  int _page = 0;
  bool _busy = false, _more = false;
  String? _error;
  bool get ko => context.koGlitch;
  String tr(String korean, String english) => ko ? korean : english;
  LiveSyncAccountGlitch get account =>
      ref.read(liveSyncAccountProviderGlitch.notifier);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load(reset: true));
  }

  Future<void> _load({bool reset = false}) async {
    if (!mounted || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (reset) {
        final info = await account.request(widget.scope, 'info');
        if (info['capabilities'] is! List ||
            !(info['capabilities'] as List).contains('account_works')) {
          throw const LiveSyncErrorGlitch('works_unavailable');
        }
      }
      final page = reset ? 0 : _page;
      final response = await account.request(widget.scope, 'works?page=$page');
      final works = response['works'];
      if (works is! List ||
          works.length > 50 ||
          response['has_more'] is! bool ||
          works.any(
            (w) =>
                w is! Map<String, dynamic> ||
                [
                  'source_key',
                  'url',
                  'name',
                  'source_name',
                ].any((key) => w[key] is! String) ||
                [
                  'read_chapters',
                  'synced_chapters',
                ].any((key) => w[key] is! int || (w[key] as int) < 0),
          )) {
        throw const LiveSyncErrorGlitch('invalid_response');
      }
      if (!mounted) return;
      setState(() {
        if (reset) _works.clear();
        _works.addAll(works.cast<Map<String, dynamic>>());
        _page = page + 1;
        _more = response['has_more'] as bool;
      });
    } on LiveSyncErrorGlitch catch (error) {
      if (mounted) setState(() => _error = error.code);
    } catch (_) {
      if (mounted) setState(() => _error = 'request_failed');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete(Map<String, dynamic> work) async {
    final confirmed = await showShioriConfirm(
      context,
      title: tr('서버 기록 삭제', 'Delete server records'),
      message:
          "${work['name']}\n\n${tr('이 작품과 회차의 서버 기록을 삭제합니다. 기기의 라이브러리·읽기 기록·다운로드는 유지됩니다. 기기에서 다시 변경하면 서버로 전송될 수 있습니다.', 'Delete the server records for this work and its chapters. Libraries, reading records and downloads on devices are preserved. Later changes on a device may upload them again.')}",
      confirmLabel: tr('삭제', 'Delete'),
      cancelLabel: tr('취소', 'Cancel'),
      destructive: true,
    );
    if (confirmed != true || !mounted || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    var deleted = false;
    try {
      final response = await account.request(
        widget.scope,
        'works',
        method: 'DELETE',
        body: {
          'source_key': work['source_key'],
          'url': work['url'],
          if (ref
                  .read(liveSyncRuntimeProviderGlitch.notifier)
                  .journal
                  ?.getSync('control', 'library_epoch')
              case final epoch?)
            'library_epoch': jsonDecode(epoch.data),
        },
      );
      if (response['ok'] != true) {
        throw const LiveSyncErrorGlitch('invalid_response');
      }
      deleted = true;
      ref.invalidate(liveSyncOverviewProviderGlitch(widget.scope));
    } catch (_) {
      if (mounted) setState(() => _error = 'delete_failed');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (deleted) await _load(reset: true);
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(liveSyncAccountProviderGlitch).session;
    final active = session?.scope == widget.scope;
    final numbers = NumberFormat.decimalPattern(ko ? 'ko' : 'en');
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('동기화된 작품', 'Synced works')),
        actions: [
          IconButton(
            tooltip: tr('새로고침', 'Refresh'),
            icon: const Icon(Symbols.refresh_rounded),
            onPressed: active && !_busy ? () => _load(reset: true) : null,
          ),
        ],
      ),
      body: !active
          ? Center(child: Text(tr('다시 로그인하세요.', 'Sign in again.')))
          : Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: ShioriLayout.contentWidth,
                ),
                child: ListView(
                  padding: EdgeInsets.fromLTRB(
                    16,
                    8,
                    16,
                    MediaQuery.paddingOf(context).bottom + 24,
                  ),
                  children: [
                    SizedBox(
                      height: 2,
                      child: _busy ? const ShioriProgressBar(height: 2) : null,
                    ),
                    if (_error != null)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        child: Text(
                          _error == 'works_unavailable'
                              ? tr(
                                  '서버 업데이트가 필요합니다.',
                                  'A server update is required.',
                                )
                              : _error == 'delete_failed'
                              ? tr(
                                  '삭제 결과를 확인하지 못했습니다. 새로고침 후 확인하세요.',
                                  'Could not confirm deletion. Refresh to check the result.',
                                )
                              : tr(
                                  '목록을 불러오지 못했습니다. 다시 시도하세요.',
                                  'Could not load works. Try again.',
                                ),
                        ),
                      ),
                    if (!_busy && _error == null && _works.isEmpty)
                      Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(tr('동기화된 작품이 없습니다.', 'No synced works.')),
                      ),
                    for (final work in _works)
                      ShioriListRow(
                        title: '${work['name']}',
                        subtitle:
                            '${work['source_name']}\n${tr('읽은 회차', 'Read chapters')} ${numbers.format(work['read_chapters'])} / ${numbers.format(work['synced_chapters'])}',
                        trailing: IconButton(
                          tooltip: tr('서버 기록 삭제', 'Delete server records'),
                          icon: const Icon(Symbols.delete_outline_rounded),
                          onPressed: !_busy ? () => _delete(work) : null,
                        ),
                      ),
                    if (_more)
                      ShioriButton.quiet(
                        onPressed: _busy ? null : _load,
                        label: tr('더 보기', 'Load more'),
                      ),
                  ],
                ),
              ),
            ),
    );
  }
}
