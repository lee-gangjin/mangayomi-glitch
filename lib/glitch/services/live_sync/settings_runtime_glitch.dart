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
    ref.listen(pageTranslateProviderGlitch, (_, _) => _settingsChanged());
    ref.listen(aiApiProviderGlitch, (_, _) => _settingsChanged());
    ref.listen(liveSyncSettingsProviderGlitch, (_, _) => _settingsChanged());
    for (final provider in liveSyncGlitchOptionProvidersGlitch()) {
      ref.listen(provider, (_, _) => _settingsChanged());
    }
    E2eeSecretsGlitch.changed.addListener(_settingsChanged);
    ref.onDispose(
      () => E2eeSecretsGlitch.changed.removeListener(_settingsChanged),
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
          for (final required in [
            ref.read(pageTranslateProviderGlitch.future),
            ref.read(aiApiProviderGlitch.future),
            ref.read(liveSyncSettingsProviderGlitch.future),
            ref.read(liveSyncIntervalProviderGlitch.future),
          ])
            required.then<void>((_) {}, onError: (Object _) {}),
        ]).then((_) {
          _settingsLoaded = true;
          if (ref.mounted && _settingsFailed) {
            _status(error: 'settings_unavailable');
          }
        });
  }

  void _e2eeUnreadable() => botToast(
    ref.read(l10nLocaleStateProvider).languageCode == 'ko'
        ? '민감한 설정의 동기화 비밀번호가 다른 기기와 다릅니다.'
        : 'The E2EE sync password differs from the other device.',
    second: 5,
  );

  bool get _settingsFailed =>
      ref.read(pageTranslateProviderGlitch).hasError ||
      ref.read(liveSyncSettingsProviderGlitch).hasError ||
      ref.read(liveSyncIntervalProviderGlitch).hasError;

  LiveSyncSettingsGlitch _settingsValue() {
    final selected =
        ref.read(liveSyncSettingsProviderGlitch).value ?? <String>{};
    final deferred = journal?.getSync('control', 'extension_preferences');
    final waiting = deferred == null
        ? <String, dynamic>{}
        : liveSyncMapGlitch(jsonDecode(deferred.data));
    final network = ref.read(sniFragmentConfigProvider);
    final before = account.supportsSettingEntries
        ? settingEntriesBeforeGlitch(journal)
        : const <String, dynamic>{};
    final values = <String, dynamic>{
      if (account.supportsBrowsePins &&
          journal != null &&
          _hasCollection(SourceSchema.name))
        ...liveSyncBrowsePinsGlitch(journal!.db, before),
      if (account.supportsTitleReaderSettings)
        for (final entry in _titleSettings.entries)
          if (!liveSyncLocalSettingGlitch(entry.key)) entry.key: entry.value,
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
      'client.novel_tts_auto_next': ref
          .read(novelDefaultsGlitchProvider)
          .ttsAutoNext,
      'client.novel_tts_next_delay_seconds': ref
          .read(novelDefaultsGlitchProvider)
          .ttsNextDelaySeconds,
      'client.novel_paragraph_spacing': ref
          .read(novelDefaultsGlitchProvider)
          .paragraphSpacing,
      if (ref.read(pageTranslateProviderGlitch).hasValue)
        'client.page_translate_translator': ref
            .read(pageTranslateProviderGlitch)
            .requireValue
            .translator,
      if (ref.read(pageTranslateProviderGlitch).value case final setting?)
        'client.page_translate_options': {
          'compatible': setting.compatible,
          'consistencySummary': setting.consistencySummary,
        },
      if (ref.read(aiApiProviderGlitch).hasValue)
        'client.ai_api': ref.read(aiApiProviderGlitch).requireValue.toJson(),
      ...E2eeSecretsGlitch.captureValues(e2eeAccountGlitch(journal)),
      if (account.supportsDetailVisibility)
        'hide_recommendations_and_related': ref
            .read(hideDetailDiscoveryGlitchProvider)
            .value,
      if (account.supportsLibraryUpdate)
        'library_update': ref.read(libraryUpdateConfigGlitchProvider).toJson(),
      if (account.supportsReaderKeys)
        'reader_keys': ref.read(readerKeysConfigGlitchProvider).toJson(),
      if (account.supportsSettings2) ...liveSyncGlitchOptionsGlitch(ref),
      if (account.supportsSettings2 &&
          selected.contains('installed_extensions') &&
          journal != null &&
          _hasCollection(SourceSchema.name))
        'installed_extensions': liveSyncInstalledExtensionsGlitch(journal!.db),
      if (account.supportsExtensionVersions &&
          selected.contains('installed_extensions') &&
          journal != null &&
          _hasCollection(SourceSchema.name))
        'installed_extension_versions': liveSyncExtensionVersionsGlitch(
          journal!.db,
        ),
      if (account.supportsPageTranslate &&
          ref.read(pageTranslateProviderGlitch).hasValue)
        'page_translate': ref
            .read(pageTranslateProviderGlitch)
            .requireValue
            .toJson(),
      if (account.supportsSettingsGroups) ...{
        'sync_interval': {
          'enabled': _interval!.enabled,
          'minutes': _interval!.minutes,
        },
        ...liveSyncAppSettingsGlitch(
          journal?.db.settings.getSync(227) ?? Settings(),
        ),
      },
    };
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

  Future<void> _captureSettings() async {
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
            if (incoming != null) incomingTitles[key] = incoming;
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
      final paragraphSpacing = value('client.novel_paragraph_spacing');
      if (paragraphSpacing != null &&
          ref.read(novelDefaultsGlitchProvider).paragraphSpacing !=
              paragraphSpacing) {
        await ref
            .read(novelDefaultsGlitchProvider.notifier)
            .setParagraphSpacing(paragraphSpacing as int);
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
        final incoming = LibraryUpdateConfigGlitch.fromJson(
          liveSyncMapGlitch(libraryUpdate),
        );
        if (ref.read(libraryUpdateConfigGlitchProvider) != incoming) {
          await ref
              .read(libraryUpdateConfigGlitchProvider.notifier)
              .update(incoming);
        }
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
          incoming = incoming.copyWith(translator: translator as String);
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
      if (aiApi != null) {
        final incoming = AiApiSettingGlitch.fromJson(liveSyncMapGlitch(aiApi));
        if (jsonEncode(incoming.toJson()) !=
            jsonEncode(ref.read(aiApiProviderGlitch).value?.toJson())) {
          await ref.read(aiApiProviderGlitch.notifier).set(incoming);
        }
      }
      await E2eeSecretsGlitch.apply(
        ref,
        e2eeAccountGlitch(j),
        fields,
        settingEntriesBeforeGlitch(j),
        value,
        _e2eeUnreadable,
      );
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
        final interval = value('sync_interval');
        if (interval != null &&
            (interval['enabled'] != _interval?.enabled ||
                interval['minutes'] != _interval?.minutes)) {
          await ref
              .read(liveSyncIntervalProviderGlitch.notifier)
              .save(
                enabled: interval['enabled'] as bool,
                minutes: interval['minutes'] as int,
              );
        }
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
            final changed = applyLiveSyncAppSettingsGlitch(settings, {
              for (final key in liveSyncAppSettingsGlitch(settings).keys)
                if (value(key) != null) key: value(key),
            });
            if (changed.isNotEmpty) {
              settings.updatedAt = DateTime.now().millisecondsSinceEpoch;
              j.db.settings.putSync(settings);
            }
            return changed;
          }),
        );
        if (epoch != _epoch) return;
        invalidateExtensionPreferencesGlitch(changedSources);
        refreshLiveSyncAppSettingsGlitch(ref, changed);
        final wantedExtensions = value('installed_extensions') as List?;
        final wantedVersions = value('installed_extension_versions') as Map?;
        if ((wantedExtensions != null || wantedVersions != null) &&
            !_installingExtensions) {
          _installingExtensions = true;
          unawaited(
            installLiveSyncExtensionsGlitch(
              ref,
              j.db,
              wantedExtensions?.cast<String>() ?? const [],
              versions: wantedVersions?.cast<String, String>() ?? const {},
            ).whenComplete(() => _installingExtensions = false),
          );
        }
      }
      if (epoch != _epoch) return;
      if (only != null || row == null) {
        LiveSyncDiagnosticsGlitch.event('settings.complete');
        return;
      }
      await dbWriteQueue.run(
        () => j.db.writeTxnSync(() {
          final current = _settingsValue();
          LiveSyncApplyGlitch(j).remember(
            LiveSyncSettingsGlitch(
              E2eeSecretsGlitch.remembered(
                account.supportsSettingEntries
                    ? rememberedSettingEntriesGlitch(
                        current.values,
                        fields,
                        before,
                      )
                    : current.values,
                fields,
                settingEntriesBeforeGlitch(j),
              ),
            ),
          );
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
