import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/modules/webview/webview_exit_gate_glitch.dart';

void main() {
  test('a WebView takes the exit of the source it was opened for', () {
    const choices = {1: 'assistant', 2: 'node:a'};
    String? base(int id) =>
        {1: 'https://one.test/path', 2: 'https://www.two.test'}[id];
    String? exit(Map<String, dynamic> data) =>
        webviewExitForGlitch(data, choices: choices, baseUrl: base);
    expect(exit({'url': 'https://x.test', 'sourceId': '2'}), 'node:a');
    expect(exit({'url': 'https://one.test', 'sourceId': '3'}), isNull);
    expect(exit({'url': 'https://cdn.one.test/a'}), 'assistant');
    expect(exit({'url': 'https://two.test/a'}), 'node:a');
    expect(exit({'url': 'https://notone.test/a'}), isNull);
    expect(exit({'url': 'not a url'}), isNull);
    expect(
      webviewExitForGlitch(
        {'url': 'https://one.test'},
        choices: const {},
        baseUrl: (_) => throw StateError('unused'),
      ),
      isNull,
    );
  });
}
