// HTTP transport for the sync-server's `/api/sync/v1` protocol. See
// docs/sync_api.md in the sync-server repo for the wire contract this
// implements: one combined endpoint, incremental (only what changed since
// `since`), newest-write-wins per row by `updatedAt`, deletions sent as an
// explicit list rather than inferred from what's missing from a response.
//
// Deliberately knows nothing about Isar or Riverpod - it only turns
// (server, token, body) into a decoded JSON response or a refusal, so it can be
// exercised without a database or a widget tree.
import 'dart:isolate'; // GLITCH
import 'dart:typed_data';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:mangayomi/services/sync/sync_transport.dart';
import 'package:mangayomi/utils/error_toast.dart';

class SyncApiClient {
  SyncApiClient(this._http);

  final http.Client _http;

  /// The highest protocol version this build speaks. Sent nowhere - the
  /// server advertises what it supports via GET /api/version and this is
  /// just checked against that list.
  static const supportedProtocolVersion = '1';

  Future<bool> checkVersion(String server) async {
    try {
      final response = await _http
          .get(Uri.parse('$server/api/version'))
          .timeout(const Duration(seconds: 10));
      if (response.statusCode != 200) return false;
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      final supported = (body['supported'] as List?)?.cast<String>() ?? [];
      return supported.contains(supportedProtocolVersion);
    } catch (error, stackTrace) {
      recordError(error, stack: stackTrace, source: 'sync_api_client');
      return false;
    }
  }

  /// Throws [SyncRefused] for any answer but 200, with the server's reason.
  Future<Map<String, dynamic>> postSync(
    String server,
    String accessToken,
    Map<String, dynamic> body,
  ) async {
    // GLITCH
    final rows = body.values.whereType<List>().fold<int>(
      0,
      (count, list) => count + list.length,
    );
    Uint8List encode() => utf8.encode(jsonEncode(body));
    final encoded = rows < 200 ? encode() : await Isolate.run(encode);
    final response = await _http.post(
      Uri.parse('$server/api/sync/v1'),
      headers: {
        'Content-Type': 'application/json',
        'Cookie': 'id=$accessToken',
      },
      body: encoded, // GLITCH
    );
    if (response.statusCode != 200) {
      throw SyncRefused.fromBody(response.statusCode, response.bodyBytes);
    }
    // GLITCH
    return _decode(response.bodyBytes);
  }

  static Future<Map<String, dynamic>> _decode(Uint8List bytes) async {
    Map<String, dynamic> decode() =>
        jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
    return bytes.length < 32 * 1024 ? decode() : Isolate.run(decode);
  }

  Map<String, String?>? decodeCursors(Object? raw) {
    if (raw is! Map) return null;
    return raw.map((key, value) => MapEntry(key as String, value as String?));
  }
}
