import 'dart:async';
import 'dart:io';

import 'package:api/api.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/widgets.dart';

import 'live_source_resolver.dart';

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

/// 上次成功解析广告农场地址的时间，用于判断回前台后是否需要重新解析
DateTime? _lastPreparedAt;

/// 启动后确保预置直播源已加入：
/// - 文件不存在 → 静默忽略；
/// - 已存在同地址的源 → 什么都不做；
/// - 新增被拒（缺「所有文件访问」权限时 api 返回 40403）→ 拉起授权页，回前台后重试一次。
Future<void> ensureDefaultPlaylist() async {
  if (_playlistPath.isEmpty) return;
  await _prepareLiveSource();
  _lastPreparedAt = DateTime.now();
  if (!_readable) return;

  const url = 'driver://0$_playlistPath';
  try {
    final playlists = await Api.playlistQueryAll();
    final existing = playlists.where((item) => item.url == url).firstOrNull;
    if (existing != null) {
      // 重新读一遍：本次启动刚把广告农场地址换成了真实频道地址
      await Api.playlistRefreshById(existing.id);
      return;
    }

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

/// 每次启动把原始列表（`*.src.m3u`）里的广告农场入口解析成真实频道地址，
/// 写回 `*.m3u` 供应用加载；解析不到就保留原地址。
Future<void> _prepareLiveSource() async {
  try {
    if (!File(_playlistPath).existsSync() && !File(rawPlaylistPath(_playlistPath)).existsSync()) return;
    await migrateRawPlaylist(_playlistPath);
    final raw = rawPlaylistPath(_playlistPath);
    if (!File(raw).existsSync()) return;
    await resolveAdFarmSources(sourcePath: raw, targetPath: _playlistPath);
  } catch (_) {
    // 权限缺失或写盘失败时沿用现有文件
  }
}

/// 真实频道地址带 token（与出口 IP 绑定），长时间挂后台后可能失效；
/// 回前台超过 [maxAge] 时重新解析一次。
Future<void> refreshDefaultPlaylistIfStale({
  Duration maxAge = const Duration(minutes: 45),
}) async {
  final last = _lastPreparedAt;
  if (last != null && DateTime.now().difference(last) < maxAge) return;
  await ensureDefaultPlaylist();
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
