class SubtitleSyncGlitch {
  int _revision = 0;
  int _pending = 0;

  void invalidate() => _revision++;

  Future<void> select(Future<void> Function() apply) async {
    invalidate();
    _pending++;
    try {
      await apply();
    } finally {
      _pending--;
      invalidate();
    }
  }

  Future<T?> read<T>(
    Future<T> Function() read, {
    required bool Function() ready,
  }) async {
    if (_pending != 0 || !ready()) return null;
    final revision = _revision;
    final value = await read();
    if (_pending != 0 || revision != _revision || !ready()) return null;
    return value;
  }
}
