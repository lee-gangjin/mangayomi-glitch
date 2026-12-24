import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/l10n/l10n_delegates.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/modules/more/settings/player/player_audio_screen.dart';
import 'package:mangayomi/repositories/db.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  late Directory dir;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await Isar.initializeIsarCore(download: true);
  });

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('slider_save');
    isar = await Isar.open(
      [SettingsSchema, SourceSchema],
      directory: dir.path,
      inspector: false,
    );
    isar.writeTxnSync(() => isar.settings.putSync(Settings()));
  });

  tearDown(() async {
    settingsRepository.forget();
    await isar.close();
    dir.deleteSync(recursive: true);
  });

  testWidgets('a slider saves when the drag ends', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const PlayerAudioScreen(),
        ),
      ),
    );
    int? saved() => isar.settings.getSync(227)!.volumeBoostCap;
    double shown() => tester.widget<Slider>(find.byType(Slider).first).value;
    final before = saved();
    final start = shown();

    final drag = await tester.startGesture(
      tester.getCenter(find.byType(Slider).first),
    );
    await tester.pump();
    for (var i = 0; i < 5; i++) {
      await drag.moveBy(const Offset(20, 0));
      await tester.pump();
    }
    expect(shown(), isNot(start));
    expect(saved(), before);

    await drag.up();
    await tester.pump();
    expect(saved(), shown().round());
  });
}
