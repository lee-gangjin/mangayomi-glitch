import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/services/wireguard/exit_error_glitch.dart';
import 'package:mangayomi/services/wireguard/exit_route_glitch.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/l10n/l10n_delegates.dart';
import 'package:mangayomi/modules/widgets/error_state.dart';
import 'package:mangayomi/utils/error_toast.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('other errors pass through unchanged', () {
    expect(exitErrorTextGlitch(null), isNull);
    expect(exitErrorTextGlitch('SocketException: x'), 'SocketException: x');
  });

  test('a toast names the exit node on one line', () {
    expect(
      errorToastMessage(
        ExitUnavailableGlitch('node:home', 'its tunnel is not running'),
      ),
      'Exit node home is not connected.',
    );
    expect(
      errorToastMessage(
        'Exception: ${ExitUnavailableGlitch('assistant', 'x')}\n#0 frame',
      ),
      'Exit node Glitch Assistant is not connected.',
    );
  });

  for (final (locale, text) in [
    ('en', 'Exit node home is not connected.\nits tunnel is not running'),
    ('ko', '출구 노드 home에 연결되지 않았습니다.\nits tunnel is not running'),
  ]) {
    testWidgets('error state names the exit node ($locale)', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: Locale(locale),
          home: ErrorState(
            detail:
                '${ExitUnavailableGlitch('node:home', 'its tunnel is not running')}',
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(text), findsOneWidget);
    });
  }
}
