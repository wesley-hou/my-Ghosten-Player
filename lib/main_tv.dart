import 'dart:async';
import 'dart:io';

import 'package:api/api.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:scaled_app/scaled_app.dart';
import 'package:url_launcher/url_launcher_string.dart';

import 'const.dart';
import 'l10n/app_localizations.dart';
import 'models/models.dart';
import 'pages_tv/home.dart';
import 'pages_tv/player/live_player.dart';
import 'pages_tv/settings/settings_update.dart';
import 'providers/shortcut_tv.dart';
import 'providers/user_config.dart';
import 'theme.dart';
import 'utils/check_update.dart';
import 'utils/default_playlist.dart';
import 'utils/utils.dart';

void main() async {
  ScaledWidgetsFlutterBinding.ensureInitialized(scaleFactor: (deviceSize) => deviceSize.width / 960);
  final initialized = await Api.initialized();
  if (initialized ?? false) {
    if (kIsWeb) {
      BrowserContextMenu.disableContextMenu();
    } else {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.manual, overlays: [SystemUiOverlay.top]);
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      HttpOverrides.global = MyHttpOverrides();
    }
    final userConfig = await UserConfig.init();
    final shortcutTV = await ShortcutTV.init();
    // 等首帧后再探测预置源，避免在 Activity 尚未就绪时触发权限页；
    // 同时尝试直达上次播放的频道
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // 先把源解析/同步做完，再决定是否直达上次的频道：
      // 两条流程并发时，直达会拿到上一次的旧 token 地址，开播即 403。
      unawaited(_startup(userConfig));
    });
    WidgetsBinding.instance.addObserver(_PlaylistRefreshOnResume());
    Provider.debugCheckInvalidValueType = null;
    if (userConfig.shouldCheckUpdate()) {
      Future.microtask(() async {
        final data = await checkUpdate(userConfig.updatePrerelease);
        if (data != null) {
          navigateTo(navigatorKey.currentContext!, const SettingsUpdate());
        }
      });
    }
    runApp(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => userConfig),
          ChangeNotifierProvider(create: (_) => shortcutTV),
        ],
        child: const MainApp(),
      ),
    );
  } else {
    runApp(const UpdateToLatest());
  }
}

/// 回前台时刷新直播源（真实频道地址带 token，长时间挂后台后可能失效）
class _PlaylistRefreshOnResume with WidgetsBindingObserver {
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(refreshDefaultPlaylistIfStale());
    }
  }
}

/// 启动流程：先让预置源完成「解析广告农场 → 同步播放列表」，再直达上次播放的频道。
/// 源没准备好（无网络 / 缺权限 / 首次授权页）时不直达，停在首页等用户手动进入。
Future<void> _startup(UserConfig config) async {
  bool ready;
  try {
    ready = await ensureDefaultPlaylist().timeout(const Duration(seconds: 25), onTimeout: () => false);
  } catch (_) {
    ready = false;
  }
  if (!ready) return;
  await _resumeLastLiveChannel(config);
}

/// 启动直达：上次看过直播就直接进播放页，失败则正常停在首页
Future<void> _resumeLastLiveChannel(UserConfig config) async {
  final playlistId = config.lastLivePlaylistId;
  if (playlistId == null) return;
  try {
    await Future<void>.delayed(const Duration(milliseconds: 200));
    final channels = await Api.playlistChannelsQueryById(playlistId);
    if (channels.isEmpty) return;
    final index = channels.indexWhere((item) => item.id == config.lastLiveChannelId);
    final navigator = navigatorKey.currentState;
    if (navigator == null) return;
    await navigator.push(
      MaterialPageRoute(
        builder: (_) => LivePlayerPage(
          playlist: channels.map(FromMedia.fromChannel).toList(),
          index: index < 0 ? 0 : index,
          playlistId: playlistId,
        ),
      ),
    );
  } catch (_) {
    // 源被删或频道已不存在，就停在首页
  }
}

class MainApp extends StatelessWidget {
  const MainApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      showPerformanceOverlay: context.watch<UserConfig>().showPerformanceOverlay,
      title: appName,
      navigatorKey: navigatorKey,
      debugShowCheckedModeBanner: false,
      themeMode: context.watch<UserConfig>().themeMode,
      theme: tvTheme,
      darkTheme: tvDarkTheme,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      locale: context.watch<UserConfig>().locale,
      supportedLocales: AppLocalizations.supportedLocales,
      navigatorObservers: [routeObserver],
      shortcuts: {
        ...WidgetsApp.defaultShortcuts,
        const SingleActivator(LogicalKeyboardKey.select): const ActivateIntent(),
      },
      home: const TVHomePage(),
      themeAnimationCurve: Curves.easeOut,
      builder: (context, widget) {
        return FocusTraversalGroup(
          policy: ReadingOrderTraversalPolicy(
            requestFocusCallback: (
              FocusNode node, {
              ScrollPositionAlignmentPolicy? alignmentPolicy,
              double? alignment,
              Duration? duration,
              Curve? curve,
            }) {
              node.requestFocus();
              Scrollable.ensureVisible(
                node.context!,
                alignment: alignment ?? 1,
                alignmentPolicy: alignmentPolicy ?? ScrollPositionAlignmentPolicy.explicit,
                duration: duration ?? const Duration(milliseconds: 400),
                curve: curve ?? Curves.easeOut,
              );
            },
          ),
          child: MediaQuery(data: MediaQuery.of(context).scale(), child: widget!),
        );
      },
    );
  }
}

class UpdateToLatest extends StatelessWidget {
  const UpdateToLatest({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: tvTheme,
      darkTheme: tvDarkTheme,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        appBar: AppBar(backgroundColor: Colors.transparent),
        extendBodyBehindAppBar: true,
        body: Center(
          child: Builder(
            builder: (context) {
              return Column(
                mainAxisSize: MainAxisSize.min,
                spacing: 10,
                children: [
                  Text(AppLocalizations.of(context)!.versionDeprecatedTip, textAlign: TextAlign.center),
                  FilledButton.tonal(
                    onPressed: () {
                      launchUrlString(
                        'https://github.com/$repoAuthor/$repoName',
                        browserConfiguration: const BrowserConfiguration(showTitle: true),
                      );
                    },
                    child: Text(AppLocalizations.of(context)!.updateNow),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class MyHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) {
    return super.createHttpClient(context)
      ..badCertificateCallback =
          (X509Certificate cert, String host, int port) => host == 'image.tmdb.org' || host == 'media.themoviedb.org';
  }
}
