import 'package:shiori/shiori.dart';
import 'package:material_ui/material_ui.dart';

List<Widget> pageHeaderGlitch(BuildContext context, String title) => [
  SizedBox(height: MediaQuery.paddingOf(context).top),
  ShioriPageHeader(title: title),
];
