import 'package:mangayomi/glitch/utils/repository_labels_glitch.dart'; // GLITCH
import 'package:mangayomi/glitch/services/extension_repositories_glitch.dart'; // GLITCH
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/eval/model/m_bridge.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/repositories/source_repository.dart';
import 'package:mangayomi/services/extension_update.dart';
import 'package:mangayomi/modules/more/settings/browse/providers/browse_state_provider.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/services/fetch_item_sources.dart';
import 'package:mangayomi/utils/error_toast.dart';
import 'package:mangayomi/services/external_browser.dart';

/// How many sources each repository offers, by its index URL; follows the
/// sources as a refresh adds or drops some.
final repoSourceCountsProvider =
    StreamProvider.family<Map<String?, int>, ItemType>((ref, itemType) {
      return sourceRepository.watchByItemType(itemType).map((sources) {
        final counts = <String?, int>{};
        for (final source in sources) {
          final url = source.repo?.jsonUrl;
          counts[url] = (counts[url] ?? 0) + 1;
        }
        return counts;
      });
    });

class SourceRepositories extends ConsumerStatefulWidget {
  final ItemType itemType;
  const SourceRepositories({required this.itemType, super.key});

  @override
  ConsumerState<SourceRepositories> createState() => _SourceRepositoriesState();
}

class _SourceRepositoriesState extends ConsumerState<SourceRepositories> {
  List<Repo> _entries = [];
  bool isRefreshing = false;

  Future<void> _launchInBrowser(Uri url) async {
    if (!await ExternalBrowser.open(url.toString())) {
      throw 'Could not launch $url';
    }
  }

  /// The repository's name, or the last part of its URL when it has none.
  String _name(Repo repo) {
    // GLITCH
    final name = repo.name;
    if (name != null && name.isNotEmpty && !name.endsWith('.json')) return repoDisplayGlitch(name);
    return repoDisplayGlitch(repo.jsonUrl ?? '');
  }

