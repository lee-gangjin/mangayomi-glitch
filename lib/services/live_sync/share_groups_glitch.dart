import 'package:mangayomi/services/live_sync/account_glitch.dart';
import 'package:mangayomi/services/live_sync/app_settings_glitch.dart';

class LiveSyncShareGroupGlitch {
  const LiveSyncShareGroupGlitch(
    this.id,
    this.ko,
    this.en,
    this.keys, {
    this.e2ee = false,
  });
  final String id, ko, en;
  final List<String> keys;
  final bool e2ee;
  String label(bool korean) => korean ? ko : en;
}

class LiveSyncShareSectionGlitch {
  const LiveSyncShareSectionGlitch(this.ko, this.en, this.groups);
  final String ko, en;
  final List<LiveSyncShareGroupGlitch> groups;
  String label(bool korean) => korean ? ko : en;
}

const liveSyncShareSectionsGlitch = [
  LiveSyncShareSectionGlitch('일반 · 보관함', 'General · Library', [
    LiveSyncShareGroupGlitch(
      'library_schedule',
      '자동 보관함 갱신',
      'Automatic library updates',
      ['library_schedule'],
    ),
    LiveSyncShareGroupGlitch(
      'library_update',
      '보관함 동시 갱신',
      'Parallel library updates',
      ['library_update'],
    ),
    LiveSyncShareGroupGlitch(
      'client.library_update_hide_toast',
      '보관함 갱신 알림 끄기',
      'Hide library update notifications',
      ['client.library_update_hide_toast'],
    ),
    LiveSyncShareGroupGlitch(
      'client.library_update_refresh_on_open',
      '시리즈 열람 시 갱신',
      'Refresh when opening a series',
      ['client.library_update_refresh_on_open'],
    ),
    LiveSyncShareGroupGlitch(
      'hide_recommendations_and_related',
      '추천·관련 항목 숨기기',
      'Hide recommendations and related works',
      ['hide_recommendations_and_related'],
    ),
    LiveSyncShareGroupGlitch(
      'client.hide_chapter_number_notice',
      '회차 번호 인식 알림 숨기기',
      'Hide chapter number notice',
      ['client.hide_chapter_number_notice'],
    ),
  ]),
  LiveSyncShareSectionGlitch('일반 · 네트워크', 'General · Network', [
    LiveSyncShareGroupGlitch(
      'network_settings',
      'DNS·프록시·사용자 에이전트',
      'DNS, proxy and user agent',
      ['network_settings'],
    ),
    LiveSyncShareGroupGlitch(
      'sni_fragmentation',
      'SNI 분할',
      'SNI fragmentation',
      ['sni_fragmentation'],
    ),
    LiveSyncShareGroupGlitch(
      'ignore_certificate_errors',
      '인증서 오류 무시',
      'Ignore certificate errors',
      ['ignore_certificate_errors'],
    ),
    LiveSyncShareGroupGlitch(
      'extension_exit',
      '확장별 출구 노드',
      'Extension routes',
      ['extension_exit'],
    ),
  ]),
  LiveSyncShareSectionGlitch('일반', 'General', [
    LiveSyncShareGroupGlitch(
      'general_settings',
      '추천 가중치·내비게이션 안내',
      'Recommendation weights and navigation hints',
      ['general_settings'],
    ),
  ]),
  LiveSyncShareSectionGlitch('모양', 'Appearance', [
    LiveSyncShareGroupGlitch(
      'appearance_settings',
      '테마·인터페이스·날짜',
      'Theme, interface and dates',
      ['appearance_settings'],
    ),
    LiveSyncShareGroupGlitch('navigation_settings', '내비게이션', 'Navigation', [
      'navigation_settings',
    ]),
    LiveSyncShareGroupGlitch(
      'navigation_badge',
      '업데이트 배지 표시',
      'Show updates badge',
      ['navigation_badge'],
    ),
  ]),
  LiveSyncShareSectionGlitch('보안', 'Security', [
    LiveSyncShareGroupGlitch(
      'security_settings',
      '알림 내용 숨기기',
      'Hide notification content',
      ['security_settings'],
    ),
  ]),
  LiveSyncShareSectionGlitch('읽기 및 시청 · 리더', 'Reading and watching · Reader', [
    LiveSyncShareGroupGlitch('reader_settings', '리더', 'Reader', [
      'reader_settings',
    ]),
    LiveSyncShareGroupGlitch(
      'reader_keys',
      '입력·페이지 전환',
      'Input and page transitions',
      ['reader_keys'],
    ),
    LiveSyncShareGroupGlitch(
      'extension_reading',
      '확장별 읽기 모드',
      'Extension reading modes',
      ['extension_reading'],
    ),
  ]),
  LiveSyncShareSectionGlitch(
    '읽기 및 시청 · 소설 리더',
    'Reading and watching · Novel reader',
    [
      LiveSyncShareGroupGlitch(
        'novel_reader_settings',
        '소설 리더',
        'Novel reader',
        ['novel_reader_settings'],
      ),
      LiveSyncShareGroupGlitch(
        'novel_defaults',
        '왼쪽에서 오른쪽으로',
        'Left to right',
        ['novel_defaults'],
      ),
    ],
  ),
  LiveSyncShareSectionGlitch(
    '읽기 및 시청 · 플레이어',
    'Reading and watching · Player',
    [
      LiveSyncShareGroupGlitch('player_settings', '플레이어', 'Player', [
        'player_settings',
      ]),
      LiveSyncShareGroupGlitch(
        'video_enhance',
        '화면 표시·탐색',
        'Overlay and seeking',
        ['video_enhance'],
      ),
    ],
  ),
  LiveSyncShareSectionGlitch(
    '읽기 및 시청 · 업스케일',
    'Reading and watching · Upscale',
    [
      LiveSyncShareGroupGlitch(
        'title_upscale',
        '작품별 업스케일',
        'Per-title upscale',
        ['title_upscale'],
      ),
    ],
  ),
  LiveSyncShareSectionGlitch(
    '읽기 및 시청 · 다운로드',
    'Reading and watching · Downloads',
    [
      LiveSyncShareGroupGlitch('download_settings', '다운로드', 'Downloads', [
        'download_settings',
      ]),
    ],
  ),
  LiveSyncShareSectionGlitch('소스 및 서비스 · 탐색', 'Sources and services · Browse', [
    LiveSyncShareGroupGlitch(
      'browse_settings',
      '탐색·저장소',
      'Browse and repositories',
      ['browse_settings'],
    ),
    LiveSyncShareGroupGlitch(
      'installed_extensions',
      '설치된 확장',
      'Installed extensions',
      ['installed_extensions'],
    ),
    LiveSyncShareGroupGlitch(
      'extension_preferences',
      '확장기능 변수',
      'Extension preferences',
      ['extension_preferences'],
    ),
  ]),
  LiveSyncShareSectionGlitch(
    '소스 및 서비스 · 트래킹',
    'Sources and services · Tracking',
    [
      LiveSyncShareGroupGlitch(
        'tracking_settings',
        '읽은 후 진행도 갱신',
        'Update progress after reading',
        ['tracking_settings'],
      ),
    ],
  ),
  LiveSyncShareSectionGlitch('AI', 'AI', [
    LiveSyncShareGroupGlitch('ai_api', 'AI 키', 'AI keys', [
      'ai_api',
    ], e2ee: true),
    LiveSyncShareGroupGlitch('ai_models', '모델·지침', 'Models and instructions', [
      'ai_models',
    ]),
    LiveSyncShareGroupGlitch('page_translate', '번역', 'Translation', [
      'page_translate',
    ]),
    LiveSyncShareGroupGlitch('title_ocr', '작품별 번역', 'Per-title translation', [
      'title_ocr',
    ]),
    LiveSyncShareGroupGlitch('assistant', '글리치 어시스턴트', 'Glitch Assistant', [
      'assistant',
    ], e2ee: true),
  ]),
  LiveSyncShareSectionGlitch('보관함', 'Library', [
    LiveSyncShareGroupGlitch(
      'library_settings',
      '표시·정렬·배지',
      'Display, sorting and badges',
      ['library_settings'],
    ),
  ]),
  LiveSyncShareSectionGlitch('데이터 및 저장소', 'Data and storage', [
    LiveSyncShareGroupGlitch(
      'storage_settings',
      '시작 시 회차 캐시 삭제',
      'Clear chapter cache on launch',
      ['storage_settings'],
    ),
  ]),
  LiveSyncShareSectionGlitch('정보', 'About', [
    LiveSyncShareGroupGlitch(
      'update_settings',
      '앱 업데이트 확인',
      'Check for app updates',
      ['update_settings'],
    ),
  ]),
  LiveSyncShareSectionGlitch('확장', 'Extensions', [
    LiveSyncShareGroupGlitch(
      'extension_cookies',
      '확장 쿠키',
      'Extension cookies',
      ['extension_cookies'],
      e2ee: true,
    ),
  ]),
];

