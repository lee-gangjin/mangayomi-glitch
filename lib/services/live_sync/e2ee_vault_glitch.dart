part of 'e2ee_secrets_glitch.dart';

class E2eeVaultGlitch {
  E2eeVaultGlitch(
    this.device,
    this.scope,
    this.ref,
    this.current, {
    this.sessionWrite,
  });
  final E2eeDeviceGlitch device;
  final String scope;
  final Ref ref;
  final bool Function() current;
  final Future<void> Function(Future<void> Function())? sessionWrite;

  static Map<String, dynamic> _profiles = {};
  static Map<String, dynamic> _staged = {};
  static Map<String, String> _owners = {};
  static final Map<String, E2eeSnapshotGlitch> _known = {};
  static String? _bound;
  static String? _last;
  static bool _attached = false;
  static void bind(String? scope) {
    if (_bound != scope) _known.clear();
    _attached = true;
    _bound = scope;
  }

  static String? get _selected => _attached ? _bound : _last;
  static bool get active => enabledFor(_selected);
  static bool enabledFor(String? scope) =>
      scope != null && _profiles.containsKey(scope);
  bool get hasLocalTrust => _trust != null || _staged.containsKey(scope);
  Map<String, dynamic>? get _trust =>
      (_profiles[scope] ?? _profiles['paused:$scope']) as Map<String, dynamic>?;
  String get _owner => jsonEncode([device.server, device.account]);
  static String? get principal {
    if (_bound == null) return null;
    final parts = jsonDecode(_bound!) as List;
    return jsonEncode(parts.take(2).toList());
  }

  static void clear() {
    _known.clear();
    _profiles = {};
    _staged = {};
    _owners = {};
    _bound = null;
    _last = null;
    _attached = false;
  }

  static void restore(Map<String, dynamic> data) {
    final profiles = data['profiles'] == null
        ? {data['scope'] as String: data}
        : Map<String, dynamic>.from(data['profiles'] as Map);
    for (final entry in profiles.entries) {
      final v = entry.value as Map;
      if (v[e2eeVaultDomainGlitch] != 1 ||
          entry.key != v['scope'] ||
          v['seed'] is! String ||
          v['version'] is! int ||
          v['generation'] is! int ||
          v['marks'] is! Map ||
          v['deleted'] is! List) {
        throw const E2eeFailureGlitch('storage');
      }
    }
    _staged = Map<String, dynamic>.from(data['staged'] as Map? ?? {});
    _profiles = profiles;
    _last = data['last'] as String? ?? data['scope'] as String?;
    _owners = Map<String, String>.from(data['owners'] as Map? ?? {});
    if (data['profiles'] == null && _last!.startsWith('[')) {
      final owner = jsonEncode((jsonDecode(_last!) as List).take(2).toList());
      for (final name in (data['marks'] as Map).keys) {
        _owners[name as String] = owner;
      }
    }
    E2eeSecretsGlitch._retained = data['unmigrated'] as Map<String, dynamic>?;
    E2eeSecretsGlitch.changed.value++;
  }

  static Future<void> _persist(
    Map<String, dynamic> profiles,
    Map<String, String> owners,
    String? last, {
    Map<String, dynamic>? staged,
    bool verify = false,
  }) async {
    final data = <String, dynamic>{
      e2eeVaultDomainGlitch: 1,
      'profiles': profiles,
      if ((staged ?? _staged).isNotEmpty) 'staged': staged ?? _staged,
      'owners': owners,
      'last': last,
      'unmigrated': ?E2eeSecretsGlitch._retained,
    };
    final encoded = jsonEncode(data);
    await E2eeSecretsGlitch.writeStore(encoded);
    if (verify && await E2eeSecretsGlitch.readStore() != encoded) {
      throw const E2eeFailureGlitch('storage');
    }
    restore(data);
  }

