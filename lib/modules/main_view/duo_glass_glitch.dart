import 'package:shiori/shiori.dart';
import 'package:mangayomi/modules/main_view/widgets/nav_badges.dart';
import 'package:material_ui/material_ui.dart';

class DuoGlassTabGlitch {
  const DuoGlassTabGlitch({required this.code, required this.label});

  final int code;
  final String label;

  Map<String, Object> toMap() => {'code': code, 'label': label};
}

final duoBackCodeGlitch = Symbols.chevron_left_rounded.codePoint;
const duoTurnIconsGlitch = [
  Symbols.keyboard_arrow_up_rounded,
  Symbols.keyboard_arrow_down_rounded,
  Symbols.menu_rounded,
];
final duoTurnCodesGlitch = [
  for (final icon in duoTurnIconsGlitch) icon.codePoint,
];

List<String> duoTurnLabelsGlitch(bool ko) => ko
    ? const ['이전 페이지', '다음 페이지', '메뉴']
    : const ['Previous page', 'Next page', 'Menu'];

int duoGlassCodeGlitch(Widget icon) => switch (icon) {
  Icon(icon: final data?) => data.codePoint,
  Tooltip(child: final inner?) => duoGlassCodeGlitch(inner),
  UpdatesBadgeWidget(icon: final inner) => duoGlassCodeGlitch(inner),
  ExtensionBadgeWidget(icon: final inner) => duoGlassCodeGlitch(inner),
  _ => 0,
};
