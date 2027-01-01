import 'package:mangayomi/utils/locale_glitch.dart';
import 'package:shiori/shiori.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/eval/model/m_bridge.dart';

export 'package:mangayomi/eval/model/m_bridge.dart' show botToast;

void toastSaveFailedGlitch(BuildContext context) {
  final ko = context.koGlitch;
  botToast(ko ? '설정을 저장하지 못했습니다.' : 'Could not save settings.', second: 4);
}

Widget toastSpinnerGlitch(BuildContext context) => const ShioriLoading.inline();
