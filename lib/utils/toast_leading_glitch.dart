import 'dart:math' as math;

import 'package:bot_toast/bot_toast.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:shiori/shiori.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/utils/constant.dart';

Widget toastAppIconGlitch(BuildContext? context) => Image.asset(
  appIconAssets[context != null &&
          Theme.of(context).brightness == Brightness.dark
      ? 0
      : 1],
  height: ShioriSpace.s24,
);

final bottomMenuHeightGlitch = ValueNotifier<double>(0);
final _bottomMenus = <Object, double>{};

void _reportBottomMenu(Object owner, double? height) {
  if (height == null) {
    _bottomMenus.remove(owner);
  } else {
    _bottomMenus[owner] = height;
  }
  SchedulerBinding.instance.addPostFrameCallback(
    (_) => bottomMenuHeightGlitch.value = _bottomMenus.values.fold(0, math.max),
  );
  SchedulerBinding.instance.ensureVisualUpdate();
}

class BottomMenuSizeGlitch extends SingleChildRenderObjectWidget {
  const BottomMenuSizeGlitch({super.key, this.shown = true, super.child});

  final bool shown;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      RenderBottomMenuSizeGlitch(shown);

  @override
  void updateRenderObject(
    BuildContext context,
    covariant RenderBottomMenuSizeGlitch renderObject,
  ) => renderObject.shown = shown;
}

class RenderBottomMenuSizeGlitch extends RenderProxyBox {
  RenderBottomMenuSizeGlitch(this._shown);

  bool _shown;
  set shown(bool value) {
    if (value == _shown) return;
    _shown = value;
    _report();
  }

  void _report() =>
      _reportBottomMenu(this, _shown && hasSize ? size.height : 0);

  @override
  void performLayout() {
    super.performLayout();
    _report();
  }

  @override
  void detach() {
    _reportBottomMenu(this, null);
    super.detach();
  }
}

extension ToastAlignmentGlitch on Alignment {
  Alignment get toastGlitch => y > 0 ? Alignment(x, 1) : this;
}

class ToastLiftGlitch extends StatelessWidget {
  const ToastLiftGlitch({super.key, required this.bottom, required this.child});

  final bool bottom;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!bottom) return child;
    return ValueListenableBuilder(
      valueListenable: bottomMenuHeightGlitch,
      builder: (context, height, child) => Padding(
        padding: EdgeInsets.only(
          bottom:
              math.max(
                0,
                height -
                    MediaQueryData.fromView(View.of(context))
                        .viewPadding
                        .bottom,
              ) +
              ShioriSpace.s8,
        ),
        child: child,
      ),
      child: child,
    );
  }
}

WrapAnimation toastLiftGlitch(double alignY) =>
    (controller, cancel, child) => ToastLiftGlitch(
      bottom: alignY > 0,
      child:
          BotToast.defaultOption.customNotification.wrapToastAnimation?.call(
            controller,
            cancel,
            child,
          ) ??
          child,
    );
