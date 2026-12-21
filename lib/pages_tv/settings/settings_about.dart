import 'package:flutter/material.dart';

import '../../const.dart';
import '../../l10n/app_localizations.dart';
import '../components/setting.dart';

class SettingsAboutPage extends StatefulWidget {
  const SettingsAboutPage({super.key});

  @override
  State<SettingsAboutPage> createState() => _SettingsAboutPageState();
}

class _SettingsAboutPageState extends State<SettingsAboutPage> {
  @override
  Widget build(BuildContext context) {
    return SettingPage(
      title: AppLocalizations.of(context)!.settingsItemInfo,
      child: ListView(
        padding: const EdgeInsets.only(left: 12, right: 12, top: 12, bottom: 32),
        children: [
          // ButtonSettingItem(
          //   title: Text(AppLocalizations.of(context)!.githubProxy),
          //   subtitle: Text(
          //     _userConfig.githubProxy.isNotEmpty ? _userConfig.githubProxy : AppLocalizations.of(context)!.none,
          //   ),
          //   onTap: () async {
          //     final flag = await navigateToSlideLeft<bool>(context, const SettingsGithubProxy());
          //     if ((flag ?? false) && context.mounted) setState(() {});
          //   },
          // ),
          ButtonSettingItem(
            title: const Text(appName),
            subtitle: const Text(appVersion),
            trailing: const Text(buildDate),
            onTap: () {},
          ),
        ],
      ),
    );
  }
}
