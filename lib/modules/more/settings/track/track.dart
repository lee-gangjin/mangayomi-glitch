import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mangayomi/glitch/services/auto_track_glitch.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/track.dart';
import 'package:mangayomi/models/track_preference.dart';
import 'package:mangayomi/repositories/track_repository.dart';
import 'package:mangayomi/modules/more/settings/track/providers/track_providers.dart';
import 'package:mangayomi/modules/more/settings/track/widgets/track_listile.dart';
import 'package:mangayomi/modules/tracker_library/tracker_library_screen.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/services/trackers/anilist.dart';
import 'package:mangayomi/services/trackers/kitsu.dart';
import 'package:mangayomi/services/trackers/local_tracker.dart';
import 'package:mangayomi/services/trackers/mangabaka.dart';
import 'package:mangayomi/services/trackers/myanimelist.dart';
import 'package:mangayomi/services/trackers/simkl.dart';
import 'package:mangayomi/services/trackers/trakt_tv.dart';

class TrackScreen extends ConsumerWidget {
  const TrackScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final updateProgressAfterReading = ref.watch(
      updateProgressAfterReadingStateProvider,
    );
    final l10n = context.l10n;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.tracking)),
      body: SingleChildScrollView(
        padding: pageInsets(context),
        child: StreamBuilder(
          stream: trackRepository.watchAllWithSyncId(),
          builder: (context, snapshot) {
            List<TrackPreference>? entries = snapshot.hasData
                ? snapshot.data
                : [];
            return Column(
              children: [
                ShioriSettingsGroup(
                  children: [
                    ShioriSwitchRow(
                      autofocus: isTv,
                      title: l10n.updateProgressAfterReading,
                      value: updateProgressAfterReading,
                      onChanged: (v) => ref
                          .read(
                            updateProgressAfterReadingStateProvider.notifier,
                          )
                          .set(v),
                    ),
                  ],
                ),
                ShioriSettingsGroup(
                  title: l10n.services,
                  footer: l10n.tracking_warning_info,
                  children: [
                    TrackListile(
                      onTap: () async {
                        await ref
                            .read(
                              anilistProvider(
                                syncId: TrackerProviders.anilist.syncId,
                                widgetRef: ref,
                              ).notifier,
                            )
                            .login();
                      },
                      id: TrackerProviders.anilist.syncId,
                      entries: entries!,
                    ),
                    TrackListile(
                      onTap: () => _showDialogLogin(context, ref),
                      id: TrackerProviders.kitsu.syncId,
                      entries: entries,
                    ),
                    TrackListile(
                      onTap: () async {
                        await ref
                            .read(
                              myAnimeListProvider(
                                syncId: TrackerProviders.myAnimeList.syncId,
                                itemType: null,
                                widgetRef: ref,
                              ).notifier,
                            )
                            .login();
                      },
                      id: TrackerProviders.myAnimeList.syncId,
                      entries: entries,
                    ),
                    TrackListile(
                      onTap: () async {
                        await ref
                            .read(
                              simklProvider(
                                syncId: TrackerProviders.simkl.syncId,
                                itemType: null,
                                widgetRef: ref,
                              ).notifier,
                            )
                            .login();
                      },
                      id: TrackerProviders.simkl.syncId,
                      entries: entries,
                    ),
                    TrackListile(
                      onTap: () async {
                        await ref
                            .read(
                              traktTvProvider(
                                syncId: TrackerProviders.trakt.syncId,
                                itemType: null,
                                widgetRef: ref,
                              ).notifier,
                            )
                            .login();
                      },
                      id: TrackerProviders.trakt.syncId,
                      entries: entries,
                    ),
                    TrackListile(
                      onTap: () => _showMangaBakaLoginDialog(context, ref),
                      id: TrackerProviders.mangaBaka.syncId,
                      entries: entries,
                    ),
                  ],
                ),
                ShioriSettingsGroup(
                  title: l10n.on_this_device,
                  children: [
                    ShioriSwitchRow(
                      title: l10n.local_tracking,
                      subtitle: l10n.local_tracking_desc,
                      value: entries.any(
                        (e) => e.syncId == TrackerProviders.local.syncId,
                      ),
                      onChanged: (on) {
                        final local = ref.read(
                          localTrackerProvider(
                            syncId: TrackerProviders.local.syncId,
                            itemType: null,
                            widgetRef: ref,
                          ).notifier,
                        );
                        on ? local.enable() : local.disable();
                      },
                    ),
                    _AutoTrackSwitchRow(entries: entries),
                  ],
                ),
                ShioriSettingsGroup(
                  children: [
                    ShioriSettingRow(
                      icon: Symbols.tune_rounded,
                      title: l10n.manage_trackers,
                      trailing: const Icon(Symbols.chevron_forward_rounded),
                      onTap: () => context.push('/manageTrackers'),
                    ),
                    if (entries.any(
                          (e) => e.syncId == TrackerProviders.anilist.syncId,
                        ) &&
                        entries.any(
                          (e) => e.syncId == TrackerProviders.mangaBaka.syncId,
                        ))
                      ShioriSettingRow(
                        icon: Symbols.sync_rounded,
                        title: 'AniList → MangaBaka 일괄 연동',
                        subtitle: '보관함의 AniList 연동 작품을 망가바카에도 함께 연동',
                        trailing: const Icon(Symbols.chevron_forward_rounded),
                        onTap: () =>
                            _showAniListToMangaBakaSyncDialog(context, ref),
                      ),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

Future<void> _showDialogLogin(BuildContext context, WidgetRef ref) async {
  final passwordController = TextEditingController();
  final emailController = TextEditingController();
  final emailFocusNode = FocusNode();
  final passwordFocusNode = FocusNode();
  bool canLogin = false;
  String errorMessage = "";
  bool isLoading = false;
  bool obscureText = true;
  final l10n = l10nLocalizations(context)!;
  void updateCanLogin() {
    canLogin =
        emailController.text.trim().isNotEmpty &&
        passwordController.text.isNotEmpty;
  }

  await showDialog(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) {
        void doLogin() async {
          setState(() {
            isLoading = true;
            errorMessage = "";
          });
          final email = emailController.text.trim();
          final password = passwordController.text;
          final res = await ref
              .read(
                kitsuProvider(
                  syncId: TrackerProviders.kitsu.syncId,
                  widgetRef: ref,
                ).notifier,
              )
              .login(email, password);
          if (!res.$1) {
            if (context.mounted) {
              setState(() {
                isLoading = false;
                errorMessage = res.$2;
              });
            }
          } else {
            TextInput.finishAutofillContext();
            if (context.mounted) {
              Navigator.pop(context);
            }
          }
        }

        return ShioriDialog(
          title: l10n.login_into("Kitsu"),
          content: AutofillGroup(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: ShioriSpace.s16,
              children: [
                TextField(
                  controller: emailController,
                  focusNode: emailFocusNode,
                  keyboardType: TextInputType.emailAddress,
                  textInputAction: TextInputAction.next,
                  autofillHints: const [
                    AutofillHints.email,
                    AutofillHints.username,
                  ],
                  autofocus: !isTv,
                  onChanged: (_) => setState(updateCanLogin),
                  onSubmitted: (_) => passwordFocusNode.requestFocus(),
                  decoration: InputDecoration(labelText: l10n.email_adress),
                ),
                TextField(
                  controller: passwordController,
                  focusNode: passwordFocusNode,
                  obscureText: obscureText,
                  onChanged: (_) => setState(updateCanLogin),
                  keyboardType: TextInputType.visiblePassword,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) {
                    if (canLogin && !isLoading) doLogin();
                  },
                  enableSuggestions: false,
                  autocorrect: false,
                  autofillHints: const [AutofillHints.password],
                  decoration: InputDecoration(
                    labelText: l10n.password,
                    errorText: errorMessage.isEmpty ? null : errorMessage,
                    errorMaxLines: 3,
                    suffixIcon: IconButton(
                      tooltip: obscureText
                          ? l10n.show_password
                          : l10n.hide_password,
                      onPressed: () =>
                          setState(() => obscureText = !obscureText),
                      icon: Icon(
                        obscureText
                            ? Symbols.visibility_rounded
                            : Symbols.visibility_off_rounded,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            ShioriButton.quiet(
              label: l10n.cancel,
              onPressed: () => Navigator.pop(context),
            ),
            if (isLoading)
              const Padding(
                padding: EdgeInsets.all(ShioriSpace.s8),
                child: ShioriLoading.inline(),
              )
            else
              ShioriButton(
                label: l10n.login,
                onPressed: canLogin ? doLogin : null,
              ),
          ],
        );
      },
    ),
  );
  emailController.dispose();
  passwordController.dispose();
  emailFocusNode.dispose();
  passwordFocusNode.dispose();
}

Future<void> _showMangaBakaLoginDialog(
  BuildContext context,
  WidgetRef ref,
) async {
  final tokenController = TextEditingController();
  bool canLogin = false;
  bool isLoading = false;
  bool obscureText = true;
  String errorMessage = '';
  final l10n = l10nLocalizations(context)!;

  await showDialog(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) {
        Future<void> doLogin() async {
          setState(() {
            isLoading = true;
            errorMessage = '';
          });
          final tracker = MangaBakaTracker(
            syncId: TrackerProviders.mangaBaka.syncId,
            itemType: null,
            widgetRef: ref,
          );
          final res = await tracker.login(tokenController.text);
          if (!res.$1) {
            if (context.mounted) {
              setState(() {
                isLoading = false;
                errorMessage = res.$2;
              });
            }
          } else if (context.mounted) {
            Navigator.pop(context);
          }
        }

        return ShioriDialog(
          title: l10n.login_into('MangaBaka'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: ShioriSpace.s12,
            children: [
              const Text(
                'mangabaka.org Settings → Personal Access Token',
              ),
              TextField(
                controller: tokenController,
                obscureText: obscureText,
                autofocus: !isTv,
                enableSuggestions: false,
                autocorrect: false,
                onChanged: (v) =>
                    setState(() => canLogin = v.trim().isNotEmpty),
                onSubmitted: (_) {
                  if (canLogin && !isLoading) doLogin();
                },
                decoration: InputDecoration(
                  labelText: 'Personal Access Token',
                  errorText: errorMessage.isEmpty ? null : errorMessage,
                  errorMaxLines: 3,
                  suffixIcon: IconButton(
                    tooltip: obscureText
                        ? l10n.show_password
                        : l10n.hide_password,
                    onPressed: () =>
                        setState(() => obscureText = !obscureText),
                    icon: Icon(
                      obscureText
                          ? Symbols.visibility_rounded
                          : Symbols.visibility_off_rounded,
                    ),
                  ),
                ),
              ),
            ],
          ),
          actions: [
            ShioriButton.quiet(
              label: l10n.cancel,
              onPressed: () => Navigator.pop(context),
            ),
            if (isLoading)
              const Padding(
                padding: EdgeInsets.all(ShioriSpace.s8),
                child: ShioriLoading.inline(),
              )
            else
              ShioriButton(
                label: l10n.login,
                onPressed: canLogin ? doLogin : null,
              ),
          ],
        );
      },
    ),
  );
  tokenController.dispose();
}

class _AutoTrackSwitchRow extends StatefulWidget {
  const _AutoTrackSwitchRow({required this.entries});
  final List<TrackPreference> entries;

  @override
  State<_AutoTrackSwitchRow> createState() => _AutoTrackSwitchRowState();
}

class _AutoTrackSwitchRowState extends State<_AutoTrackSwitchRow> {
  AutoTrackSettingsGlitch _settings = AutoTrackSettingsGlitch.defaults();
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    loadAutoTrackSettingsGlitch().then((value) {
      if (mounted) {
        setState(() {
          _settings = value;
          _loaded = true;
        });
      }
    });
  }

  void _update(AutoTrackSettingsGlitch next) {
    setState(() => _settings = next);
    saveAutoTrackSettingsGlitch(next);
  }

  Widget _buildGroup(
    String label,
    bool isAnime,
    Set<int> selectedIds,
    Set<int> loggedInIds,
  ) {
    final providers = autoTrackCandidatesForGlitch(isAnime: isAnime);
    return Padding(
      padding: const EdgeInsets.only(
        left: ShioriSpace.s16,
        right: ShioriSpace.s16,
        bottom: ShioriSpace.s8,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: Theme.of(context).textTheme.labelMedium,
          ),
          for (final provider in providers)
            CheckboxListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text(provider.name),
              subtitle: loggedInIds.contains(provider.syncId)
                  ? null
                  : const Text('로그인 필요'),
              value: selectedIds.contains(provider.syncId),
              onChanged: (checked) {
                final nextIds = {...selectedIds};
                if (checked == true) {
                  nextIds.add(provider.syncId);
                } else {
                  nextIds.remove(provider.syncId);
                }
                _update(
                  isAnime
                      ? _settings.copyWith(animeSyncIds: nextIds)
                      : _settings.copyWith(mangaSyncIds: nextIds),
                );
              },
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final loggedInIds = {
      for (final e in widget.entries)
        if (e.syncId != null) e.syncId!,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ShioriSwitchRow(
          title: '보관함 추가 시 자동 트래킹 연동',
          subtitle: '체크한 로그인 트래커에 자동 등록 (3화 이하 예정 / 초과 읽는중·보는중)',
          value: _settings.enabled,
          onChanged: _loaded
              ? (on) => _update(_settings.copyWith(enabled: on))
              : null,
        ),
        if (_loaded && _settings.enabled) ...[
          _buildGroup(
            '만화 / 소설',
            false,
            _settings.mangaSyncIds,
            loggedInIds,
          ),
          _buildGroup(
            '애니',
            true,
            _settings.animeSyncIds,
            loggedInIds,
          ),
        ],
      ],
    );
  }
}

Future<void> _showAniListToMangaBakaSyncDialog(
  BuildContext context,
  WidgetRef ref,
) async {
  final anilistTracks = [
    ...trackRepository.getBySyncIdAndItemType(
      TrackerProviders.anilist.syncId,
      ItemType.manga,
    ),
    ...trackRepository.getBySyncIdAndItemType(
      TrackerProviders.anilist.syncId,
      ItemType.novel,
    ),
  ].where((t) => t.mangaId != null).toList();

  final existingKeys = {
    for (final t in [
      ...trackRepository.getBySyncIdAndItemType(
        TrackerProviders.mangaBaka.syncId,
        ItemType.manga,
      ),
      ...trackRepository.getBySyncIdAndItemType(
        TrackerProviders.mangaBaka.syncId,
        ItemType.novel,
      ),
    ])
      if (t.mangaId != null) '${t.itemType.index}:${t.mangaId}',
  };

  final seenPending = <String>{};
  final pending = [
    for (final t in anilistTracks)
      if (!existingKeys.contains('${t.itemType.index}:${t.mangaId}') &&
          seenPending.add('${t.itemType.index}:${t.mangaId}'))
        t,
  ];
  final alreadyLinked = existingKeys
      .where(
        (k) => anilistTracks.any((t) => '${t.itemType.index}:${t.mangaId}' == k),
      )
      .length;

  if (pending.isEmpty) {
    await showDialog(
      context: context,
      builder: (context) => ShioriDialog(
        title: 'AniList → MangaBaka 일괄 연동',
        content: Text(
          anilistTracks.isEmpty
              ? '연동된 AniList 만화/소설 작품이 없습니다.'
              : '모든 AniList 작품(${alreadyLinked}개)이 이미 망가바카에 연동되어 있습니다.',
        ),
        actions: [
          ShioriButton(
            label: '확인',
            onPressed: () => Navigator.pop(context),
          ),
        ],
      ),
    );
    return;
  }

  var started = false;
  var cancelled = false;
  var done = false;
  var processed = 0;
  var linked = 0;
  var currentTitle = '';
  final unmatched = <String>[];

  await showDialog(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) => StatefulBuilder(
      builder: (dialogContext, setState) {
        Future<void> run() async {
          final tracker = MangaBakaTracker(
            syncId: TrackerProviders.mangaBaka.syncId,
            itemType: ItemType.manga,
            widgetRef: ref,
          );
          for (final ani in pending) {
            if (cancelled) break;
            final title = (ani.title ?? '').trim();
            if (dialogContext.mounted) {
              setState(() => currentTitle = title.isEmpty ? 'ID ${ani.mediaId}' : title);
            }
            try {
              final matched = await tracker.findSeriesByAniList(
                anilistId: ani.mediaId,
                title: title,
              );
              if (matched == null || matched.mediaId == null) {
                unmatched.add(title.isEmpty ? 'ID ${ani.mediaId}' : title);
              } else {
                final candidate = Track(
                  mangaId: ani.mangaId,
                  syncId: TrackerProviders.mangaBaka.syncId,
                  mediaId: matched.mediaId,
                  itemType: ani.itemType,
                  title: matched.title ?? title,
                  trackingUrl: matched.trackingUrl,
                  totalChapter: (matched.totalChapter ?? 0) > 0
                      ? matched.totalChapter
                      : (ani.totalChapter ?? 0),
                  status: ani.status,
                  lastChapterRead: ani.lastChapterRead ?? 0,
                  score: ani.score ?? 0,
                  startedReadingDate: ani.startedReadingDate ?? 0,
                  finishedReadingDate: ani.finishedReadingDate ?? 0,
                );
                final remote = await tracker.findLibItem(
                  Track(
                    mangaId: ani.mangaId,
                    syncId: TrackerProviders.mangaBaka.syncId,
                    mediaId: matched.mediaId,
                    itemType: ani.itemType,
                    title: matched.title ?? title,
                    status: ani.status,
                  ),
                  true,
                );
                var needsRemoteUpdate = remote == null;
                if (remote != null) {
                  candidate.libraryId = remote.libraryId;
                  if ((remote.lastChapterRead ?? 0) >
                      (candidate.lastChapterRead ?? 0)) {
                    candidate.lastChapterRead = remote.lastChapterRead;
                  } else if ((candidate.lastChapterRead ?? 0) >
                      (remote.lastChapterRead ?? 0)) {
                    needsRemoteUpdate = true;
                  }
                  if ((remote.score ?? 0) > 0 && (candidate.score ?? 0) == 0) {
                    candidate.score = remote.score;
                  } else if ((candidate.score ?? 0) > 0 &&
                      (remote.score ?? 0) == 0) {
                    needsRemoteUpdate = true;
                  }
                  if ((remote.startedReadingDate ?? 0) > 0 &&
                      (candidate.startedReadingDate ?? 0) == 0) {
                    candidate.startedReadingDate = remote.startedReadingDate;
                  }
                  if ((remote.finishedReadingDate ?? 0) > 0 &&
                      (candidate.finishedReadingDate ?? 0) == 0) {
                    candidate.finishedReadingDate = remote.finishedReadingDate;
                  }
                  if (candidate.status != remote.status &&
                      remote.status != TrackStatus.completed) {
                    needsRemoteUpdate = true;
                  }
                }
                final saved = needsRemoteUpdate
                    ? await tracker.update(candidate, true)
                    : candidate;
                await trackRepository.save(saved);
                linked++;
              }
            } catch (_) {
              unmatched.add(title.isEmpty ? 'ID ${ani.mediaId}' : title);
            }
            processed++;
            if (dialogContext.mounted) {
              setState(() {});
            }
          }
          if (dialogContext.mounted) {
            setState(() => done = true);
          }
        }

        if (!started) {
          started = true;
          Future.microtask(run);
        }

        if (!done) {
          return ShioriDialog(
            title: 'AniList → MangaBaka 연동 중',
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: ShioriSpace.s12,
              children: [
                Text('$processed / ${pending.length} 처리 중 (연동: $linked)'),
                if (currentTitle.isNotEmpty)
                  Text(
                    currentTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                const LinearProgressIndicator(),
              ],
            ),
            actions: [
              ShioriButton.quiet(
                label: cancelled ? '중단 중...' : '중단',
                onPressed: cancelled
                    ? null
                    : () => setState(() => cancelled = true),
              ),
            ],
          );
        }

        final preview = unmatched.take(10).join('\n');
        final extra = unmatched.length > 10
            ? '\n...외 ${unmatched.length - 10}개'
            : '';
        return ShioriDialog(
          title: 'AniList → MangaBaka 연동 결과',
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: ShioriSpace.s8,
            children: [
              Text('새로 연동: ${linked}개'),
              Text('이미 연동됨: ${alreadyLinked}개'),
              Text('미매칭/실패: ${unmatched.length}개'),
              if (unmatched.isNotEmpty) ...[
                const SizedBox(height: ShioriSpace.s4),
                Text(
                  '$preview$extra',
                  style: Theme.of(dialogContext).textTheme.bodySmall,
                ),
              ],
            ],
          ),
          actions: [
            ShioriButton(
              label: '확인',
              onPressed: () => Navigator.pop(dialogContext),
            ),
          ],
        );
      },
    ),
  );
}
