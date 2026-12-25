import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/track.dart';
import 'package:mangayomi/models/track_preference.dart';
import 'package:mangayomi/modules/manga/detail/providers/track_state_providers.dart';
import 'package:mangayomi/modules/manga/detail/widgets/tracker_search_widget.dart';
import 'package:mangayomi/modules/manga/detail/widgets/tracker_widget.dart';
import 'package:mangayomi/modules/more/settings/track/widgets/track_listile.dart';
import 'package:mangayomi/repositories/track_repository.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/utils/error_toast.dart';
import 'package:super_sliver_list/super_sliver_list.dart';

/// Opens the tracker list bottom sheet for [manga]. [entries] is the set of
/// logged-in tracker services. Each row shows the current tracking state
/// ([TrackerWidget]) or an "add tracker" tile that runs a search, or, for the
/// local tracker, adds the series as it is. Shared by the
/// classic manga detail and the TV anime detail so both behave identically.
void openTrackingMenu({
  required BuildContext context,
  required Manga manga,
  required List<TrackPreference> entries,
}) {
  final visibleEntries = entries
      .where(
        (e) =>
            !(manga.itemType == ItemType.anime &&
                e.syncId == TrackerProviders.mangaBaka.syncId),
      )
      .toList();
  showShioriSheet<void>(
    context,
    title: context.l10n.tracking,
    builder: (context) => Consumer(
      builder: (context, ref, _) {
        return Padding(
          // Clear of the system navigation bar, so the last tracker is not
          // behind the on-screen buttons.
          padding: EdgeInsets.fromLTRB(
            ShioriSpace.s8,
            0,
            ShioriSpace.s8,
            ShioriSpace.s8 + MediaQuery.viewPaddingOf(context).bottom,
          ),
          child: SuperListView.separated(
            padding: const EdgeInsets.all(0),
            itemCount: visibleEntries.length,
            primary: false,
            shrinkWrap: true,
            itemBuilder: (context, index) {
              final entry = visibleEntries[index];
              final entrySyncId = entry.syncId!;
              return StreamBuilder(
                stream: trackRepository.watchBySyncIdAndMangaId(
                  entrySyncId,
                  manga.id!,
                ),
                builder: (context, snapshot) {
                  List<Track>? trackRes = snapshot.hasData ? snapshot.data : [];
                  return trackRes!.isNotEmpty
                      ? TrackerWidget(
                          mangaId: manga.id!,
                          syncId: entrySyncId,
                          trackRes: trackRes.first,
                          itemType: manga.itemType,
                        )
                      : TrackListile(
                          text: l10nLocalizations(context)!.add_tracker,
                          onTap: () async {
                            if (entrySyncId == TrackerProviders.local.syncId) {
                              try {
                                await ref
                                    .read(
                                      trackStateProvider(
                                        track: null,
                                        itemType: manga.itemType,
                                        widgetRef: ref,
                                      ).notifier,
                                    )
                                    .trackLocally(manga);
                              } catch (e, stack) {
                                toastError(
                                  e,
                                  stack: stack,
                                  source: 'tracker add',
                                );
                              }
                              return;
                            }
                            final trackSearch =
                                await trackersSearchDraggableMenu(
                                  context,
                                  itemType: manga.itemType,
                                  track: Track(
                                    status: TrackStatus.planToRead,
                                    syncId: entrySyncId,
                                    title: manga.name ?? '',
                                  ),
                                );
                            if (trackSearch != null && context.mounted) {
                              try {
                                await ref
                                    .read(
                                      trackStateProvider(
                                        track: null,
                                        itemType: manga.itemType,
                                        widgetRef: ref,
                                      ).notifier,
                                    )
                                    .setTrackSearch(
                                      trackSearch,
                                      manga.id!,
                                      entrySyncId,
                                    );
                              } catch (e, stack) {
                                toastError(
                                  e,
                                  stack: stack,
                                  source: 'tracker add',
                                );
                              }
                            }
                          },
                          id: entrySyncId,
                          entries: const [],
                        );
                },
              );
            },
            separatorBuilder: (_, _) => const SizedBox(height: ShioriSpace.s8),
          ),
        );
      },
    ),
  );
}
