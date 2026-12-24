import 'package:mangayomi/l10n/generated/app_localizations.dart';

extension RepositoryLabelsGlitch on AppLocalizations {
  String get repositoriesGlitch =>
      localeName.startsWith('ko') ? '확장 프로그램 저장소' : 'Extension repositories';

  String get repositoryIntroGlitch => localeName.startsWith('ko')
      ? '만화·애니·소설에 같은 저장소 주소를 한 번만 등록합니다. 등록한 뒤 탐색에서 원하는 확장 프로그램을 설치합니다.'
      : 'Add each repository address once for manga, anime and novels. Then install the extensions you want in Browse.';
}
