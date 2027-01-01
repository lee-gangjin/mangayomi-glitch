// ignore_for_file: invalid_use_of_protected_member

part of 'runtime_glitch.dart';

extension _LiveSyncSettingsRuntimeGlitch on LiveSyncRuntimeGlitch {
  void _listenSettings() {
    titleReaderSettingsChangedGlitch.addListener(_settingsChanged);
    ref.onDispose(
      () => titleReaderSettingsChangedGlitch.removeListener(_settingsChanged),
    );
    ref.listen(sniFragmentConfigProvider, (_, _) => _settingsChanged());
    ref.listen(browseLayoutProviderGlitch, (_, _) => _settingsChanged());
    ref.listen(
      hideChapterNumberNoticeProviderGlitch,
      (_, _) => _settingsChanged(),
    );
    ref.listen(hideDetailDiscoveryGlitchProvider, (_, _) => _settingsChanged());
    ref.listen(libraryUpdateConfigGlitchProvider, (_, _) => _settingsChanged());
    ref.listen(readerKeysConfigGlitchProvider, (_, _) => _settingsChanged());
    for (final setting in liveSyncClientSettingsGlitch.values) {
      ref.listen(setting.provider, (_, _) => _settingsChanged());
    }
    ref.listen(pageTranslateProviderGlitch, (_, _) => _settingsChanged());
    ref.listen(aiApiProviderGlitch, (_, _) => _settingsChanged());
    ref.listen(liveSyncSettingsProviderGlitch, (_, _) => _settingsChanged());
    for (final provider in liveSyncGlitchOptionProvidersGlitch()) {
      ref.listen(provider, (_, _) => _settingsChanged());
    }
    void secretChanged() {
      if (E2eeVaultGlitch.enabledFor(journal?.scope)) {
        wake();
      } else {
        _settingsChanged();
      }
    }

    E2eeSecretsGlitch.changed.addListener(secretChanged);
    ref.onDispose(
      () => E2eeSecretsGlitch.changed.removeListener(secretChanged),
    );
    _settingsReady =
        Future.wait([
          liveSyncGlitchOptionsReadyGlitch(ref),
          E2eeSecretsGlitch.load().then<void>(
            (_) {},
            onError: (Object e, StackTrace st) =>
                recordError(e, stack: st, source: 'live_sync e2ee load'),
          ),
          ref
              .read(browseLayoutProviderGlitch.future)
              .then<void>((_) {}, onError: (Object _) {}),
          ref
              .read(hideChapterNumberNoticeProviderGlitch.future)
              .then<void>((_) {}, onError: (Object _, StackTrace _) {}),
          ref.read(sniFragmentConfigProvider.notifier).ready,
          ref
              .read(hideDetailDiscoveryGlitchProvider.future)
              .then<void>((_) {}, onError: (Object _, StackTrace _) {}),
          ref.read(libraryUpdateConfigGlitchProvider.notifier).ready,
          ref.read(readerKeysConfigGlitchProvider.notifier).ready,
          for (final setting in liveSyncClientSettingsGlitch.values)
            setting
                .ready(ref)
                .then<void>((_) {}, onError: (Object _, StackTrace _) {}),
          for (final required in [
            ref.read(pageTranslateProviderGlitch.future),
            ref.read(aiApiProviderGlitch.future),
            ref.read(liveSyncSettingsProviderGlitch.future),
          ])
            required.then<void>((_) {}, onError: (Object _) {}),
        ]).then((_) {
          _settingsLoaded = true;
          if (ref.mounted && _settingsFailed) {
            _status(error: 'settings_unavailable');
          }
        });
  }

  bool get _settingsFailed =>
      ref.read(pageTranslateProviderGlitch).hasError ||
      ref.read(liveSyncSettingsProviderGlitch).hasError;

