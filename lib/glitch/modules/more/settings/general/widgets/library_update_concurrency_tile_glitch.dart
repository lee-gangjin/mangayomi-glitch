import 'package:mangayomi/glitch/utils/locale_glitch.dart';
import 'package:shiori/shiori.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/glitch/services/library_update_concurrency_glitch.dart';
import 'package:mangayomi/glitch/utils/toast_glitch.dart';

class LibraryUpdateConcurrencyTileGlitch extends ConsumerWidget {
  const LibraryUpdateConcurrencyTileGlitch({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ko = context.koGlitch;
    final config = ref.watch(libraryUpdateConfigGlitchProvider);
    final notifier = ref.read(libraryUpdateConfigGlitchProvider.notifier);
    Future<void> save({
      int? concurrency,
      int? perSource,
      bool? hideToast,
      bool? refreshOnOpen,
      bool? smartUpdate,
      bool? smartSkipFinished,
    }) async {
      try {
        await notifier.updateValues(
          concurrency: concurrency,
          perSource: perSource,
          hideToast: hideToast,
          refreshOnOpen: refreshOnOpen,
          smartUpdate: smartUpdate,
          smartSkipFinished: smartSkipFinished,
        );
      } catch (_) {
        if (context.mounted) {
          toastSaveFailedGlitch(context);
        }
      }
    }

    return Column(
      children: [
        ShioriSliderRow(
          icon: Symbols.sync_rounded,
          title: ko ? '보관함 동시 갱신' : 'Parallel library updates',
          value: config.concurrency.toDouble(),
          min: libraryUpdateConcurrencyChoicesGlitch.first.toDouble(),
          max: libraryUpdateConcurrencyChoicesGlitch.last.toDouble(),
          divisions: libraryUpdateConcurrencyChoicesGlitch.length - 1,
          onChanged: (v) => save(concurrency: v.round()),
        ),
        ShioriSliderRow(
          icon: Symbols.language_rounded,
          title: ko ? '소스당 동시 갱신' : 'Parallel updates per source',
          value: config.perSource.toDouble(),
          min: libraryUpdatePerSourceChoicesGlitch.first.toDouble(),
          max: libraryUpdatePerSourceChoicesGlitch.last.toDouble(),
          divisions: libraryUpdatePerSourceChoicesGlitch.length - 1,
          onChanged: (v) => save(perSource: v.round()),
        ),
        ShioriSwitchRow(
          title: ko ? '보관함 갱신 알림 끄기' : 'Hide library update toast',
          value: config.hideToast,
          onChanged: (v) => save(hideToast: v),
        ),
        ShioriSwitchRow(
          title: ko ? '시리즈 열람 시 갱신' : 'Refresh when opening a series',
          value: config.refreshOnOpen,
          onChanged: (v) => save(refreshOnOpen: v),
        ),
        ShioriSwitchRow(
          title: ko ? '스마트 업데이트 (연재 주기 예측)' : 'Smart update (schedule prediction)',
          subtitle: ko
              ? '최근 회차 간격의 80% 이내에 갱신된 작품은 건너뜀'
              : 'Skip works refreshed within 80% of predicted release interval',
          value: config.smartUpdate,
          onChanged: (v) => save(smartUpdate: v),
        ),
        ShioriSwitchRow(
          title: ko
              ? '완결·종료·중단 작품 자동 제외'
              : 'Skip completed, finished & canceled',
          value: config.smartSkipFinished,
          onChanged: (v) => save(smartSkipFinished: v),
        ),
      ],
    );
  }
}
