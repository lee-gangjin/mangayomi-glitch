import 'package:mangayomi/glitch/modules/manga/detail/manga_detail_first_frame_glitch.dart'; // GLITCH
import 'package:mangayomi/glitch/modules/widgets/cast_glitch.dart'; // GLITCH
import 'package:mangayomi/glitch/services/library_update_concurrency_glitch.dart'; // GLITCH
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/modules/manga/detail/manga_details_view.dart';
import 'package:mangayomi/modules/manga/detail/providers/update_manga_detail_providers.dart';
import 'package:mangayomi/modules/manga/detail/providers/isar_providers.dart';
import 'package:mangayomi/modules/widgets/error_text.dart';
import 'package:mangayomi/modules/widgets/progress_center.dart';
import 'package:mangayomi/repositories/source_repository.dart';

class MangaReaderDetail extends ConsumerStatefulWidget {
  final int mangaId;
  const MangaReaderDetail({super.key, required this.mangaId});

  @override
  ConsumerState<MangaReaderDetail> createState() => _MangaReaderDetailState();
}

class _MangaReaderDetailState extends ConsumerState<MangaReaderDetail> {
  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    // Wait for the widget tree to settle before loading detail
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return; // GLITCH
    await ref.read(libraryUpdateConfigGlitchProvider.notifier).ready;
    if (!mounted) return;
    await ref.read(
      updateMangaDetailProvider(mangaId: widget.mangaId, isInit: true).future,
    );
    if (mounted) {
      setState(() {
        _isLoading = false;
      });
    }
  }

  bool _isLoading = true;
  @override
  Widget build(BuildContext context) {
    final manga = firstFrameMangaGlitch(ref.watch(getMangaDetailStreamProvider(mangaId: widget.mangaId)), widget.mangaId); // GLITCH
    return Scaffold(
      body: manga.when(
        data: (manga) {
          if (manga == null) {
            return const ProgressCenter();
          }
          final hasSourceInfo = manga.lang != null && manga.source != null;
          return StreamBuilder<List<Source>>(
            initialData: hasSourceInfo
                ? sourceRepository.getActiveByItemTypeLangName(
                    manga.itemType,
                    manga.lang!,
                    manga.source!,
                  )
                : const [],
            stream: hasSourceInfo
                ? sourceRepository.watchActiveByItemTypeLangName(
                    manga.itemType,
                    manga.lang!,
                    manga.source!,
                  )
                : const Stream.empty(),
            builder: (context, snapshot) {
              final sourceExist = snapshot.hasData && snapshot.data!.isNotEmpty;
              return RefreshIndicator(
                onRefresh: () async {
                  if (sourceExist && !_isLoading) {
                    await ref.read(
                      updateMangaDetailProvider(
                        mangaId: manga.id,
                        isInit: false,
                      ).future,
                    );
                  }
                },
                child: Stack(
                  children: [
                    MangaDetailsView(
                      manga: manga,
                      sourceExist: sourceExist,
                      checkForUpdate: (value) async {
                        if (!_isLoading) {
                          setState(() {
                            _isLoading = true;
                          });
                          if (sourceExist) {
                            await ref.read(
                              updateMangaDetailProvider(
                                mangaId: manga.id,
                                isInit: false,
                              ).future,
                            );
                          }
                          if (mounted) {
                            setState(() {
                              _isLoading = false;
                            });
                          }
                        }
                      },
                    ),
                    if (_isLoading)
                      const Positioned(
                        top: 0,
                        left: 0,
                        right: 0,
                        child: Padding(
                          padding: EdgeInsets.only(top: ShioriSpace.s32),
                          child: Center(child: RefreshProgressIndicator()),
                        ),
                      ),
                  ],
                ),
              ).castPreviewGlitch(manga); // GLITCH
            },
          );
        },
        error: (Object error, StackTrace stackTrace) {
          return ErrorText(error);
        },
        loading: () {
          return const ProgressCenter();
        },
      ),
    );
  }
}