  Future<void> _refresh() async {
    setState(() => isRefreshing = true);
    // GLITCH
    try {
      await Future.wait([
        for (final type in ItemType.values)
          ref.refresh(
            fetchItemSourcesListProvider(
              id: null,
              reFresh: true,
              itemType: type,
            ).future,
          ),
      ]);
    } finally {
      if (mounted) setState(() => isRefreshing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final repositories = ref.watch(
      extensionsRepoStateProvider(widget.itemType),
    );
    _entries = repositories;
    // GLITCH
    final sourceCounts = <String, int>{};
    for (final type in ItemType.values) {
      final counts = ref.watch(repoSourceCountsProvider(type)).asData?.value;
      counts?.forEach((url, count) {
        final key = repoKeyGlitch(url);
        sourceCounts[key] = (sourceCounts[key] ?? 0) + count;
      });
    }
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.repositoriesGlitch), // GLITCH
        actions: [
          if (isRefreshing)
            const Padding(
              padding: EdgeInsets.all(ShioriSpace.s16),
              child: ShioriLoading.inline(),
            )
          else
            IconButton(
              tooltip: l10n.refresh,
              onPressed: _refresh,
              icon: const Icon(Symbols.refresh_rounded),
            ),
        ],
      ),
      body: repositories.isEmpty
          ? ShioriEmptyState(
              icon: Symbols.source_rounded,
              title: l10n.empty_extensions_repo,
              actionLabel: l10n.add_extensions_repo,
              onAction: () => _showAddRepoDialog(context),
            )
          : ListView.builder(
              padding: const EdgeInsets.only(bottom: ShioriSpace.s48 * 2),
              itemCount: repositories.length,
              itemBuilder: (context, index) {
                final repo = repositories[index];
                final isHidden = repo.hidden ?? false;
                final count = sourceCounts[repoKeyGlitch(repo.jsonUrl)] ?? 0; // GLITCH
                return ShioriListRow(
                  leading: const Icon(
                    Symbols.source_rounded,
                    key: Key('repository-icon'),
                  ),
                  title: _name(repo),
                  // What it brings, then where it is.
                  subtitle: [l10n.n_sources(count), repoDisplayGlitch(repo.jsonUrl ?? '')].join(' · '), // GLITCH
                  // A hidden repository's sources are left out of Browse.
                  dimmed: isHidden,
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: isHidden
                            ? l10n.show_repository
                            : l10n.hide_repository,
                        isSelected: !isHidden,
                        onPressed: () => ref
                            .read(
                              extensionsRepoStateProvider(widget.itemType)
                                  .notifier,
                            )
                            .setVisibility(repo, !isHidden),
                        icon: Icon(
                          isHidden
                              ? Symbols.visibility_off_rounded
                              : Symbols.visibility_rounded,
                        ),
                      ),
                      ShioriMenuButton(
                        tooltip: MaterialLocalizations.of(context)
                            .moreButtonTooltip,
                        items: [
                          if (repo.website != null && !privateRepoGlitch(repo.website)) // GLITCH
                            ShioriMenuItem(
                              label: l10n.open_in_browser,
                              icon: Symbols.open_in_new_rounded,
                              onSelected: () =>
                                  _launchInBrowser(Uri.parse(repo.website!)),
                            ),
                          if (repo.jsonUrl != null && !privateRepoGlitch(repo.jsonUrl)) // GLITCH
                            ShioriMenuItem(
                              label: MaterialLocalizations.of(context)
                                  .copyButtonLabel,
                              icon: Symbols.content_copy_rounded,
                              onSelected: () => Clipboard.setData(
                                ClipboardData(text: repo.jsonUrl!),
                              ),
                            ),
                          null,
                          ShioriMenuItem(
                            label: MaterialLocalizations.of(context)
                                .deleteButtonTooltip,
                            icon: Symbols.delete_rounded,
                            destructive: true,
                            onSelected: () => _removeRepo(repo),
                          ),
                        ],
                      ),
                    ],
                  ),
                );
              },
            ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _showAddRepoDialog(context),
        icon: const Icon(Symbols.add_rounded),
        label: Text(l10n.add),
      ),
    );
  }

  /// #774: when a repo is removed, drop its *not-installed* sources so they
  /// don't linger as placeholders with a dead install button. Installed
  /// sources (non-empty [Source.sourceCode]) are kept so users don't lose them.
  ///
  /// The address is compared as [isSameRepo] does: a trailing slash or a
  /// capital letter left the listings behind.
  Future<void> _removeOrphanSources(Repo removedRepo) async {
    if (removedRepo.jsonUrl == null) return;
    final orphanIds = ItemType.values.expand(sourceRepository.getByItemType) // GLITCH
        .where(
          (s) =>
              isSameRepo(s.repo, removedRepo) &&
              s.isAdded != true && // GLITCH
              (s.sourceCode?.isEmpty ?? true),
        )
        .map((s) => s.id!)
        .toList();
    if (orphanIds.isNotEmpty) {
      await sourceRepository.deleteAll(orphanIds);
    }
  }

  Future<void> _removeRepo(Repo removedRepo) async {
    final l10n = context.l10n;
    final confirmed = await showShioriConfirm(
      context,
      title: l10n.remove_extensions_repo,
      message: _name(removedRepo),
      confirmLabel: l10n.remove,
      destructive: true,
    );
    if (!confirmed) return;
    final repos = ref
        .read(extensionsRepoStateProvider(widget.itemType))
        .where((r) => r != removedRepo)
        .toList();
    await ref
        .read(extensionsRepoStateProvider(widget.itemType).notifier)
        .set(repos);
    await _removeOrphanSources(removedRepo);
  }

  bool _contains(String url) => _entries.any((r) => repoKeyGlitch(r.jsonUrl) == repoKeyGlitch(url)); // GLITCH

  Future<void> _showAddRepoDialog(BuildContext context) async {
    bool isLoading = false;
    final controller = TextEditingController();
    await showDialog(
      context: context,
      builder: (context) {
        return SizedBox(
          child: StatefulBuilder(
            builder: (context, setState) {
              final l10n = context.l10n;
              return ShioriDialog(
                title: l10n.add_extensions_repo,
                content: TextFormField(
                  controller: controller,
                  // On Android TV, don't autofocus: it instantly pops the
                  // full-screen leanback keyboard over the dialog before the
                  // user can even see the Cancel/Add buttons. Let them navigate
                  // to the field and open the keyboard with select instead.
                  // Phones keep autofocus for the usual ready-to-type flow.
                  autofocus: !isTv,
                  keyboardType: TextInputType.url,
                  onChanged: (value) => setState(() {}),
                  validator: (value) {
                    if (value == null || value.trim().isEmpty) {
                      return l10n.url_cannot_be_empty;
                    }
                    try {
                      final uri = Uri.parse(value.trim());
                      if (!uri.isAbsolute ||
                          (uri.scheme != 'http' && uri.scheme != 'https')) {
                        return l10n.invalid_url_format;
                      }
                      final alreadyExists = _contains(value); // GLITCH
                      if (alreadyExists) {
                        return l10n.repo_already_exists;
                      }
                      return null;
                    } catch (e) {
                      return l10n.invalid_url_format;
                    }
                  },
                  autovalidateMode: AutovalidateMode.onUserInteraction,
                  decoration: InputDecoration(
                    labelText: l10n.url,
                    hintText: l10n.repo_url, // GLITCH
                  ),
                ),
                actions: [
                  ShioriButton.quiet(
                    label: l10n.cancel,
                    onPressed: () => Navigator.pop(context),
                  ),
                  StatefulBuilder(
                    builder: (context, setState) {
                      final text = controller.text.trim();
                      final alreadyExists = _contains(text); // GLITCH
                      final isValid =
                          text.isNotEmpty &&
                          !alreadyExists &&
                          validRepoUrlGlitch(text); // GLITCH
                      if (isLoading) {
                        return const Padding(
                          padding: EdgeInsets.all(ShioriSpace.s8),
                          child: ShioriLoading.inline(),
                        );
                      }
                      return ShioriButton(
                        label: l10n.add,
                        onPressed: !isValid
                            ? null
                            : () async {
                                setState(() => isLoading = true);
                                try {
                                  // GLITCH
                                  final repo = await ref.read(
                                    getRepoInfosProvider(jsonUrl: text).future,
                                  );
                                  if (repo == null) {
                                    if (context.mounted) {
                                      setState(() => isLoading = false);
                                    }
                                    botToast(l10n.unsupported_repo);
                                    return;
                                  }
                                  // GLITCH
                                  if (!mounted || !context.mounted) return;
                                  final provider = extensionsRepoStateProvider(widget.itemType);
                                  final repoNotifier = ref.read(provider.notifier);
                                  final currentRepos = ref.read(provider);
                                  final isDuplicate = _contains(repo.jsonUrl ?? text);
                                  if (isDuplicate) {
                                    setState(() => isLoading = false);
                                    botToast(l10n.repo_already_exists);
                                    return;
                                  }
                                  await repoNotifier.set([
                                    ...currentRepos,
                                    repo,
                                  ]);
                                  botToast(l10n.repo_added);
                                } catch (e, s) {
                                  if (context.mounted) {
                                    setState(() => isLoading = false);
                                  }
                                  toastError(
                                    e.runtimeType, // GLITCH
                                    stack: s,
                                    source: 'sourceRepositories',
                                  );
                                  return;
                                }

                                if (context.mounted) {
                                  Navigator.pop(context);
                                }
                              },
                      );
                    },
                  ),
                ],
              );
            },
          ),
        );
      },
    );
    controller.dispose();
  }
}
