import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';

/// 央视源站是一个「广告农场」：
///   旧入口 `http://74.91.26.218:82/live/cctvNhd.m3u8`（2026-12 已下线）、
///   新入口 `http://47.97.252.137:81/appadhw/cctv13.m3u8?app=zjstream2`
///   会 302 到带 token 的后端，路径分两类：
///     `/applive/102|yss|mkt|byt` 之类 → 保健品广告循环；
///     `/live/cctv*` 或 `/applive/cctv<数字>` → 真实频道。
/// 所以每次启动时把入口解析成真实后端的带 token 地址（token 与出口 IP 绑定，可用数小时）。
const adFarmHosts = {'74.91.26.218', '47.97.252.137'};

/// 真实频道：旧后端是 `/live/…`，新后端是 `/applive/cctv13.m3u8` 这类带 cctv 数字的名字。
bool _isRealChannelPath(String path) {
  if (path.startsWith('/live/')) return true;
  return RegExp(r'^/applive/cctv\d').hasMatch(path);
}

const _attempts = 10;
const _perTryTimeout = Duration(seconds: 3);
const _deadline = Duration(seconds: 30);

/// 把 [sourcePath] 里的广告农场入口逐条解析，写到 [targetPath]。
/// 未解析成功的条目保留原地址，不影响其余频道。
/// [total] 为需要解析的入口数，[resolved] 为成功数；两者相等才算这次解析完整。
Future<({int total, int resolved})> resolveAdFarmSources({
  required String sourcePath,
  required String targetPath,
}) async {
  final src = File(sourcePath);
  if (!src.existsSync()) return (total: 0, resolved: 0);

  final lines = await src.readAsLines();
  final pending = <int, String>{};
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    if (!line.startsWith('http')) continue;
    final uri = Uri.tryParse(line);
    if (uri != null && adFarmHosts.contains(uri.host)) pending[i] = line;
  }
  if (pending.isEmpty) {
    if (sourcePath != targetPath) await File(targetPath).writeAsString('${lines.join('\n')}\n');
    return (total: 0, resolved: 0);
  }

  final dio = Dio(BaseOptions(connectTimeout: const Duration(seconds: 4)));
  var resolved = 0;
  final failed = <int>[];
  await Future.wait(
    pending.entries.map((entry) async {
      final url = await _resolveOne(entry.value, dio).timeout(_deadline, onTimeout: () => null);
      if (url != null) {
        lines[entry.key] = url;
        resolved++;
      } else {
        failed.add(entry.key);
      }
    }),
  );

  // 解析失败的农场入口绝不能留在结果里：播放器直接播入口会被 302 到广告循环。
  // 整条频道（#EXTINF + URL）一起删掉，下次启动还会从 .src.m3u 重试。
  final failedDesc = [...failed]..sort((a, b) => b.compareTo(a));
  for (final index in failedDesc) {
    final start = index > 0 && lines[index - 1].startsWith('#EXTINF') ? index - 1 : index;
    lines.removeRange(start, index + 1);
  }

  await File(targetPath).writeAsString('${lines.join('\n')}\n');
  return (total: pending.length, resolved: resolved);
}

Future<String?> _resolveOne(String url, Dio dio) async {
  final uri = Uri.tryParse(url);
  if (uri == null) return null;

  for (var attempt = 0; attempt < _attempts; attempt++) {
    try {
      final res = await dio.getUri<String>(
        uri,
        options: Options(
          followRedirects: true,
          maxRedirects: 5,
          sendTimeout: _perTryTimeout,
          receiveTimeout: _perTryTimeout,
          validateStatus: (_) => true,
          responseType: ResponseType.plain,
        ),
      );
      final real = res.realUri;
      if (_isRealChannelPath(real.path)) {
        return real.toString();
      }
    } catch (_) {
      // 单次失败继续重试：入口随机分配后端，多试几次即可命中真实频道。
    }
  }
  return null;
}

/// 首次迁移：把原始列表另存为 `<path>.src.m3u`，之后每次启动都从它重新生成可用列表。
Future<void> migrateRawPlaylist(String path) async {
  final raw = File('$path.src.m3u');
  final current = File(path);
  if (raw.existsSync() || !current.existsSync()) return;
  await current.copy(raw.path);
}

String rawPlaylistPath(String path) => '$path.src.m3u';
