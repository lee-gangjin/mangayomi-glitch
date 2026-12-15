import 'package:flutter/widgets.dart';
import 'package:mangayomi/glitch/modules/more/download_queue/download_ahead_glitch.dart';

class NovelChapterHostGlitch extends StatefulWidget {
  const NovelChapterHostGlitch({
    super.key,
    required this.chapterId,
    required this.builder,
  });

  final int chapterId;
  final Widget Function(int chapterId) builder;

  @override
  State<NovelChapterHostGlitch> createState() => _NovelChapterHostGlitchState();
}

class _NovelChapterHostGlitchState extends State<NovelChapterHostGlitch> {
  late final int _current = widget.chapterId;

  @override
  void initState() {
    super.initState();
    downloadAheadGlitch(context, widget.chapterId);
  }

  @override
  Widget build(BuildContext context) =>
      SizedBox.expand(child: RepaintBoundary(child: widget.builder(_current)));
}
