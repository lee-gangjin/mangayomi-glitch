import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:mangayomi/modules/more/settings/live_sync_glitch.dart';
import 'package:mangayomi/services/live_sync/account_glitch.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/l10n/l10n_delegates.dart';
import 'package:mangayomi/modules/more/settings/appearance/providers/theme_provider.dart';
import 'package:mangayomi/providers/storage_provider.dart';
import 'package:mangayomi/repositories/db.dart';

class _LoopbackOnly extends http.BaseClient {
  final inner = http.Client();
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    if (request.url.host != 'localhost' || request.url.port != 18782) {
      throw http.ClientException(
        'Only the isolated localhost fixture is allowed',
      );
    }
    return inner.send(request);
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  isar = await StorageProvider().initDB(null);
  debugPrint(
    'LIVESYNC_PASSKEY_TEST_ENV ${Platform.environment.containsKey('FLUTTER_TEST')}',
  );
  runApp(
    ProviderScope(
      overrides: [
        liveSyncApiProviderGlitch.overrideWithValue(
          LiveSyncApiGlitch(_LoopbackOnly()),
        ),
      ],
      child: const _App(),
    ),
  );
}

class _App extends ConsumerWidget {
  const _App();
  @override
  Widget build(BuildContext context, WidgetRef ref) => MaterialApp(
    theme: ref.watch(lightThemeProvider),
    locale: const Locale('en'),
    localizationsDelegates: appLocalizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: const LiveSyncScreenGlitch(),
  );
}