  LiveSyncSettingsGlitch _settingsValue() {
    final selected =
        ref.read(liveSyncSettingsProviderGlitch).value ?? <String>{};
    final extensions =
        account.supportsSettings2 &&
            selected.contains('installed_extensions') &&
            journal != null &&
            _hasCollection(SourceSchema.name)
        ? extensionSnapshotGlitch(journal!)
        : null;
    final deferred = journal?.getSync('control', 'extension_preferences');
    final waiting = deferred == null
        ? <String, dynamic>{}
        : liveSyncMapGlitch(jsonDecode(deferred.data));
    final network = ref.read(sniFragmentConfigProvider);
    final known = liveSyncMapGlitch(switch (journal?.getSync(
      'local',
      'settings/glitch',
    )) {
      final row? => jsonDecode(row.data)['value'],
      null => null,
    });
    final previous = expandSettingEntriesGlitch(known);
    final before = account.supportsSettingEntries
        ? previous
        : const <String, dynamic>{};
    final page = ref.read(pageTranslateProviderGlitch).value;
    final ai = ref.read(aiApiProviderGlitch).value;
    final values = <String, dynamic>{
      if (account.supportsBrowsePins &&
          journal != null &&
          _hasCollection(SourceSchema.name))
        ...liveSyncBrowsePinsGlitch(journal!.db, before),
      if (account.supportsExtensionPreferences &&
          selected.contains('extension_preferences') &&
          journal != null &&
          _hasCollection(SourcePreferenceSchema.name))
        ...liveSyncExtensionPreferencesGlitch(journal!.db),
      'sni_fragmentation': network.enabled,
      'ignore_certificate_errors': network.ignoreCertificateErrors,
      if (account.supportsBrowseLayout)
        'browse.layout': liveSyncBrowseLayoutGlitch(
          ref.read(browseLayoutProviderGlitch).value,
        ),
      'client.browse_swap_popular_latest': ref
          .read(browseLayoutProviderGlitch)
          .value?[swapPopularLatestKeyGlitch],
      'client.hide_chapter_number_notice': ref
          .read(hideChapterNumberNoticeProviderGlitch)
          .value,
      'client.library_update_hide_toast': ref
          .read(libraryUpdateConfigGlitchProvider)
          .hideToast,
      'client.library_update_refresh_on_open': ref
          .read(libraryUpdateConfigGlitchProvider)
          .refreshOnOpen,
      for (final entry in liveSyncClientSettingsGlitch.entries)
        if (entry.value.read(ref) case final value?
            when !liveSyncClientSettingNewGlitch(
              entry.key,
              value,
              known,
              liveSyncSettingGroupGlitch,
            ))
          entry.key: value,
      'client.novel_tts_auto_next': ref
          .read(novelDefaultsGlitchProvider)
          .ttsAutoNext,
      'client.novel_tts_next_delay_seconds': ref
          .read(novelDefaultsGlitchProvider)
          .ttsNextDelaySeconds,
      'client.novel_paragraph_spacing': ref
          .read(novelDefaultsGlitchProvider)
          .paragraphSpacing,
      if (page != null) ...{
        'client.page_translate_translator': page.translator == 'gemini'
            ? PageTranslateSettingGlitch.translatorPlatform
            : page.translator,
        if (page.translator == 'gemini' ||
            known.containsKey('client.page_translate_gemini'))
          'client.page_translate_gemini': page.translator == 'gemini',
        'client.page_translate_options': {
          'compatible': page.compatible,
          'consistencySummary': page.consistencySummary,
        },
      },
      if (ai != null) ...{
        'client.ai_api':
            ai
                .copyWith(
                  compatibleUrl: '',
                  models: {...ai.models}..remove('gemini'),
                )
                .toJson()
              ..remove('anime_instructions'),
        if (ai.animeInstructions != null)
          'client.anime_instructions': ai.animeInstructions,
        if (ai.models.containsKey('gemini') ||
            known.containsKey('client.gemini_model'))
          'client.gemini_model': ai.models['gemini'] ?? '',
      },
      if (account.supportsDetailVisibility)
        'hide_recommendations_and_related': ref
            .read(hideDetailDiscoveryGlitchProvider)
            .value,
      if (account.supportsLibraryUpdate)
        'library_update': ref.read(libraryUpdateConfigGlitchProvider).toJson(),
      if (account.supportsReaderKeys)
        'reader_keys': ref.read(readerKeysConfigGlitchProvider).toJson(),
      if (account.supportsSettings2) ...liveSyncGlitchOptionsGlitch(ref),
      if (extensions != null)
        'installed_extensions': extensions.keys.toList()..sort(),
      if (extensions != null && account.supportsExtensionVersions)
        'installed_extension_versions': {
          for (final e in extensions.entries)
            if (e.value.isNotEmpty) e.key: e.value,
        },
      if (account.supportsPageTranslate && page != null)
        'page_translate': page.toJson(),
      if (account.supportsSettingsGroups)
        ...liveSyncAppSettingsGlitch(
          journal?.db.settings.getSync(227) ?? Settings(),
          before: previous,
        ),
    };
    if (account.supportsTitleReaderSettings) {
      for (final entry in _titleSettings.entries) {
        if (liveSyncLocalSettingGlitch(entry.key)) continue;
        values[entry.key] = entry.value;
        if (!entry.key.startsWith('client.title_translate.')) continue;
        final flag = entry.key.replaceFirst('title_translate', 'title_gemini');
        final options = entry.value['value'];
        final gemini = options?['translator'] == 'gemini';
        if (gemini || known.containsKey(flag)) values[flag] = gemini;
        if (gemini) {
          values[entry.key] = {
            ...entry.value as Map,
            'value': {
              ...options as Map,
              'translator': PageTranslateSettingGlitch.translatorPlatform,
            },
          };
        }
      }
    }
    _repositoriesBlocked =
        selected.contains('browse_settings') &&
        !filterRepositorySettingsGlitch(
          values,
          supportsPages: account.supportsClientSettings,
        );
    if (!selected.contains('browse_settings')) _invalidRemoteRepos = false;
    if (_invalidRemoteRepos) {
      values.removeWhere((key, _) => repoSettingGlitch(key));
    }
    final sent = {
      for (final entry in values.entries)
        if ((!liveSyncExtendedSettingGroupsGlitch.contains(
                  liveSyncSettingGroupGlitch(entry.key),
                ) ||
                account.supportsExtendedSettings) &&
            (!liveSyncSettings2KeyGlitch(entry.key) ||
                account.supportsSettings2) &&
            (entry.key != 'extension_upscale' ||
                account.supportsExtensionUpscale) &&
            (entry.key != 'reader.readerNavigationLayout' ||
                entry.value != 6 ||
                account.supportsReaderBothEdges) &&
            (entry.key != 'extension_reading' ||
                account.supportsExtensionReading) &&
            (!entry.key.startsWith('client.') ||
                account.supportsClientSettings) &&
            selected.contains(liveSyncSettingGroupGlitch(entry.key)) &&
            !waiting.containsKey(entry.key) &&
            validLiveSyncSettingGlitch(entry.key, entry.value))
          entry.key: entry.value,
    };
    return LiveSyncSettingsGlitch(
      account.supportsSettingEntries
          ? splitSettingEntriesGlitch(sent, before)
          : sent,
    );
  }