  static Future<void> saveLocal(
    String name,
    Future<void> Function() save,
  ) async {
    if (!_attached) return save();
    final user = principal;
    await E2eeSecretsGlitch.load();
    await E2eeSecretsGlitch._run(() async {
      if (principal != user) throw const E2eeFailureGlitch('session');
      final owner = _owners[name] ?? E2eeSecretsGlitch._owner;
      if (owner != user) {
        await _persist(_profiles, {..._owners, name: ''}, _last);
      }
      await save();
      if (user != null && _owners[name] != user) {
        await _persist(_profiles, {..._owners, name: user}, _last);
      }
    });
  }

  static Future<void> pause(String? scope) async {
    final key = scope ?? _selected;
    _known.remove(key);
    final profile = _profiles[key] as Map<String, dynamic>?;
    if (key == null || profile == null) return;
    final paused = 'paused:$key';
    final profiles = {..._profiles}..remove(key);
    profiles[paused] = {...profile, 'scope': paused};
    await _persist(profiles, _owners, _last, verify: true);
  }

  Future<void> _save(
    Map<String, dynamic> data,
    Map<String, String> owners,
  ) async {
    if (jsonEncode(data) == jsonEncode(_trust) && mapEquals(_owners, owners)) {
      return;
    }
    _check();
    final staged = {..._staged};
    if (staged[scope] != null &&
        (staged[scope]['generation'] as int) <= (data['generation'] as int)) {
      staged.remove(scope);
    }
    await _persist(
      {..._profiles, scope: data}..remove('paused:$scope'),
      owners,
      scope,
      staged: staged,
    );
  }

  static Future<void> forget(String name) async {
    final scope = _selected;
    if (scope == null) return;
    final selected = enabledFor(scope) ? scope : 'paused:$scope';
    final trust = _profiles[selected] as Map<String, dynamic>?;
    if (trust == null || trust['marks'][name] == null) {
      return;
    }
    if (principal != null && _owners[name] != principal) return;
    await _persist(
      {
        ..._profiles,
        selected: {
          ...trust,
          'deleted': {...(trust['deleted'] as List), name}.toList(),
        },
      },
      _owners,
      scope,
    );
  }

  Future<void> _localWrite(Future<void> Function() action) async {
    _check();
    if (sessionWrite == null) {
      await action();
    } else {
      await sessionWrite!(action);
    }
    _check();
  }

  void _check() {
    if (!current() || (_attached && _bound != scope)) {
      throw const E2eeFailureGlitch('session');
    }
  }

  String _seed(E2eeSnapshotGlitch state, {bool resume = false}) {
    _check();
    if ((!resume && !enabledFor(scope)) ||
        _trust?['generation'] != state.generation) {
      throw const E2eeFailureGlitch('revoked');
    }
    final version = _trust!['version'] as int;
    final seed = _trust!['seed'] as String;
    if (version > state.version ||
        version == state.version &&
            _trust!['pin'] != device.fingerprint(seed, 'vault', state.vault)) {
      throw const E2eeFailureGlitch('rollback');
    }
    return seed;
  }

  Future<E2eePairGlitch> challenge(
    E2eeSnapshotGlitch state,
    E2eeWireGlitch r,
  ) => E2eeSecretsGlitch._run(() => device.challenge(state, _seed(state), r));

  Future<void> decide(E2eePairGlitch p, {required bool matches}) =>
      E2eeSecretsGlitch._run(() async {
        final state = await device.state();
        final seed = _seed(state);
        if (matches) {
          await device.approve(state, seed, p);
        } else {
          await device.reject(state, seed, p);
        }
      });

  static final _compatible = e2eeApiKeyGlitch(aiApiCompatibleGlitch);

  Future<Map<String, String>> _values() async {
    final values = await E2eeSecretsGlitch._plaintexts();
    if (values[_compatible] case final key?) {
      final settings = await ref.read(aiApiProviderGlitch.future);
      values[_compatible] = jsonEncode([settings.compatibleUrl, key]);
    }
    if (await _cookiesSelected()) {
      if (E2eeCookiesGlitch.snapshot(device.server) case final cookies?) {
        values[e2eeCookiesKeyGlitch] = cookies;
      }
    }
    return values;
  }

  Future<bool> _cookiesSelected() async =>
      (await ref.read(liveSyncSettingsProviderGlitch.future))
          .contains(extensionCookiesGroupGlitch);

