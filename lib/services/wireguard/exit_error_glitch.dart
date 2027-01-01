import 'package:flutter/widgets.dart';
import 'package:mangayomi/core/navigation/app_navigator.dart';
import 'package:mangayomi/services/wireguard/exit_route_glitch.dart';
import 'package:mangayomi/utils/locale_glitch.dart';

final _unavailable = RegExp(r'Exit "(.+?)" is unavailable: ([^\n]*)');

String exitLabelGlitch(String exit, bool ko) => exit == exitAssistantGlitch
    ? (ko ? '글리치 어시스턴트' : 'Glitch Assistant')
    : exit.startsWith(exitNodePrefixGlitch)
    ? exit.substring(exitNodePrefixGlitch.length)
    : exit;

String? exitErrorTextGlitch(String? text, [BuildContext? context]) {
  final match = text == null ? null : _unavailable.firstMatch(text);
  if (match == null) return text;
  final ko = (context ?? navigatorKey.currentContext)?.koGlitch ?? false;
  final name = exitLabelGlitch(match[1]!, ko);
  return '${ko ? '출구 노드 $name에 연결되지 않았습니다.' : 'Exit node $name is not connected.'}\n${match[2]}';
}