  void _settingsChanged() {
    _settingsDirty = true;
    if (_pumping) return;
    if (_settingsLoaded && !_applyingSettings) {
      unawaited(
        _captureSettings().catchError((Object _) {
          _status(error: 'settings_unavailable');
        }),
      );
    }
  }

  bool _serverSettingsWaiting(LiveSyncJournalGlitch j) =>
      j.getSync('local', 'settings/glitch') == null &&
      (j.getSync('control', 'glitch_settings') != null ||
          j.records
              .where()
              .scopeKindEqualTo(j.scope, 'apply')
              .filter()
              .dataContains('"settings"')
              .findAllSync()
              .any((row) {
                final entity = liveSyncMapGlitch(
                  liveSyncMapGlitch(jsonDecode(row.data))['entity'],
                );
                return entity['kind'] == 'settings' &&
                    entity['url'] == 'glitch';
              }));

  Future<void> _captureSettings({bool afterPull = false}) async {
    if (afterPull && account.supportsSettingsGroups && !_settingsLoaded) {
      await _settingsReady;
    }
    if (!_settingsLoaded || _applyingSettings || readingSessionActiveGlitch) {
      return;
    }
    final j = journal;
    if (j == null ||
        j.getSync('control', 'initialized') == null ||
        j.getSync('control', 'library_replacement_pending') != null ||
        j.getSync('control', 'library_replace_commit') != null) {
      return;
    }
    final first =
        account.supportsSettingsGroups &&
        ref
                .read(liveSyncSettingsProviderGlitch)
                .value
                ?.contains('browse_settings') ==
            true &&
        j.getSync('control', 'repositories_migrated') == null;
    if (first &&
        (!afterPull || j.getSync('control', 'glitch_settings') != null)) {
      return;
    }
    _settingsDirty = false;
    var captured = false;
    try {
      if (account.supportsTitleReaderSettings) {
        final titles = await readTitleSettingsGlitch(
          j,
          groups: ref.read(liveSyncSettingsProviderGlitch).requireValue,
        );
        if (!identical(j, journal)) return;
        _titleSettings = titles;
      }
      final changedSources = <int>{};
      await dbWriteQueue.run(
        () => j.db.writeTxnSync(() {
          if (identical(j, journal) && !_applyingSettings) {
            if (account.supportsExtensionPreferences &&
                ref
                        .read(liveSyncSettingsProviderGlitch)
                        .value
                        ?.contains('extension_preferences') ==
                    true) {
              changedSources.addAll(
                applyDeferredExtensionPreferencesGlitch(j, {}),
              );
            }
            if (account.supportsSettingEntries) migrateSettingEntriesGlitch(j);
            if (!_serverSettingsWaiting(j)) {
              j.captureSync(_settingsValue());
              if (first && !_repositoriesBlocked) {
                j.records.putSync(
                  j.row('control', 'repositories_migrated', true),
                );
              }
              captured = true;
            }
          }
        }),
      );
      if (identical(j, journal)) {
        invalidateExtensionPreferencesGlitch(changedSources);
      }
    } finally {
      if (!captured) _settingsDirty = true;
    }
  }

