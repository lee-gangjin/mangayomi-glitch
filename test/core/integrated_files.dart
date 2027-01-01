import 'dart:convert';
import 'dart:io';

Iterable<File> integratedFiles() {
  final rows = jsonDecode(
    File('docs/architecture/glitch-integration-map.json').readAsStringSync(),
  ) as List;
  return {
    for (final row in rows) row['after'] as String,
    for (final row in rows)
      ...((row['additional'] as List?) ?? const []).cast<String>(),
    for (final directory in Directory('lib').listSync().whereType<Directory>())
      for (final file in directory.listSync(recursive: true).whereType<File>())
        if (file.path.endsWith('.dart')) file.path,
  }.map(File.new);
}