  static Future<void> clearCookies() async {
    final cleared = {...E2eeCookiesGlitch.cleared};
    final scope = _selected;
    final selected = enabledFor(scope) ? scope : 'paused:$scope';
    final trust = _profiles[selected] as Map<String, dynamic>?;
    final known = trust?['cookies'];
    if (known is Map<String, dynamic> &&
        _owners[e2eeCookiesKeyGlitch] ==
            jsonEncode((jsonDecode(scope!) as List).take(2).toList())) {
      final (next, _) = E2eeCookiesGlitch.stamp(
        E2eeCookiesGlitch.local((jsonDecode(scope) as List).first as String),
        known,
      );
      await _persist(
        {
          ..._profiles,
          selected!: {...trust!, 'cookies': next},
        },
        _owners,
        _last,
      );
    }
    E2eeCookiesGlitch.cleared.removeAll(cleared);
  }

  Future<bool> stampCookies() => E2eeSecretsGlitch._run(() async {
    if (!enabledFor(scope) ||
        _owners[e2eeCookiesKeyGlitch] != _owner ||
        !await _cookiesSelected()) {
      return false;
    }
    final known = _trust?['cookies'] as Map<String, dynamic>?;
    if (known == null) return false;
    final (next, urgent) = E2eeCookiesGlitch.stamp(
      E2eeCookiesGlitch.local(device.server),
      known,
    );
    if (urgent) {
      await _localWrite(
        () => _save({..._trust!, 'cookies': next}, {..._owners}),
      );
    }
    return urgent;
  });

  Future<void> _apply(
    String name,
    String value,
    String before,
    Future<void> Function(String from, String to) stage,
  ) async {
    if (name != _compatible || value.isEmpty) {
      await E2eeSecretsGlitch._write(
        ref,
        name,
        value.isEmpty ? null : value,
        check: _check,
      );
      return;
    }
    final [String url, String secret] = jsonDecode(value) as List;
    if (secret.isEmpty ||
        url.isNotEmpty && aiApiCompatibleUrlGlitch(url)?.toString() != url) {
      throw const E2eeFailureGlitch('invalid');
    }
    await ref
        .read(aiApiProviderGlitch.notifier)
        .replaceCompatible(
          url: url,
          before: before,
          key: secret,
          check: _check,
          stage: stage,
        );
  }

  Future<void> disable(bool Function() currentSession) =>
      E2eeSecretsGlitch._run(
        () => _localWrite(() async {
          if (!currentSession()) throw const E2eeFailureGlitch('session');
          await pause(scope);
          E2eeSecretsGlitch.notice.value = null;
        }),
      );