  void _resumeExtensionInstalls(LiveSyncJournalGlitch j, int epoch) {
    bool enabled() =>
        epoch == _epoch &&
        _foreground &&
        !_incognito &&
        !readingSessionActiveGlitch &&
        account.supportsSettings2 &&
        identical(app.isar, j.db) &&
        ref
                .read(liveSyncSettingsProviderGlitch)
                .value
                ?.contains('installed_extensions') ==
            true;
    if (_installingExtensions || !enabled()) return;
    final row = j.getSync('control', pendingExtensionsGlitch);
    if (row == null) {
      _extensionAttempt = null;
      return;
    }
    final repos = repositoriesGlitch(j.db.settings.getSync(227) ?? Settings());
    final attempt = (
      row.data,
      jsonEncode(repos.map((r) => r.jsonUrl).toList()),
    );
    if (_extensionAttempt == attempt && _now().isBefore(_extensionRetryAt!)) {
      return;
    }
    _extensionAttempt = attempt;
    _extensionRetryAt = _now().add(const Duration(minutes: 5));
    _installingExtensions = true;
    bool current() =>
        enabled() &&
        j.getSync('control', pendingExtensionsGlitch)?.data == row.data;
    unawaited(() async {
      try {
        final pending = pendingInstallsGlitch(j);
        await installLiveSyncExtensionsGlitch(j.db, pending.keys, current);
        if (current()) {
          await dbWriteQueue.run(
            () => j.db.writeTxnSync(() {
              if (!current()) return;
              stageExtensionInstallsGlitch(j, pending.keys.toList(), pending);
              final remaining = j.getSync('control', pendingExtensionsGlitch);
              _extensionAttempt = remaining == null
                  ? null
                  : (remaining.data, attempt.$2);
            }),
          );
        }
      } catch (_) {
        LiveSyncDiagnosticsGlitch.event(
          'extensions.deferred',
          reason: 'install_failed',
        );
      } finally {
        _installingExtensions = false;
        final next = journal;
        if (next != null && (epoch != _epoch || !current())) {
          _resumeExtensionInstalls(next, _epoch);
        }
      }
    }());
  }