final liveSyncShareGroupsGlitch = [
  for (final section in liveSyncShareSectionsGlitch) ...section.groups,
];

extension LiveSyncSharedSettingSupportGlitch on LiveSyncAccountGlitch {
  bool supportsSharedSettingGlitch(String key) => switch (key) {
    'video_enhance' => supportsClientSettings,
    'extension_preferences' => supportsExtensionPreferences,
    'manga_upscale' => supportsMangaUpscale,
    'hide_recommendations_and_related' => supportsDetailVisibility,
    'library_update' => supportsLibraryUpdate,
    'extension_upscale' => supportsExtensionUpscale,
    'extension_reading' => supportsExtensionReading,
    'reader_keys' => supportsReaderKeys,
    'title_ocr' || 'title_upscale' => supportsTitleReaderSettings,
    'page_translate' => supportsPageTranslate,
    'remote_upscale' => supportsRemoteUpscale,
    'ai_api' ||
    'ai_models' ||
    'assistant' ||
    'extension_cookies' => supportsClientSettings,
    _ when key.startsWith('client.') => supportsClientSettings,
    _ when liveSyncSettings2GroupsGlitch.contains(key) => supportsSettings2,
    _ when liveSyncExtendedSettingGroupsGlitch.contains(key) =>
      supportsExtendedSettings,
    _ when liveSyncSettingGroupsGlitch.contains(key) => supportsSettingsGroups,
    _ => true,
  };
}
