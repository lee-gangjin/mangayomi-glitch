import 'package:mangayomi/services/http/sni_webview_proxy_glitch.dart';
import 'package:mangayomi/services/wireguard/exit_store_glitch.dart';
import 'package:mangayomi/repositories/source_repository.dart';
import 'package:shiori/shiori.dart';
import 'package:mangayomi/services/wireguard/exit_error_glitch.dart';
import 'package:material_ui/material_ui.dart';

String? _storedBaseUrl(int id) => sourceRepository.getById(id)?.baseUrl;

String? webviewExitForGlitch(
  Map<String, dynamic> data, {
  Map<int, String>? choices,
  String? Function(int sourceId) baseUrl = _storedBaseUrl,
}) {
  choices ??= SourceExitGlitch.current;
  if (choices.isEmpty) return null;
  final id = int.tryParse('${data['sourceId']}');
  if (id != null) return choices[id];
  final host = Uri.tryParse('${data['url']}')?.host ?? '';
  if (host.isEmpty) return null;
  for (final entry in choices.entries) {
    final base = Uri.tryParse(baseUrl(entry.key) ?? '')?.host ?? '';
    if (base.isNotEmpty &&
        (host == base || host.endsWith('.$base') || base.endsWith('.$host'))) {
      return entry.value;
    }
  }
  return null;
}

class WebviewExitGateGlitch extends StatefulWidget {
  const WebviewExitGateGlitch({
    super.key,
    required this.data,
    required this.child,
  });

  final Map<String, dynamic> data;
  final Widget child;

  @override
  State<WebviewExitGateGlitch> createState() => _WebviewExitGateGlitchState();
}

class _WebviewExitGateGlitchState extends State<WebviewExitGateGlitch> {
  late final String? _exit = webviewExitForGlitch(widget.data);
  late final Future<void>? _acquired = _exit == null
      ? null
      : acquireWebviewExitGlitch(_exit);

  @override
  void dispose() {
    _acquired?.then((_) => releaseWebviewExitGlitch(), onError: (_) {});
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final acquired = _acquired;
    if (acquired == null) return widget.child;
    return FutureBuilder<void>(
      future: acquired,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.done &&
            !snapshot.hasError) {
          return widget.child;
        }
        return Scaffold(
          appBar: AppBar(),
          body: Center(
            child: snapshot.hasError
                ? Text(
                    exitErrorTextGlitch('${snapshot.error}', context) ??
                        '${snapshot.error}',
                    textAlign: TextAlign.center,
                  )
                : const ShioriLoading(),
          ),
        );
      },
    );
  }
}