  Future<void> _applySettings(
    LiveSyncJournalGlitch j,
    int epoch, {
    Set<String>? only,
    Map<String, dynamic>? server,
  }) async {
    final row = j.getSync('control', 'glitch_settings');
    if ((row == null &&
            server == null &&
            j.getSync('control', 'extension_preferences') == null) ||
        readingSessionActiveGlitch) {
      LiveSyncDiagnosticsGlitch.event(
        'settings.deferred',
        reason: readingSessionActiveGlitch ? 'reading' : 'empty',
        repeated: true,
      );
      return;
    }
    LiveSyncDiagnosticsGlitch.event('settings.start');
    await _settingsReady;
    if (epoch != _epoch) return;
    if (server == null &&
        LiveSyncApplyGlitch(j).hasPending('settings/glitch')) {
      LiveSyncDiagnosticsGlitch.event(
        'settings.deferred',
        reason: 'pending_local',
        repeated: true,
      );
      return;
    }
    final selected = only ?? ref.read(liveSyncSettingsProviderGlitch).value!;
    final fields = liveSyncMapGlitch(
      (server ??
          (row == null ? <String, dynamic>{} : jsonDecode(row.data)))['fields'],
    );
    final before = account.supportsSettingEntries
        ? settingEntriesBeforeGlitch(j)
        : const <String, dynamic>{};
    dynamic value(String key) {
      if (liveSyncLocalSettingGlitch(key)) return null;
      if (key.startsWith('client.') && !account.supportsClientSettings) {
        return null;
      }
      if (key == 'browse.layout' && !account.supportsBrowseLayout) return null;
      if (key == 'page_translate' && !account.supportsPageTranslate) {
        return null;
      }
      if (key == 'extension_upscale' && !account.supportsExtensionUpscale) {
        return null;
      }
      if (key == 'reader.readerNavigationLayout' &&
          !account.supportsReaderBothEdges &&
          (j.db.settings.getSync(227)?.readerNavigationLayout ?? 0) == 6) {
        return null;
      }
      if (key == 'extension_reading' && !account.supportsExtensionReading) {
        return null;
      }
      if (!selected.contains(liveSyncSettingGroupGlitch(key))) return null;
      if (liveSyncExtendedSettingGroupsGlitch.contains(
            liveSyncSettingGroupGlitch(key),
          ) &&
          !account.supportsExtendedSettings) {
        return null;
      }
      if (liveSyncSettings2KeyGlitch(key) && !account.supportsSettings2) {
        return null;
      }
      if (key == 'client.video_enhance') {
        return liveSyncVideoEnhanceGlitch(fields);
      }
      var value = liveSyncMapGlitch(
        liveSyncMapGlitch(fields['preference.$key'])['value'],
      )['value'];
      if (account.supportsSettingEntries && wholeSettingEntriesGlitch(key)) {
        final local = liveSyncGlitchOptionsGlitch(ref);
        if (!local.containsKey(key)) return null;
        value = mergedSettingEntriesGlitch(key, local[key], fields, before);
      }
      if (key == 'reader.readerNavigationLayout' &&
          value == 6 &&
          !account.supportsReaderBothEdges) {
        return null;
      }
      if (key == 'video_enhance' && value is Map) {
        final overlay = {'overlay': value['overlay']};
        return validLiveSyncGlitchOptionGlitch('client.video_enhance', overlay)
            ? overlay
            : null;
      }
      return validLiveSyncSettingGlitch(key, value) ? value : null;
    }

    final incomingRepos = <String, dynamic>{};
    if (account.supportsSettingsGroups &&
        selected.contains('browse_settings')) {
      for (final field in fields.keys.where(
        (k) => k.startsWith('preference.'),
      )) {
        final key = field.substring(11);
        if (!repoSettingGlitch(key)) continue;
        incomingRepos[key] = value(key);
      }
      _invalidRemoteRepos = !filterRepositorySettingsGlitch(
        incomingRepos,
        supportsPages: account.supportsClientSettings,
      );
      final local = sharedReposGlitch(j.db.settings.getSync(227) ?? Settings());
      _repositoriesBlocked = !filterRepositorySettingsGlitch(
        local,
        supportsPages: account.supportsClientSettings,
      );
      if (_repositoriesBlocked) incomingRepos.clear();
      if ((_repositoriesBlocked || _invalidRemoteRepos) && only != null) {
        throw const LiveSyncErrorGlitch('repositories_unavailable');
      }
    }
    _applyingSettings = true;
    try {
      if (account.supportsTitleReaderSettings) {
        final incomingTitles = <String, dynamic>{};
        for (final field in fields.keys) {
          if (field.startsWith('preference.title_ocr.') ||
              field.startsWith('preference.title_upscale.') ||
              field.startsWith('preference.client.title_translate.')) {
            final key = field.substring('preference.'.length);
            final incoming = value(key);
            if (incoming == null) continue;
            if (key.startsWith('client.title_translate.') &&
                incoming['value']?['translator'] ==
                    PageTranslateSettingGlitch.translatorPlatform &&
                value(key.replaceFirst('title_translate', 'title_gemini')) ==
                    true) {
              incomingTitles[key] = {
                ...incoming as Map,
                'value': {...incoming['value'] as Map, 'translator': 'gemini'},
              };
            } else {
              incomingTitles[key] = incoming;
            }
          }
        }
        if (incomingTitles.isNotEmpty) {
          await applyTitleSettingsGlitch(ref, j, incomingTitles);
          _titleSettings = await readTitleSettingsGlitch(j, groups: selected);
        }
      }
      final browseLayout = value('browse.layout');
      final localLayout = ref.read(browseLayoutProviderGlitch).value;
      if (browseLayout != null &&
          !const DeepCollectionEquality().equals(
            liveSyncBrowseLayoutGlitch(localLayout),
            browseLayout,
          )) {
        await ref.read(browseLayoutProviderGlitch.notifier).apply({
          ...browseLayout as Map,
          if (localLayout?[swapPopularLatestKeyGlitch] case final bool swap)
            swapPopularLatestKeyGlitch: swap,
        });
      }
      final swap = value('client.browse_swap_popular_latest');
      if (swap != null &&
          ref
                  .read(browseLayoutProviderGlitch)
                  .value?[swapPopularLatestKeyGlitch] !=
              swap) {
        await ref
            .read(browseLayoutProviderGlitch.notifier)
            .setSwapPopularLatest(swap as bool);
      }
      await ref
          .read(novelDefaultsGlitchProvider.notifier)
          .applyParagraphSpacing(
            value('client.novel_paragraph_spacing') as int?,
            value('novel_reader.novelRemoveExtraParagraphSpacing') as bool?,
          );
      final ttsAutoNext = value('client.novel_tts_auto_next');
      if (ttsAutoNext is bool &&
          ref.read(novelDefaultsGlitchProvider).ttsAutoNext != ttsAutoNext) {
        await ref
            .read(novelDefaultsGlitchProvider.notifier)
            .setTtsAutoNext(ttsAutoNext);
      }
      final ttsDelay = value('client.novel_tts_next_delay_seconds');
      if (ttsDelay is int &&
          ref.read(novelDefaultsGlitchProvider).ttsNextDelaySeconds !=
              ttsDelay) {
        await ref
            .read(novelDefaultsGlitchProvider.notifier)
            .setTtsNextDelaySeconds(ttsDelay);
      }
      final hideNotice = value('client.hide_chapter_number_notice');
      if (hideNotice != null &&
          ref.read(hideChapterNumberNoticeProviderGlitch).value != hideNotice) {
        await ref
            .read(hideChapterNumberNoticeProviderGlitch.notifier)
            .setHidden(hideNotice as bool);
      }
      final hideDiscovery = value('hide_recommendations_and_related');
      if (hideDiscovery != null &&
          account.supportsDetailVisibility &&
          ref.read(hideDetailDiscoveryGlitchProvider).value != hideDiscovery) {
        await ref
            .read(hideDetailDiscoveryGlitchProvider.notifier)
            .setHidden(hideDiscovery as bool);
      }
      final libraryUpdate = value('library_update');
      if (libraryUpdate != null && account.supportsLibraryUpdate) {
        final incoming =
            LibraryUpdateConfigGlitch.fromJson(
              liveSyncMapGlitch(libraryUpdate),
            ).copyWith(
              hideToast: ref.read(libraryUpdateConfigGlitchProvider).hideToast,
              refreshOnOpen: ref
                  .read(libraryUpdateConfigGlitchProvider)
                  .refreshOnOpen,
            );
        if (ref.read(libraryUpdateConfigGlitchProvider) != incoming) {
          await ref
              .read(libraryUpdateConfigGlitchProvider.notifier)
              .update(incoming);
        }
      }
      final hideUpdateToast = value('client.library_update_hide_toast');
      if (hideUpdateToast != null &&
          ref.read(libraryUpdateConfigGlitchProvider).hideToast !=
              hideUpdateToast) {
        await ref
            .read(libraryUpdateConfigGlitchProvider.notifier)
            .updateValues(hideToast: hideUpdateToast as bool);
      }
      final refreshOnOpen = value('client.library_update_refresh_on_open');
      if (refreshOnOpen != null &&
          ref.read(libraryUpdateConfigGlitchProvider).refreshOnOpen !=
              refreshOnOpen) {
        await ref
            .read(libraryUpdateConfigGlitchProvider.notifier)
            .updateValues(refreshOnOpen: refreshOnOpen as bool);
      }
      final pageTranslate = value('page_translate');
      final translator = value('client.page_translate_translator');
      final options = value('client.page_translate_options');
      if (pageTranslate != null || translator != null || options != null) {
        final local =
            ref.read(pageTranslateProviderGlitch).value ??
            const PageTranslateSettingGlitch();
        var incoming = pageTranslate == null
            ? local
            : PageTranslateSettingGlitch.fromJson(
                liveSyncMapGlitch(pageTranslate),
              ).mergeLocalGlitch(local);
        if (translator != null) {
          incoming = incoming.copyWith(
            translator:
                translator == PageTranslateSettingGlitch.translatorPlatform &&
                    value('client.page_translate_gemini') == true
                ? 'gemini'
                : translator as String,
          );
        }
        if (options != null) {
          incoming = incoming.copyWith(
            compatible: options['compatible'] as bool,
            consistencySummary: options['consistencySummary'] as bool,
          );
        }
        if (jsonEncode(incoming.toFileJson()) !=
            jsonEncode(local.toFileJson())) {
          await ref.read(pageTranslateProviderGlitch.notifier).set(incoming);
        }
      }
      final aiApi = value('client.ai_api');
      final model = value('client.gemini_model') as String?;
      final anime = value('client.anime_instructions') as String?;
      if (aiApi != null || model != null || anime != null) {
        final existing = await ref.read(aiApiProviderGlitch.future);
        final settings = aiApi == null
            ? existing
            : AiApiSettingGlitch.fromJson(liveSyncMapGlitch(aiApi));
        final gemini = model?.trim() ?? existing.models['gemini'] ?? '';
        final incoming = settings.copyWith(
          animeInstructions: anime ?? existing.animeInstructions,
          compatibleUrl: existing.compatibleUrl,
          models: {
            for (final entry in settings.models.entries)
              if (entry.key != 'gemini') entry.key: entry.value,
            if (gemini.isNotEmpty) 'gemini': gemini,
          },
        );
        if (jsonEncode(incoming.toJson()) != jsonEncode(existing.toJson())) {
          await ref
              .read(aiApiProviderGlitch.notifier)
              .set(incoming, expectedUrl: existing.compatibleUrl);
        }
      }
      for (final entry in liveSyncClientSettingsGlitch.entries) {
        final incoming = value(entry.key);
        if (incoming != null && entry.value.read(ref) != incoming) {
          await entry.value.write(ref, incoming as Object);
        }
      }
      final readerKeys = value('reader_keys');
      if (readerKeys != null && account.supportsReaderKeys) {
        final incoming = ReaderKeysConfigGlitch.fromJson(
          liveSyncMapGlitch(readerKeys),
        );
        if (ref.read(readerKeysConfigGlitchProvider) != incoming) {
          await ref
              .read(readerKeysConfigGlitchProvider.notifier)
              .update(incoming);
        }
      }
      if (account.supportsSettings2) {
        await applyLiveSyncGlitchOptionsGlitch(ref, value);
      }
      final sni = value('sni_fragmentation'),
          certificate = value('ignore_certificate_errors');
      final network = ref.read(sniFragmentConfigProvider);
      if ((sni != null && sni != network.enabled) ||
          (certificate != null &&
              certificate != network.ignoreCertificateErrors)) {
        await ref
            .read(sniFragmentConfigProvider.notifier)
            .update(
              ref
                  .read(sniFragmentConfigProvider)
                  .copyWith(enabled: sni, ignoreCertificateErrors: certificate),
              strict: true,
            );
      }
      if (account.supportsSettingsGroups) {
        final changedSources = <int>{};
        final changed = await dbWriteQueue.run(
          () => j.db.writeTxnSync(() {
            if (epoch != _epoch) return <String>{};
            if (account.supportsExtensionPreferences &&
                selected.contains('extension_preferences')) {
              changedSources.addAll(
                applyDeferredExtensionPreferencesGlitch(j, {
                  for (final field in fields.keys)
                    if (field.startsWith('preference.extension.') &&
                        value(field.substring(11)) != null)
                      field.substring(11): value(field.substring(11)),
                }),
              );
            }
            if (account.supportsBrowsePins &&
                selected.contains('browse_settings') &&
                _hasCollection(SourceSchema.name)) {
              applyLiveSyncBrowsePinsGlitch(j.db, fields, before);
            }
            final settings = j.db.settings.getSync(227) ?? Settings();
            final changed = applyLiveSyncAppSettingsGlitch(
              settings,
              {
                for (final key in liveSyncAppSettingsGlitch(settings).keys)
                  if (!repoSettingGlitch(key) && value(key) != null)
                    key: value(key),
                ...incomingRepos,
              },
              migrateRepositories:
                  only == null &&
                  j.getSync('control', 'repositories_migrated') == null,
            );
            if (changed.isNotEmpty) {
              settings.updatedAt = DateTime.now().millisecondsSinceEpoch;
              settingsRepository.putSyncIn(j.db, settings);
            }
            if (account.supportsSettings2 &&
                _hasCollection(SourceSchema.name)) {
              final wanted = value('installed_extensions') as List?;
              final versions = account.supportsExtensionVersions
                  ? value('installed_extension_versions') as Map?
                  : null;
              if (wanted != null || versions != null) {
                stageExtensionInstallsGlitch(
                  j,
                  wanted?.cast<String>(),
                  versions?.cast<String, String>(),
                );
              }
            }
            return changed;
          }),
        );
        if (epoch != _epoch) return;
        invalidateExtensionPreferencesGlitch(changedSources);
        refreshLiveSyncAppSettingsGlitch(ref, changed);
      }
      if (epoch != _epoch) return;
      if (only != null || row == null) {
        LiveSyncDiagnosticsGlitch.event('settings.complete');
        return;
      }
      await dbWriteQueue.run(
        () => j.db.writeTxnSync(() {
          final previous = settingEntriesBeforeGlitch(j);
          final current = _settingsValue();
          final mergedExtensions = <String, dynamic>{};
          if (!previous.containsKey('installed_extensions')) {
            for (final key in [
              'installed_extensions',
              'installed_extension_versions',
            ]) {
              if (!current.values.containsKey(key)) continue;
              mergedExtensions[key] = current.values[key];
              final remote = value(key);
              if (remote == null) {
                current.values.remove(key);
              } else {
                current.values[key] = remote;
              }
            }
          }
          final reconcile =
              current.values.keys.any(repoSettingGlitch) &&
              (incomingRepos.isNotEmpty ||
                  j.getSync('control', 'repositories_migrated') == null);
          if (reconcile) {
            j.records.putSync(j.row('control', 'repositories_migrated', true));
            current.values.removeWhere((key, _) => repoSettingGlitch(key));
            current.values.addAll(incomingRepos);
          }
          final remembered = account.supportsSettingEntries
              ? rememberedSettingEntriesGlitch(current.values, fields, before)
              : current.values;
          LiveSyncApplyGlitch(j).remember(LiveSyncSettingsGlitch(remembered));
          if (reconcile || mergedExtensions.isNotEmpty) {
            final merged = reconcile
                ? sharedReposGlitch(
                    j.db.settings.getSync(227) ?? Settings(),
                    before: incomingRepos,
                    previous: previous,
                  )
                : <String, dynamic>{};
            if (!account.supportsClientSettings) {
              merged.removeWhere((key, _) => key.startsWith(repoPrefixGlitch));
            }
            j.captureSync(
              LiveSyncSettingsGlitch({
                ...remembered,
                ...merged,
                ...mergedExtensions,
              }),
            );
          }
          if (j.getSync('control', 'glitch_settings')?.data == row.data) {
            j.records.deleteSync(row.id);
          }
        }),
      );
      LiveSyncDiagnosticsGlitch.event('settings.complete');
    } finally {
      _applyingSettings = false;
    }
  }
}