  Future<void> sync({
    E2eeSnapshotGlitch? snapshot,
    String? joining,
    E2eeResetGlitch? reset,
    bool? preferServer,
    String? only,
    bool rotate = false,
    Future<bool?> Function(Set<String>)? confirmLocal,
    Set<String> skip = const {},
  }) =>
      E2eeSecretsGlitch._run(() async {
        _check();
        if (snapshot == null && !enabledFor(scope)) return;
        final cached = _known[scope];
        final known =
            cached != null &&
                cached.generation == _trust?['generation'] &&
                cached.version == _trust?['version'] &&
                device.fingerprint(
                      _trust!['seed'] as String,
                      'vault',
                      cached.vault,
                    ) ==
                    _trust!['pin'] &&
                !rotate &&
                reset == null &&
                joining == null
            ? cached
            : null;
        final state = snapshot ?? await device.state(known: known);
        if (reset != null &&
            (snapshot == null ||
                state.generation == 0 ||
                rotate ||
                joining != null ||
                confirmLocal == null)) {
          throw const E2eeFailureGlitch('conflict');
        }
        final first = state.generation == 0 || reset != null;
        if (state.generation == 0 &&
            (_trust != null || joining != null || rotate)) {
          throw const E2eeFailureGlitch('rollback');
        }
        final staged = _staged[scope] as Map?;
        final matchingStage =
            staged != null &&
            staged['generation'] == state.generation &&
            staged['verify_key'] == state.verifyKey;
        if (matchingStage) {
          if (reset != null) throw const E2eeFailureGlitch('conflict');
          if (state.version < (staged['version'] as int)) {
            throw const E2eeFailureGlitch('rollback');
          }
          joining ??= staged['seed'] as String;
        }
        if ((joining != null || reset != null) &&
            _trust != null &&
            (state.generation <= (_trust!['generation'] as int) ||
                state.version <= (_trust!['version'] as int))) {
          throw const E2eeFailureGlitch('rollback');
        }
        String nextKey() => staged?['generation'] == state.generation + 1
            ? staged!['seed'] as String
            : newE2eeCodeGlitch();
        final seed = first
            ? nextKey()
            : joining ?? _seed(state, resume: !rotate);
        final remote = first
            ? <String, String>{}
            : await device.read(state, seed);
        if (joining != null &&
            _trust == null &&
            !_profiles.containsKey('paused:$scope') &&
            remote.containsKey(e2eeCookiesKeyGlitch)) {
          await ref
              .read(liveSyncSettingsProviderGlitch.notifier)
              .select(extensionCookiesGroupGlitch, true);
        }
        final selected = await ref.read(liveSyncSettingsProviderGlitch.future);
        _check();
        final owners = {..._owners};
        final continuing = !first && joining == null;
        Map<String, String> history(String field) => continuing
            ? Map<String, String>.from(_trust?[field] as Map? ?? {})
            : {};
        final baseline = history('remote');
        final pending = history('pending');
        final local = await _values();
        _check();
        final retained = E2eeSecretsGlitch._retained;
        final unassigned = <String>{};
        final decisions = <String, dynamic>{};
        final changedSinceReset = <String>{};
        final priorChoices =
            matchingStage &&
                staged['version'] == state.version &&
                staged['seed'] == joining &&
                staged['pin'] == device.fingerprint(seed, 'vault', state.vault)
            ? staged['decisions'] as Map?
            : null;
        final localOnly = 'local:$_owner';
        for (final name in local.keys) {
          final known = owners[name] ?? E2eeSecretsGlitch._owner;
          final decision = priorChoices?[name] as Map?;
          if (decision != null) {
            if (decision['from'] == known &&
                decision['pin'] ==
                    device.fingerprint(seed, name, local[name]!)) {
              owners[name] = decision['share'] == true ? _owner : localOnly;
            } else {
              changedSinceReset.add(name);
            }
          } else if (reset != null &&
              (known == _owner || known == localOnly) &&
              selected.contains(liveSyncSettingGroupGlitch(name))) {
            unassigned.add(name);
          } else if (known != null && known.isNotEmpty) {
            owners[name] = known;
          } else if ((retained == null || retained['a'] == device.account) &&
              selected.contains(liveSyncSettingGroupGlitch(name))) {
            unassigned.add(name);
          }
        }
        if (unassigned.isNotEmpty && confirmLocal != null) {
          final include = await confirmLocal(Set.unmodifiable(unassigned));
          _check();
          if (include == null) return;
          if (!mapEquals(local, await _values()) ||
              !setEquals(
                selected,
                await ref.read(liveSyncSettingsProviderGlitch.future),
              )) {
            throw const E2eeFailureGlitch('conflict');
          }
          _check();
          for (final name in unassigned) {
            final known = owners[name] ?? E2eeSecretsGlitch._owner;
            if (reset != null && (include || known == _owner)) {
              decisions[name] = {
                'from': known,
                'pin': device.fingerprint(seed, name, local[name]!),
                'share': include,
              };
              owners[name] = include ? _owner : localOnly;
            } else if (include) {
              owners[name] = _owner;
            }
          }
        }
        final marks = continuing
            ? Map<String, String>.from(_trust!['marks'] as Map)
            : <String, String>{};
        final deleted = continuing
            ? Set<String>.from(_trust!['deleted'] as List)
            : <String>{};
        if (rotate && pending.isNotEmpty) {
          throw const E2eeFailureGlitch('conflict');
        }
        if (rotate && !selected.contains('ai_api')) {
          marks.removeWhere(
            (name, _) => liveSyncSettingGroupGlitch(name) == 'ai_api',
          );
        }
        if (rotate && !selected.contains('assistant')) {
          marks.remove(e2eeAssistantKeyGlitch);
        }
        final completed = <String>{};
        final writes = <String, String>{};
        final nextSeed = rotate ? nextKey() : seed;
        var dirty = false;
        final names = {
          e2eeAssistantKeyGlitch,
          ...aiApiProvidersGlitch.map(e2eeApiKeyGlitch),
        };
        for (final name in names) {
          final group = liveSyncSettingGroupGlitch(name);
          if (!selected.contains(group) ||
              only != null && group != only ||
              skip.contains(group) ||
              changedSinceReset.contains(name)) {
            continue;
          }
          final here = local[name] ?? '';
          final there = remote[name] ?? '';
          final previous = marks[name];
          final owner = owners[name];
          if (owner != _owner && here.isNotEmpty) continue;
          final fingerprint = device.fingerprint(seed, name, here);
          final explicitDelete =
              owner == _owner && deleted.contains(name) && here.isEmpty;
          final changed =
              explicitDelete || here.isNotEmpty && fingerprint != previous;
          final priorRemote = baseline[name] ?? previous;
          final incoming =
              priorRemote != null &&
              device.fingerprint(seed, name, there) != priorRemote;
          final resuming = pending.containsKey(name);
          final staged =
              name == _compatible && _trust?['compatibleStep'] == fingerprint;
          if (resuming &&
              pending[name] != fingerprint &&
              !staged &&
              here != there) {
            throw const E2eeFailureGlitch('conflict');
          }
          if (resuming && !remote.containsKey(name)) {
            throw const E2eeFailureGlitch('conflict');
          }
          if (resuming) {
            if (here != there) writes[name] = there;
          } else if (here != there) {
            if (!first && preferServer == true) {
              if (there.isNotEmpty ||
                  remote.containsKey(name) && incoming && owner == _owner) {
                writes[name] = there;
              }
            } else if (first || preferServer == false) {
              if (here.isNotEmpty || explicitDelete) {
                remote[name] = here;
                dirty = true;
              } else if (there.isNotEmpty) {
                writes[name] = there;
              }
            } else if (changed) {
              if (incoming || previous == null && there.isNotEmpty) {
                throw const E2eeFailureGlitch('conflict');
              }
              if (owner == _owner || previous != null) {
                remote[name] = here;
                dirty = true;
              }
            } else if (remote.containsKey(name) &&
                (there.isNotEmpty || previous != null && incoming)) {
              writes[name] = there;
            }
          }
          if (here.isNotEmpty || writes.containsKey(name)) {
            owners[name] = _owner;
          }
          baseline[name] = device.fingerprint(
            nextSeed,
            name,
            remote[name] ?? '',
          );
          completed.add(name);
          deleted.remove(name);
          marks[name] = device.fingerprint(
            nextSeed,
            name,
            writes[name] ?? here,
          );
        }
        var cookies =
            (continuing ? _trust!['cookies'] : null) as Map<String, dynamic>?;
        CookieMergeGlitch? merged;
        final sites = <String, String>{};
        if (selected.contains(extensionCookiesGroupGlitch) &&
            (only == null || only == extensionCookiesGroupGlitch) &&
            !skip.contains(extensionCookiesGroupGlitch) &&
            !changedSinceReset.contains(e2eeCookiesKeyGlitch)) {
          if (only != null && preferServer != null ||
              owners[e2eeCookiesKeyGlitch] == null &&
                  !local.containsKey(e2eeCookiesKeyGlitch)) {
            owners[e2eeCookiesKeyGlitch] = _owner;
          }
          if (owners[e2eeCookiesKeyGlitch] == _owner) {
            await cookieExpiryGlitch.load();
            sites.addAll(E2eeCookiesGlitch.local(device.server));
            final before = cookies;
            merged = E2eeCookiesGlitch.merge(
              sites,
              before,
              remote[e2eeCookiesKeyGlitch],
              included: E2eeCookiesGlitch.scope(device.server),
              limit: E2eeCookiesGlitch.room(remote),
              first: first,
              preferServer: preferServer,
            );
            if (merged != null) {
              if (merged.dirty) {
                remote[e2eeCookiesKeyGlitch] = jsonEncode(merged.remote);
                dirty = true;
              }
              cookies = {
                for (final e in merged.known.entries)
                  if (!merged.apply.containsKey(e.key))
                    e.key: e.value
                  else
                    e.key: ?before?[e.key],
              };
            }
          }
        }
        _check();
        Future<void> stageKey(E2eeSnapshotGlitch next) => _localWrite(
          () => _persist(
            _profiles,
            _owners,
            _last,
            verify: true,
            staged: {
              ..._staged,
              scope: {
                'generation': next.generation,
                'version': next.version,
                'verify_key': next.verifyKey,
                'seed': nextSeed,
                if (decisions.isNotEmpty) ...{
                  'pin': device.fingerprint(nextSeed, 'vault', next.vault),
                  'decisions': decisions,
                },
              },
            },
          ),
        );
        if (dirty || first || rotate) E2eeCookiesGlitch.fit(remote);
        final updated = dirty || first || rotate
            ? await device.commit(
                state,
                seed,
                remote,
                newSeed: rotate ? nextSeed : null,
                reset: reset,
                beforeCommit: first || rotate ? stageKey : null,
              )
            : state;
        _check();
        final remaining = {...pending}
          ..removeWhere((name, _) => completed.contains(name));
        final data = <String, dynamic>{
          e2eeVaultDomainGlitch: 1,
          'scope': scope,
          'seed': nextSeed,
          if (continuing && !rotate) 'localRecovery': ?_trust?['localRecovery'],
          'generation': updated.generation,
          'version': updated.version,
          'pin': device.fingerprint(nextSeed, 'vault', updated.vault),
          'marks': marks,
          'remote': baseline,
          'deleted': deleted.toList(),
          'cookies': ?cookies,
          if (remaining.containsKey(_compatible))
            'compatibleStep': _trust?['compatibleStep'],
          'pending': {
            ...remaining,
            for (final name in writes.keys)
              name: device.fingerprint(nextSeed, name, local[name] ?? ''),
          },
        };
        await _localWrite(() async {
          await _save(data, owners);
          Future<void> stage(String from, String to) async {
            await _save({
              ...data,
              'pending': {
                ...data['pending'] as Map,
                _compatible: device.fingerprint(nextSeed, _compatible, from),
              },
              'compatibleStep': device.fingerprint(nextSeed, _compatible, to),
            }, owners);
            _check();
          }

          for (final entry in writes.entries) {
            _check();
            final actual = await _values();
            _check();
            if (actual[entry.key] != local[entry.key]) {
              throw const E2eeFailureGlitch('conflict');
            }
            await _apply(entry.key, entry.value, local[entry.key] ?? '', stage);
            _check();
          }
          final changed = merged;
          final applied = <String, dynamic>{};
          if (changed != null && changed.apply.isNotEmpty) {
            final skipped = await E2eeCookiesGlitch.store(changed.apply, sites);
            for (final host in changed.apply.keys) {
              if (!skipped.contains(host)) applied[host] = changed.known[host];
            }
          }
          if (writes.isNotEmpty || applied.isNotEmpty) {
            await _save({
              ...data,
              'pending': remaining,
              'cookies': ?(cookies == null ? null : {...cookies, ...applied}),
            }, owners);
          }
        });
        if (merged != null) {
          E2eeCookiesGlitch.pulled = E2eeCookiesGlitch.now();
          E2eeCookiesGlitch.retry = merged.retry;
        }
        E2eeSecretsGlitch.notice.value = null;
        _check();
        _known[scope] = E2eeSnapshotGlitch(
          Map.unmodifiable({
            for (final key in [
              'domain',
              'generation',
              'version',
              'verify_key',
              'vault',
              'recovery',
            ])
              key: updated.data[key],
            'requests': <Map<String, dynamic>>[],
            'approvals': <Map<String, dynamic>>[],
          }),
        );
      }).onError((Object error, StackTrace stack) {
        _known.remove(scope);
        Error.throwWithStackTrace(error, stack);
      });
}
