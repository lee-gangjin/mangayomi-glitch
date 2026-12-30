import 'package:mangayomi/glitch/services/page_turn_glitch.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/providers/reader_state_provider.dart';
import 'package:mangayomi/repositories/db_write_queue.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/glitch/services/file_setting_glitch.dart';

enum PageTransitionGlitch {
  off,
  animation,
  flipbook;

  bool get animated => this != off;

  static PageTransitionGlitch resolve({
    required bool animated,
    required bool curl,
    required ReaderMode mode,
  }) {
    if (!animated) return off;
    return curl && mode.isHorizontalPaged ? flipbook : animation;
  }
}

final _transition = Provider.autoDispose
    .family<PageTransitionGlitch, ({ReaderMode mode, bool novel})>((
      ref,
      scope,
    ) {
      final animated = scope.novel
          ? pageTurnAnimatedGlitch(
              scope.mode,
              skipLtr: ref.watch(pageTurnGlitchProvider),
            )
          : ref.watch(animatePageTransitionsStateProvider);
      final curl =
          scope.mode.isHorizontalPaged &&
          (ref.watch(pageCurlProviderGlitch).value ?? false);
      return PageTransitionGlitch.resolve(
        animated: animated,
        curl: curl,
        mode: scope.mode,
      );
    });

Provider<PageTransitionGlitch> readerTransitionGlitch(
  ReaderMode mode, {
  bool novel = false,
}) => _transition((mode: mode, novel: novel));

class PageCurlSettingGlitch {
  PageCurlSettingGlitch._();

  static final store = FileSettingGlitch<bool>(
    'glitch_page_curl',
    false,
    decodeBoolFileGlitch,
  );
}

final pageCurlProviderGlitch =
    AsyncNotifierProvider<PageCurlNotifierGlitch, bool>(
      PageCurlNotifierGlitch.new,
    );

class PageCurlNotifierGlitch extends AsyncNotifier<bool>
    with SerialWritesGlitch<bool> {
  @override
  Future<bool> build() async {
    await PageCurlSettingGlitch.store.load();
    return PageCurlSettingGlitch.store.current;
  }

  final _choices = DbWriteQueue();

  Future<void> select(
    PageTransitionGlitch choice, {
    required bool novel,
    required ReaderMode mode,
  }) => _choices.run(() async {
    if (novel && mode != ReaderMode.ltr) return;
    if (choice == PageTransitionGlitch.flipbook && !mode.isHorizontalPaged) {
      return;
    }
    final previous = await future;
    final curl = choice == PageTransitionGlitch.flipbook;
    final changeCurl = mode.isHorizontalPaged && previous != curl;
    if (changeCurl) await set(curl);
    try {
      if (novel) {
        final turns = ref.read(pageTurnGlitchProvider.notifier);
        await turns.ready;
        if (ref.read(pageTurnGlitchProvider) == choice.animated) {
          await turns.setSkipLtr(!choice.animated);
        }
      } else if (ref.read(animatePageTransitionsStateProvider) !=
          choice.animated) {
        await ref
            .read(animatePageTransitionsStateProvider.notifier)
            .set(choice.animated);
      }
    } catch (_) {
      if (changeCurl) await set(previous);
      rethrow;
    }
  });

  Future<void> set(bool value) =>
      writeGlitch(() => PageCurlSettingGlitch.store.save(value));
}
