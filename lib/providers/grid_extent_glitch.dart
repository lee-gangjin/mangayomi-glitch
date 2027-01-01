import 'package:mangayomi/services/file_setting_glitch.dart';
import 'package:material_ui/material_ui.dart';

class GridExtentGlitch {
  GridExtentGlitch._();

  static const fallback = 220.0;
  static const min = 100.0;
  static const max = 300.0;

  static final store = FileSettingGlitch<double>(
    'glitch_grid_extent',
    fallback,
    decode,
  );
  static final value = ValueNotifier<double>(fallback);

  static double decode(String text) =>
      (double.tryParse(text) ?? fallback).clamp(min, max);

  static Future<void> load() async {
    await store.load();
    value.value = store.current;
  }

  static Future<void> reload() async {
    await store.reload();
    value.value = store.current;
  }

  static Future<void> save(double extent) async {
    value.value = extent.clamp(min, max);
    await store.save(value.value);
  }

  static double of(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<_GridExtentScopeGlitch>()
          ?.notifier
          ?.value ??
      fallback;

  static int columns(double width, double extent) =>
      width <= 0 ? 1 : (width / extent).ceil();
}

class GridExtentScopeGlitch extends StatefulWidget {
  const GridExtentScopeGlitch({
    super.key,
    required this.child,
    this.load = true,
  });
  final Widget child;
  final bool load;

  @override
  State<GridExtentScopeGlitch> createState() => _GridExtentScopeStateGlitch();
}

class _GridExtentScopeStateGlitch extends State<GridExtentScopeGlitch> {
  @override
  void initState() {
    super.initState();
    if (widget.load) GridExtentGlitch.load().catchError((Object _) {});
  }

  @override
  Widget build(BuildContext context) => _GridExtentScopeGlitch(
    notifier: GridExtentGlitch.value,
    child: widget.child,
  );
}

class _GridExtentScopeGlitch extends InheritedNotifier<ValueNotifier<double>> {
  const _GridExtentScopeGlitch({required super.notifier, required super.child});
}
