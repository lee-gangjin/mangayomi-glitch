final _proxyPath = RegExp(
  r'/(image/[0-9a-f]{64}|video/[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}(?:\.[a-z0-9]{1,8})?)$',
);

bool transientMihonGlitch(Uri uri) =>
    uri.isScheme('mihon-page') ||
    (!uri.hasScheme && uri.path.isNotEmpty) ||
    _proxyPath.hasMatch(uri.path);
