import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/glitch/services/upscale/upscale_engine_glitch.dart'
    show UpscaleStageGlitch;
import 'package:mangayomi/services/reader/u_chap_data_preload.dart';
import 'package:shiori/shiori.dart';

import 'translate_status_glitch.dart';
import 'upscale_status_glitch.dart';

typedef UpscaleReportGlitch = ({
  String label,
  bool downloaded,
  UpscaleStageGlitch? stage,
});

class SpreadReportsGlitch<T extends Object> extends ChangeNotifier {
  final _values = Map<UChapDataPreload, (Object, T)>.identity();
  bool _scheduled = false;

  T? operator [](UChapDataPreload page) => _values[page]?.$2;

  void report(Object owner, UChapDataPreload page, T? value) {
    final old = _values[page];
    if (value == null) {
      if (old?.$1 != owner) return;
      _values.remove(page);
    } else {
      if (old == (owner, value)) return;
      _values[page] = (owner, value);
    }
    if (_scheduled) return;
    _scheduled = true;
    scheduleMicrotask(() {
      _scheduled = false;
      notifyListeners();
    });
  }
}

final spreadUpscaleGlitch = SpreadReportsGlitch<UpscaleReportGlitch>();
final spreadTranslateGlitch = SpreadReportsGlitch<TranslateStageGlitch>();

class SpreadStatusScopeGlitch extends InheritedWidget {
  const SpreadStatusScopeGlitch({required super.child, super.key});

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SpreadStatusScopeGlitch>() !=
      null;

  @override
  bool updateShouldNotify(SpreadStatusScopeGlitch oldWidget) => false;
}

class SpreadStatusGlitch extends StatelessWidget {
  const SpreadStatusGlitch({
    required this.pages,
    required this.number,
    super.key,
  });
  final List<UChapDataPreload> pages;
  final String number;

  Widget _line(Alignment alignment, Widget? pill) => Expanded(
    child: Align(
      alignment: alignment,
      heightFactor: 1,
      child: FittedBox(fit: BoxFit.scaleDown, child: pill),
    ),
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([spreadUpscaleGlitch, spreadTranslateGlitch]),
    builder: (context, _) {
      final translate = [
        for (final page in pages) ?spreadTranslateGlitch[page],
      ];
      final upscale = [for (final page in pages) ?spreadUpscaleGlitch[page]];
      return Align(
        alignment: Alignment.bottomCenter,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            ShioriSpace.s12,
            0,
            ShioriSpace.s12,
            ShioriSpace.s8,
          ),
          child: Row(
            textDirection: TextDirection.ltr,
            spacing: ShioriSpace.s4,
            children: [
              _line(
                Alignment.centerLeft,
                translate.isEmpty
                    ? null
                    : TranslateStatusGlitch(
                        current: translate.first,
                        second: translate.elementAtOrNull(1),
                      ),
              ),
              Visibility(
                visible: false,
                maintainSize: true,
                maintainAnimation: true,
                maintainState: true,
                child: ShioriOverlayLabel(number),
              ),
              _line(
                Alignment.centerRight,
                upscale.isEmpty ? null : _upscale(upscale),
              ),
            ],
          ),
        ),
      );
    },
  );

  Widget _upscale(List<UpscaleReportGlitch> reports) {
    final shown = reports.firstWhere(
      (report) => report.stage == null,
      orElse: () => reports.firstWhere(
        (report) => !report.downloaded,
        orElse: () => reports.first,
      ),
    );
    UpscaleStageGlitch stage(UpscaleReportGlitch report) =>
        report.stage ?? UpscaleStageGlitch.failed;
    return UpscaleStatusGlitch(
      label: shown.label,
      downloaded: shown.downloaded,
      stage: stage(reports.first),
      second: reports.length > 1 ? stage(reports[1]) : null,
    );
  }
}
