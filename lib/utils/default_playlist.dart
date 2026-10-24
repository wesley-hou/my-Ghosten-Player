import 'dart:async';
import 'dart:io';

import 'package:api/api.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/widgets.dart';

/// 预置直播源：路径在构建时通过 `--dart-define=DEFAULT_PLAYLIST_PATH=...` 写入，
/// 默认对应电视上 `~/Download/livetv/verified.m3u`。
const _playlistPath = String.fromEnvironment(
  'DEFAULT_PLAYLIST_PATH',
  defaultValue: '/storage/emulated/0/Download/livetv/verified.m3u',
);

const _playlistTitle = String.fromEnvironment(
  'DEFAULT_PLAYLIST_TITLE',
  defaultValue: 'IPTV',
);

/// 启动后确保预置直播源已加入：
/// - 文件不存在 → 静默忽略；
/// - 已存在同地址的源 → 什么都不做；
/// - 新增被拒（缺「所有文件访问」权限时 api 返回 40403）→ 拉起授权页，回前台后重试一次。
Future<void> ensureDefaultPlaylist() async {
  if (_playlistPath.isEmpty || !_readable) return;

  const url = 'driver://0$_playlistPath';
  try {
    final playlists = await Api.playlistQueryAll();
    if (playlists.any((item) => item.url == url)) return;

    await Api.playlistInsert(url, _playlistTitle);
    final created = (await Api.playlistQueryAll()).where((item) => item.url == url).firstOrNull;
    if (created != null) {
      await Api.playlistRefreshById(created.id);
    }
  } catch (_) {
    // 文件在磁盘上可读、但应用文件驱动拒绝解析，通常就是缺「所有文件访问」权限
    _requestManagePermissionThenRetry();
  }
}

bool get _readable {
  try {
    return File(_playlistPath).existsSync();
  } catch (_) {
    return false;
  }
}

/// 插件的 `requestStorageManagePermission` 拉起系统设置页后不会 complete，
/// 所以不 await，改为回前台时重试一次。
void _requestManagePermissionThenRetry() {
  unawaited(FilePicker.requestStorageManagePermission().catchError((_) => false));
  final binding = WidgetsBinding.instance;
  late final _ResumeRetry observer;
  observer = _ResumeRetry(() {
    binding.removeObserver(observer);
    unawaited(ensureDefaultPlaylist());
  });
  binding.addObserver(observer);
}

class _ResumeRetry with WidgetsBindingObserver {
  _ResumeRetry(this.onResume);

  final VoidCallback onResume;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) onResume();
  }
}
