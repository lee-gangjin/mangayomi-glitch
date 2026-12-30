import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
part 'general_state_provider.g.dart';

@riverpod
class CustomDnsState extends _$CustomDnsState {
  @override
  String build() {
    return settingsRepository.current.customDns ?? "";
  }

  void set(String value) {
    state = value;
    settingsRepository.update((s) => s.customDns = value);
  }
}

@riverpod
class UserAgentState extends _$UserAgentState {
  @override
  String build() {
    return settingsRepository.current.userAgent!;
  }

  void set(String value) {
    state = value;
    settingsRepository.update((s) => s.userAgent = value);
  }
}

@riverpod
class AutoLibraryUpdateIntervalState extends _$AutoLibraryUpdateIntervalState {
  @override
  int build() {
    return settingsRepository.current.autoLibraryUpdateInterval ?? 0;
  }

  void set(int value) {
    state = value;
    settingsRepository.update((s) => s.autoLibraryUpdateInterval = value);
  }
}

@riverpod
class AutoLibraryUpdateWifiOnlyState extends _$AutoLibraryUpdateWifiOnlyState {
  @override
  bool build() {
    return settingsRepository.current.autoLibraryUpdateWifiOnly ?? true;
  }

  void set(bool value) {
    state = value;
    settingsRepository.update((s) => s.autoLibraryUpdateWifiOnly = value);
  }
}

@riverpod
class LibraryUpdateSkipCompletedState
    extends _$LibraryUpdateSkipCompletedState {
  @override
  bool build() {
    return settingsRepository.current.libraryUpdateSkipCompleted ?? false;
  }

  void set(bool value) {
    state = value;
    settingsRepository.update((s) => s.libraryUpdateSkipCompleted = value);
  }
}

@riverpod
class LibraryUpdateSkipUnreadState extends _$LibraryUpdateSkipUnreadState {
  @override
  bool build() {
    return settingsRepository.current.libraryUpdateSkipUnread ?? false;
  }

  void set(bool value) {
    state = value;
    settingsRepository.update((s) => s.libraryUpdateSkipUnread = value);
  }
}

@riverpod
class LibraryUpdateSkipNotStartedState
    extends _$LibraryUpdateSkipNotStartedState {
  @override
  bool build() {
    return settingsRepository.current.libraryUpdateSkipNotStarted ?? false;
  }

  void set(bool value) {
    state = value;
    settingsRepository.update((s) => s.libraryUpdateSkipNotStarted = value);
  }
}
