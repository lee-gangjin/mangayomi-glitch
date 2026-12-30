import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';
import 'package:url_launcher/url_launcher.dart';

const glitchDiscordUrl = 'https://discord.gg/Wr2nbU7Aza';

class AboutDiscordGlitch extends StatelessWidget {
  const AboutDiscordGlitch({super.key});

  @override
  Widget build(BuildContext context) => Center(
    child: ShioriButton.quiet(
      key: const ValueKey('glitch-discord'),
      onPressed: () => launchUrl(
        Uri.parse(glitchDiscordUrl),
        mode: LaunchMode.externalApplication,
      ),
      icon: FontAwesomeIcons.discord.data,
      label: 'Discord',
    ),
  );
}
