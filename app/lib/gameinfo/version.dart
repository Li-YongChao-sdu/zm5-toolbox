/// 线上版本发现 —— 全部来自官方客户端的权威来源（见 `docs/archive/DAILY-PLAN.md` §7.1）。
///
/// 链路：
/// ```
/// ① zmhj2.htm            → <a href=…/1/v<版本><后缀>.htm>  → baseDir + 版本号
/// ② v<版本><后缀>.htm     → <param name="movie"> = v<版本>.swf
/// ③ v<版本>.swf（ZWS）    → 硬编码 gameresources_<资源日期>_<序号>.xml
/// ④ gameresources_*.xml  → <name>config</name> 的 url = cg1_<资源日期>_<序号>.swf
///
/// 末尾序号是同一天资源重打包时的修订号：2026-11-17 的 v4811 起从 `_1` 变成 `_2`
/// （`gameresources_20261116_2.xml` / `cg1_20261116_2.swf`），所以匹配时不写死数字。
/// ```
/// 后缀逐版变化且无语义（z → m → x，见 [_entryHrefRe]），匹配时不猜字母。
library;

import 'dart:convert';
import 'dart:typed_data';

import 'lzma.dart';

/// 游戏页（变更检测入口；**不是公告**，公告会滞后）。
const String kGamePageUrl = 'https://www.4399.com/flash/zmhj2.htm';

/// 防盗链要求的 `Referer`（不带会拿到 23,832B 的通用存根）。
const String kReferer = kGamePageUrl;

/// 本作资源根目录的**固定特征串**（2017-06-22 发布至今未变）。
///
/// 游戏页上列着好几个「造梦」系列，靠它把本作挑出来。
/// 4399 若整批换目录，这里会**明确报错**（而不是静默走错路）。
const String kResourceDirMarker = 'ftp22/csya/20170622/1/';

/// 防盗链存根的长度（HTTP 200 但内容是它 → 说明 `Referer` 没生效）。
const int kHotlinkStubLength = 23832;

/// 游戏页解析结果。
class GamePage {
  const GamePage({
    required this.version,
    required this.display,
    required this.baseDir,
    required this.entryUrl,
  });

  /// SWF 版本号，如 `4750`。
  final String version;

  /// 展示名，如 `V47.5`。
  final String display;

  /// 资源根目录（以 `/` 结尾）。
  final String baseDir;

  /// 入口页 `v<版本><后缀>.htm`（后缀逐版变、字母无语义，见 [_entryHrefRe]）。
  final String entryUrl;
}

/// `4750` → `V47.5`；`4731` → `V47.3.1`（官方 `47×100 + 小版本×10 + 修补位`）。
String displayVersion(String version) {
  if (version.length < 3) return 'v$version';
  final major = version.substring(0, version.length - 2);
  final minor = version[version.length - 2];
  final patch = version[version.length - 1];
  return 'V$major.$minor${patch == '0' ? '' : '.$patch'}';
}

/// 入口页 href：`v<版本><字母?>.htm`。
///
/// **字母是不透明 token，形状和取值都不猜**（实测 2026-10-13，21 个样本）：
/// 造梦5 `v4300e` `v4400s` `v4550d`+`v4550z`（**同版本两个**）`v4600`（**无字母**）
/// `v4610s` … `v4760x`；字母**大量重复**（s×4 / z×3 / g×2 / m×2 / x×2）、
/// 时有时无；暴力搜过「版本号/发布日期 → 字母」的各路公式（mod 26/27/36 × 乘加偏移、
/// 位和、crc、md5…）**没有一个能命中**。入口页 HTML 与字母无关（同一套壳），
/// `.swf` 永远不带字母，客户端源码里也压根没有 `.htm` / `sda.4399` —— 纯 CDN 命名。
///
/// 切分规则：**版本号 = 紧跟 `v` 的那段数字，其后到 `.htm` 之前的都算后缀**
/// （可以没有：`v4760.htm`；也可以带数字/下划线）。后缀若整段都是数字则与版本号
/// 分不了界（`v47609.htm` 只能读成版本 47609），真线上没这种命名。
/// 认出本作靠资源目录 [kResourceDirMarker]；同目录多个入口取版本号最大的。
final RegExp _entryHrefRe =
    RegExp("https?://[^\"'\\s<>]+/v(\\d+)[^./?#]*\\.htm");

/// 从 `zmhj2.htm` 里挑出本作的入口页（找不到返回 null）。
///
/// 取**版本号最大**的那个 —— 本作只有一个资源目录（[kResourceDirMarker]），版本号即新旧。
///
/// 页面顺序**不表示新旧**：它按按钮排版（游戏顺序）排，页面上每款游戏只出现**一个**
/// 入口、且永远是当前版本（实测 2026-10-13：整页只有 `v5850r.htm` + `v4760x.htm`，
/// 连 v4740 都没有）。所以「同版本两个入口都在页面上」是防御分支；真出现重复时
/// 保留先出现的那个即可 —— 两者版本号与 [GamePage.baseDir] 一样，选谁都不影响
/// 「是不是最新」的判定（CDN 上 v4550 的两个入口就是同一份 SWF，ETag 相同）。
GamePage? parseGamePage(String html) {
  GamePage? best;
  for (final m in _entryHrefRe.allMatches(html)) {
    final url = m.group(0)!;
    if (!url.contains(kResourceDirMarker)) continue;
    final page = GamePage(
      version: m.group(1)!,
      display: displayVersion(m.group(1)!),
      baseDir: url.substring(0, url.lastIndexOf('/') + 1),
      entryUrl: url,
    );
    if (best == null || _versionValue(best.version) < _versionValue(page.version)) {
      best = page;
    }
  }
  return best;
}

/// 版本号比大小（`4750` < `4800`；解析失败按 0 算）。
int _versionValue(String version) => int.tryParse(version) ?? 0;

final RegExp _movieRe = RegExp(
  '<param\\s+name=["\']?movie["\']?\\s+value=["\']([^"\']+)["\']',
  caseSensitive: false,
);

/// 从入口页取主 SWF 文件名（形如 `v4750.swf`）。
String? parseSwfName(String html) {
  final m = _movieRe.firstMatch(html);
  final name = m?.group(1);
  if (name == null || !name.toLowerCase().endsWith('.swf')) return null;
  return name.split('/').last;
}

final RegExp _manifestRe = RegExp(r'gameresources_\d{8}_\d+\.xml');

/// 解主 SWF（FWS/CWS/ZWS）并在其中找**硬编码**的清单名（`PreloadProxy.as`）。
String? manifestNameOf(Uint8List swf) {
  final m = _manifestRe.firstMatch(latin1.decode(swfBody(swf), allowInvalid: true));
  return m?.group(0);
}

final RegExp _configRe = RegExp(r'assets/data/cg1_\d{8}_\d+\.swf');

/// 从资源清单里取配置包相对路径（`<name>config</name>` 那一条）。
String? configPathOf(String manifestXml) =>
    _configRe.firstMatch(manifestXml)?.group(0);
