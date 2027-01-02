import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/services/auto_track_glitch.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/track.dart';
import 'package:mangayomi/models/track_preference.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/providers/track_state_providers.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:mangayomi/repositories/track_repository.dart';
import 'package:mangayomi/services/trackers/mangabaka.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

Future<void> showMangaBakaLoginDialogGlitch(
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
                'mangabaka.org 설정 → 개인 액세스 토큰(PAT)',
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

class AutoTrackSwitchRowGlitch extends StatefulWidget {
  const AutoTrackSwitchRowGlitch({super.key, required this.entries});
  final List<TrackPreference> entries;

  @override
  State<AutoTrackSwitchRowGlitch> createState() =>
      _AutoTrackSwitchRowGlitchState();
}

class _AutoTrackSwitchRowGlitchState extends State<AutoTrackSwitchRowGlitch> {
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
    unawaited(saveAutoTrackSettingsGlitch(next));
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

bool _trackerSupportsType(TrackerProviders provider, ItemType type) {
  if (provider == TrackerProviders.mangaBaka) {
    return type != ItemType.anime;
  }
  if (provider == TrackerProviders.simkl ||
      provider == TrackerProviders.trakt) {
    return type == ItemType.anime;
  }
  return true;
}

Future<void> showTrackerMigrateDialogGlitch(
  BuildContext context,
  WidgetRef ref,
  List<TrackPreference> entries,
) async {
  final loggedInIds = {
    for (final e in entries)
      if (e.syncId != null && e.syncId != TrackerProviders.local.syncId)
        e.syncId!,
  };
  final sourceOptions = [
    for (final p in TrackerProviders.values)
      if (p != TrackerProviders.local &&
          trackRepository.countBySyncId(p.syncId) > 0)
        p,
  ];
  final targetOptions = [
    for (final p in TrackerProviders.values)
      if (p != TrackerProviders.local && loggedInIds.contains(p.syncId)) p,
  ];

  if (sourceOptions.isEmpty || targetOptions.isEmpty) {
    await showDialog(
      context: context,
      builder: (context) => ShioriDialog(
        title: '트래커 일괄 연동 (A → B)',
        content: Text(
          sourceOptions.isEmpty
              ? '로컬에 연동된 트래커 작품이 없습니다.'
              : '대상으로 선택할 로그인된 트래커가 없습니다.',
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

  TrackerProviders source = sourceOptions.first;
  TrackerProviders target = targetOptions.firstWhere(
    (p) => p != source,
    orElse: () => targetOptions.first,
  );
  var moveMode = false;

  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => StatefulBuilder(
      builder: (dialogContext, setState) {
        final canStart = source != target;
        return ShioriDialog(
          title: '트래커 일괄 연동 (A → B)',
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: ShioriSpace.s12,
            children: [
              DropdownButtonFormField<TrackerProviders>(
                initialValue: source,
                decoration: const InputDecoration(labelText: '원본 트래커 (A)'),
                items: [
                  for (final p in sourceOptions)
                    DropdownMenuItem(value: p, child: Text(p.name)),
                ],
                onChanged: (v) {
                  if (v == null) return;
                  setState(() {
                    source = v;
                    if (target == source) {
                      target = targetOptions.firstWhere(
                        (p) => p != source,
                        orElse: () => target,
                      );
                    }
                  });
                },
              ),
              DropdownButtonFormField<TrackerProviders>(
                initialValue: target,
                decoration: const InputDecoration(labelText: '대상 트래커 (B)'),
                items: [
                  for (final p in targetOptions)
                    DropdownMenuItem(value: p, child: Text(p.name)),
                ],
                onChanged: (v) {
                  if (v == null) return;
                  setState(() => target = v);
                },
              ),
              CheckboxListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: const Text('이동 모드 (성공 시 A 로컬 연결 제거)'),
                subtitle: const Text('해제 시 동시 연동(복사) — 원격 A 기록은 유지됩니다'),
                value: moveMode,
                onChanged: (v) => setState(() => moveMode = v ?? false),
              ),
            ],
          ),
          actions: [
            ShioriButton.quiet(
              label: '취소',
              onPressed: () => Navigator.pop(dialogContext, false),
            ),
            ShioriButton(
              label: '시작',
              onPressed: canStart
                  ? () => Navigator.pop(dialogContext, true)
                  : null,
            ),
          ],
        );
      },
    ),
  );

  if (confirmed != true || !context.mounted) return;

  final sourceTracks = [
    for (final type in ItemType.values)
      if (_trackerSupportsType(target, type))
        ...trackRepository.getBySyncIdAndItemType(source.syncId, type),
  ].where((t) => t.mangaId != null).toList();

  final existingKeys = {
    for (final type in ItemType.values)
      if (_trackerSupportsType(target, type))
        for (final t in trackRepository.getBySyncIdAndItemType(
          target.syncId,
          type,
        ))
          if (t.mangaId != null) '${t.itemType.index}:${t.mangaId}',
  };

  final seenPending = <String>{};
  final pending = [
    for (final t in sourceTracks)
      if (!existingKeys.contains('${t.itemType.index}:${t.mangaId}') &&
          seenPending.add('${t.itemType.index}:${t.mangaId}'))
        t,
  ];
  final sourceKeys = {
    for (final t in sourceTracks) '${t.itemType.index}:${t.mangaId}',
  };
  final alreadyLinked = existingKeys.where(sourceKeys.contains).length;

  if (pending.isEmpty) {
    await showDialog(
      context: context,
      builder: (context) => ShioriDialog(
        title: '${source.name} → ${target.name} 연동',
        content: Text(
          sourceTracks.isEmpty
              ? '${source.name}에서 ${target.name}(으)로 옮길 호환 작품이 없습니다.'
              : '모든 호환 작품($alreadyLinked개)이 이미 ${target.name}에 연동되어 있습니다.',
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

  final appRef = ref.read(trackerSyncProvider.notifier).appRef;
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
          for (final src in pending) {
            if (cancelled) break;
            final title = (src.title ?? '').trim();
            final isManga = src.itemType != ItemType.anime;
            if (dialogContext.mounted) {
              setState(
                () => currentTitle = title.isEmpty ? 'ID ${src.mediaId}' : title,
              );
            }
            try {
              final tracker = buildTrackerForGlitch(
                target.syncId,
                src.itemType,
                appRef,
              );
              if (tracker == null) {
                unmatched.add(title.isEmpty ? 'ID ${src.mediaId}' : title);
                processed++;
                if (dialogContext.mounted) setState(() {});
                continue;
              }

              final res = await resolveTrackerMatchGlitch(
                tracker: tracker,
                targetSyncId: target.syncId,
                title: title,
                itemType: src.itemType,
                isManga: isManga,
                appRef: appRef,
                sourceSyncId: source.syncId,
                sourceMediaId: src.mediaId,
                sourceTrackingUrl: src.trackingUrl,
              );
              final matched = res.matched;

              if (matched == null || matched.mediaId == null) {
                unmatched.add(
                  '${title.isEmpty ? 'ID ${src.mediaId}' : title} (미매칭)',
                );
              } else {
                final candidate = Track(
                  mangaId: src.mangaId,
                  syncId: target.syncId,
                  mediaId: matched.mediaId,
                  itemType: src.itemType,
                  title: matched.title ?? title,
                  trackingUrl: matched.trackingUrl,
                  totalChapter: (matched.totalChapter ?? 0) > 0
                      ? matched.totalChapter
                      : (src.totalChapter ?? 0),
                  status: src.status,
                  lastChapterRead: src.lastChapterRead ?? 0,
                  score: src.score ?? 0,
                  startedReadingDate: src.startedReadingDate ?? 0,
                  finishedReadingDate: src.finishedReadingDate ?? 0,
                );
                await syncTrackWithRemoteGlitch(
                  tracker: tracker,
                  candidate: candidate,
                  isManga: isManga,
                );
                if (moveMode && src.id != null) {
                  await trackRepository.delete(src);
                }
                linked++;
              }
            } catch (e) {
              unmatched.add(
                '${title.isEmpty ? 'ID ${src.mediaId}' : title} ($e)',
              );
            }
            processed++;
            if (dialogContext.mounted) {
              setState(() {});
            }
            if (!cancelled && processed < pending.length) {
              await Future<void>.delayed(const Duration(milliseconds: 250));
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
          return PopScope(
            canPop: false,
            onPopInvokedWithResult: (didPop, _) {
              if (!didPop && !cancelled) {
                setState(() => cancelled = true);
              }
            },
            child: ShioriDialog(
              title: '${source.name} → ${target.name} 연동 중',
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
            ),
          );
        }

        final preview = unmatched.take(10).join('\n');
        final extra = unmatched.length > 10
            ? '\n...외 ${unmatched.length - 10}개'
            : '';
        return ShioriDialog(
          title: '${source.name} → ${target.name} 연동 결과',
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: ShioriSpace.s8,
            children: [
              Text('새로 연동: $linked개'),
              Text('이미 연동됨: $alreadyLinked개'),
              Text('미매칭/실패: ${unmatched.length}개'),
              if (unmatched.isNotEmpty) ...[
                const SizedBox(height: ShioriSpace.s4),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 180),
                  child: SingleChildScrollView(
                    child: Text(
                      '$preview$extra',
                      style: Theme.of(dialogContext).textTheme.bodySmall,
                    ),
                  ),
                ),
              ],
            ],
          ),
          actions: [
            if (unmatched.isNotEmpty)
              ShioriButton.quiet(
                label: '실패 목록 복사',
                onPressed: () {
                  unawaited(
                    Clipboard.setData(
                      ClipboardData(text: unmatched.join('\n')),
                    ),
                  );
                },
              ),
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

Future<void> showBatchAutoTrackDialogGlitch(
  BuildContext context,
  WidgetRef ref,
  List<TrackPreference> entries,
) async {
  final loggedInIds = {
    for (final e in entries)
      if (e.syncId != null && e.syncId != TrackerProviders.local.syncId)
        e.syncId!,
  };
  if (loggedInIds.isEmpty) {
    await showDialog(
      context: context,
      builder: (context) => ShioriDialog(
        title: '미연동 작품 일괄 자동 연결',
        content: const Text('로그인된 외부 트래커가 없습니다.'),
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

  final savedSettings = await loadAutoTrackSettingsGlitch();
  if (!context.mounted) return;

  final mangaCandidates = autoTrackCandidatesForGlitch(isAnime: false);
  final animeCandidates = autoTrackCandidatesForGlitch(isAnime: true);
  final selectedMangaIds = savedSettings.mangaSyncIds
      .where(loggedInIds.contains)
      .toSet();
  final selectedAnimeIds = savedSettings.animeSyncIds
      .where(loggedInIds.contains)
      .toSet();
  var includePartiallyLinked = false;

  final favorites = mangaRepository.getFavorites();
  final existingSyncIdsByKey = <String, Set<int>>{};
  for (final t in trackRepository.getAll()) {
    final mangaId = t.mangaId;
    final syncId = t.syncId;
    if (mangaId == null || syncId == null) continue;
    existingSyncIdsByKey
        .putIfAbsent(trackKeyGlitch(t.itemType, mangaId), () => <int>{})
        .add(syncId);
  }

  List<Manga> computeTargets() => selectUntrackedMangasGlitch(
    favorites: favorites,
    existingSyncIdsByKey: existingSyncIdsByKey,
    mangaSyncIds: selectedMangaIds,
    animeSyncIds: selectedAnimeIds,
    includePartiallyLinked: includePartiallyLinked,
  );

  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => StatefulBuilder(
      builder: (dialogContext, setState) {
        final targets = computeTargets();
        final animeCount = targets
            .where((m) => m.itemType == ItemType.anime)
            .length;
        final mangaCount = targets.length - animeCount;

        Widget buildGroup(
          String label,
          List<TrackerProviders> providers,
          Set<int> selectedIds,
        ) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: Theme.of(dialogContext).textTheme.labelMedium,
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
                  onChanged: loggedInIds.contains(provider.syncId)
                      ? (checked) {
                          setState(() {
                            if (checked == true) {
                              selectedIds.add(provider.syncId);
                            } else {
                              selectedIds.remove(provider.syncId);
                            }
                          });
                        }
                      : null,
                ),
            ],
          );
        }

        return ShioriDialog(
          title: '미연동 작품 일괄 자동 연결',
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 420),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: ShioriSpace.s8,
                children: [
                  buildGroup('만화 / 소설', mangaCandidates, selectedMangaIds),
                  buildGroup('애니', animeCandidates, selectedAnimeIds),
                  CheckboxListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: const Text('일부만 연동된 작품도 누락된 트래커에 추가 연결'),
                    subtitle: const Text('해제 시 외부 트래커가 하나도 없는 작품만 대상'),
                    value: includePartiallyLinked,
                    onChanged: (v) =>
                        setState(() => includePartiallyLinked = v ?? false),
                  ),
                  Text(
                    '대상 작품: 만화/소설 $mangaCount개, 애니 $animeCount개 (총 ${targets.length}개)',
                    style: Theme.of(dialogContext).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ),
          actions: [
            ShioriButton.quiet(
              label: '취소',
              onPressed: () => Navigator.pop(dialogContext, false),
            ),
            ShioriButton(
              label: '시작',
              onPressed: targets.isNotEmpty
                  ? () => Navigator.pop(dialogContext, true)
                  : null,
            ),
          ],
        );
      },
    ),
  );

  if (confirmed != true || !context.mounted) return;

  final targets = computeTargets()
    ..sort(
      (a, b) => (a.name ?? '').toLowerCase().compareTo(
        (b.name ?? '').toLowerCase(),
      ),
    );
  if (targets.isEmpty) return;

  final appRef = ref.read(trackerSyncProvider.notifier).appRef;
  var started = false;
  var cancelled = false;
  var done = false;
  var processed = 0;
  var fullSuccess = 0;
  var partialSuccess = 0;
  var totalLinked = 0;
  var currentTitle = '';
  final failedItems = <String>[];

  await showDialog(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) => StatefulBuilder(
      builder: (dialogContext, setState) {
        Future<void> run() async {
          for (final manga in targets) {
            if (cancelled) break;
            final title = (manga.name ?? '').trim();
            if (dialogContext.mounted) {
              setState(() => currentTitle = title);
            }
            final selectedIds = manga.itemType == ItemType.anime
                ? selectedAnimeIds
                : selectedMangaIds;
            final readCount = countReadChaptersGlitch(manga);
            final res = await autoTrackMangaGlitch(
              manga: manga,
              selectedSyncIds: selectedIds,
              readCount: readCount,
              appRef: appRef,
            );
            totalLinked += res.linked;
            if (!res.skipped) {
              if (res.failed.isEmpty && res.linked > 0) {
                fullSuccess++;
              } else if (res.failed.isNotEmpty && res.linked > 0) {
                partialSuccess++;
                failedItems.add('$title (${res.failed.join(', ')})');
              } else if (res.failed.isNotEmpty) {
                failedItems.add('$title (${res.failed.join(', ')})');
              }
            }
            processed++;
            if (dialogContext.mounted) {
              setState(() {});
            }
            if (!cancelled && processed < targets.length) {
              await Future<void>.delayed(const Duration(milliseconds: 250));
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
          return PopScope(
            canPop: false,
            onPopInvokedWithResult: (didPop, _) {
              if (!didPop && !cancelled) {
                setState(() => cancelled = true);
              }
            },
            child: ShioriDialog(
              title: '미연동 작품 일괄 자동 연결 중',
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: ShioriSpace.s12,
                children: [
                  Text('$processed / ${targets.length} 처리 중 (연결: $totalLinked건)'),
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
            ),
          );
        }

        final preview = failedItems.take(10).join('\n');
        final extra = failedItems.length > 10
            ? '\n...외 ${failedItems.length - 10}개'
            : '';
        return ShioriDialog(
          title: '미연동 작품 일괄 자동 연결 결과',
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: ShioriSpace.s8,
            children: [
              Text('새로 연결된 트래커: $totalLinked건'),
              Text('전체 연결 성공: $fullSuccess개'),
              if (partialSuccess > 0) Text('일부 연결 성공: $partialSuccess개'),
              Text('미매칭/실패: ${failedItems.length}개'),
              if (failedItems.isNotEmpty) ...[
                const SizedBox(height: ShioriSpace.s4),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 180),
                  child: SingleChildScrollView(
                    child: Text(
                      '$preview$extra',
                      style: Theme.of(dialogContext).textTheme.bodySmall,
                    ),
                  ),
                ),
              ],
            ],
          ),
          actions: [
            if (failedItems.isNotEmpty)
              ShioriButton.quiet(
                label: '실패 목록 복사',
                onPressed: () {
                  unawaited(
                    Clipboard.setData(
                      ClipboardData(text: failedItems.join('\n')),
                    ),
                  );
                },
              ),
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
