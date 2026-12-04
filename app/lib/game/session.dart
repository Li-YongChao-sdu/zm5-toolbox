import '../core/logger.dart';
import '../core/user_agents.dart';
import '../core/util.dart';
import '../domain/second_password.dart' as dom;
import '../domain/server_code.dart' show kCodeSecondPassword;
import '../protocol/codec.dart' show Msg;
import '../protocol/connection.dart';
import '../transport/endpoints.dart';
import '../transport/gate_pacer.dart';

/// **需要二级密码**的路由（我们真会发的那几条）。
///
/// 官方判据 = `SecondPassword` 配置表里有没有 `MD5(路由名)` 这个 key
/// （`com/ywxgame/controller/SecondPasswordCmd.as:89-93` 的 `isNeedPassword`）。
/// 完整 64 条在 `swf/out/gameinfo/SecondPassword.json`；要重新核对某条路由，
/// 把它的 MD5（UTF-8、小写十六进制）算出来再和表的 key 比对，例如在 PowerShell：
///
/// ```powershell
/// $t = Get-Content -Raw -Encoding UTF8 "$env:ZM5_SHARED\swf\out\gameinfo\SecondPassword.json" | ConvertFrom-Json
/// $md5 = [System.Security.Cryptography.MD5]::Create()
/// $h = ($md5.ComputeHash([System.Text.Encoding]::UTF8.GetBytes('scene.itemHandler.sellObject')) |
///       ForEach-Object { $_.ToString('x2') }) -join ''
/// $t.PSObject.Properties.Name -contains $h   # True 即受保护
/// ```
///
/// **仓库全部路由与 `scene.equipHandler.lock` 不需要密码**（比对为 False），
/// 别给它们加。
///
/// 2026-10-15 复核（按上面那本 MD5 尺子逐条比对 `SecondPassword` 表）：
/// * **需要** —— `scene.dragonTreasureHandler.goNext`（掷骰，缺它服务端回 `502`，
///   就是「掷骰提示二级密码错误」那个 bug 的根因）、`scene.wingHandler.featherVIPRest`
///   （羽翼 VIP 休整）、以及下面 3 条 `itemHandler.*`；
/// * **不需要**（比对为 False）—— `scene.dragonTreasureHandler.guessChoose`（答题）、
///   `scene.questHandler.commitQuest`（领奖）、`scene.copyHandler.sweepBuffCopy`（速通扫荡）、
///   `scene.arenaHandler.*` / `scene.petArenaHandler.*`（竞技场 / 斗宠）。
///
/// 2026-10-21 复核（洗练类，同样按 MD5 比对）：
/// * **需要** —— 符魂洗练 `tryResetRuneAttr` / `confirmResetRuneAttr`、法宝 VIP 免费洗练
///   `tryResetAttrFreeVIP`、阵法洗练 `formationFlagRest`；
/// * **不需要** —— `scene.formationHandler.formationFlagSureRest`（阵法洗练的「确认」，
///   比对为 False，**不要加进来**）。
///
/// 2026-11-07 复核（装备/法宝养成 + 一键开启，按 MD5 逐条比对）：
/// * **需要** —— 装备强化 `equipHandler.refine` / 进阶 `advance` / 洗练 `reset`、
///   法宝升级 `magicWeaponHandler.upgrade` / 进阶 `advance`、一键开启 `recordHandler.openPack`。
///   漏收录的后果：发包不带 `password` → 服务端回 `502`（「二级密码错误」）→
///   [SecondPassword.after] 按官方行为清空解锁态 → 账号页表现为「自动上锁」；
/// * **不需要** —— 装备洗练「确认」`equipHandler.confirmReset`、装备锁定 `equipHandler.lock`、
///   翅膀/心法/炼丹炉/称号全部路由、`itemHandler.propExchange`（高换低）、仓库全部。
///
/// 2026-11-09 复核（删档）：`connector.roleHandler.deleteRecord` 在 `SecondPassword`
/// 表里有行（`name = 删除存档记录`）。漏收录的后果：**已经解锁的账号删档仍回 502**
/// —— [SecondPassword.after] 随即清空解锁态，表现为「删档提示二级密码失败、密码被锁」。
const Set<String> kSecondPasswordRoutes = <String>{
  'scene.itemHandler.sellObject', // 出售物品－1件
  'scene.itemHandler.useItem', // 使用物品
  'scene.itemHandler.batchUseItem', // 一键开启
  'scene.recordHandler.openPack', // 一键开启（背包扩容）—— 2026-11-07 复核补漏
  'connector.roleHandler.deleteRecord', // 删除存档 —— 2026-11-09 复核补漏
  'scene.equipHandler.refine', // 装备强化 —— 2026-11-07 复核补漏
  'scene.equipHandler.advance', // 装备进阶 —— 2026-11-07 复核补漏
  'scene.equipHandler.reset', // 装备洗练 —— 2026-11-07 复核补漏
  'scene.magicWeaponHandler.upgrade', // 法宝升级 —— 2026-11-07 复核补漏
  'scene.magicWeaponHandler.advance', // 法宝进阶 —— 2026-11-07 复核补漏
  'scene.dragonTreasureHandler.goNext', // 龙宫寻宝－掷骰
  'scene.wingHandler.featherVIPRest', // 羽翼－VIP 休整
  'scene.magicWeaponHandler.tryResetRuneAttr', // 符魂洗练
  'scene.magicWeaponHandler.confirmResetRuneAttr', // 符魂洗练－确认保留 / 替换
  'scene.magicWeaponHandler.tryResetAttrFreeVIP', // 法宝－VIP 免费洗练
  'scene.formationHandler.formationFlagRest', // 阵法洗练
  'scene.shopHandler.buy', // 商店购买（藏宝洞等）—— 2026-11-10 MD5 核对补漏
};

/// 服务端说这个账号**设了二级密码**吗 —— 官方
/// `RecordUserManager.as:103` → `SecondPasswordManager.initData`，
/// 数据来自登录回包 `controllers/LoginInCmd.as:46` 的 `auth.user`
/// （`user.secondPassword.havePwd`）。**不是**存档字段。
///
/// `havePwd` 可能是 `true` / `1` / `"1"` 任意一种 —— 官方把它赋给 `Boolean`
/// 会做强制转换，所以这里也走 [asBool] 宽容读（`true` 那种形态踩过坑，
/// 见 `asBool` 的注释与 `app/tool/probe_2ndpwd.dart` 实测）。
bool hasSecondPasswordOf(Object? authBody) => asBool(rawHavePwdOf(authBody));

/// 取 `auth.user.secondPassword.havePwd` 的**原始值**（bool / num / String / null），
/// 给 [hasSecondPasswordOf] 与登录日志共用 —— 日志只打这个标志，不碰别的字段。
Object? rawHavePwdOf(Object? authBody) {
  if (authBody is! Map) return null;
  final user = authBody['user'];
  if (user is! Map) return null;
  final sp = user['secondPassword'];
  if (sp is! Map) return null;
  return sp['havePwd'];
}

/// 会话内的二级密码内存态 —— 官方 `SecondPasswordManager` 的等价物。
///
/// **官方没有「上锁」路由**：全库只有 `create2ndPwd / reset2ndPwd / change2ndPwd /
/// forceReset2ndPwd / cancelReset2ndPwdCD`（`modules/secondPassword/model/SPProxy.as`），
/// 所谓上锁就是**把内存里的 password 清空** —— `RequestProxy.as:104` 收到 `502`
/// 时干的正是这件事。故这里纯内存、**随会话生灭，不落盘**
/// （账号本地存的那份由 `Account.secondPassword` 管，只在解锁那一刻拷进来）。
///
/// **状态是会话内存**：只跟当前这条连接走 —— 上线时由登录回包填，
/// **进档 / 断线 / 退出登录 / 应用退出即清**（官方同构；清空在
/// `SessionRegistry._dropSession`），重启进程后一律回到「上锁」。
/// 任何情况下都**不要落盘**（密码本身只存账号记录，不进存档镜像）。
///
/// 实现 [dom.SecondPassword]（`domain/second_password.dart` 的纯接口）—— UI 只见
/// 接口；这里保留实现与发包内务（[before] / [blockReason] / [after]）。
class SecondPassword implements dom.SecondPassword {
  /// 实例编号（只用于日志）。**排查「解锁写的实例」和「发包判定用的实例」是不是同一个**
  /// —— 切号后若两条取态路径拿到的实例不同，就会「点了解锁但发不出去」（参见
  /// `secondPasswordOf` 的创建日志与 `sendWithSecondPasswordGuard` 的跳过日志）。
  SecondPassword([this.uid = 0]) : id = ++_seq;

  static int _seq = 0;

  /// 这个实例属于哪个 uid（`0` = 未知）。
  final int uid;

  /// 实例编号（见 [id] 的说明）。
  final int id;

  /// 诊断日志（由登录那一刻注入本会话的 logger；未注入 = 不打）。
  Logger? log;

  /// 服务端说这个账号有二级密码吗（登录回包给的，见 [hasSecondPasswordOf]）。
  @override
  bool hasPassword = false;

  String? _password;

  /// 已解锁（内存里有密码）。
  @override
  bool get unlocked => _password != null && _password!.isNotEmpty;

  /// 解锁：把密码放进会话内存（**不落盘**）。空串不算解锁
  /// （官方 `SecondPasswordCmd.as` 里 `password == ""` 时仍会弹输入框）。
  @override
  void unlock(String password) {
    if (password.isEmpty) {
      // 诊断用：点了解锁却"没生效"的头号嫌疑 —— 账号本地没存二级密码。
      log?.debug('sp', '#$id（$uid4）解锁被忽略：密码为空');
      return;
    }
    _password = password;
    log?.debug('sp', '#$id（$uid4）已解锁');
  }

  /// 上锁 = 清空会话内存（官方 `RequestProxy.as:104`）。
  @override
  void lock() {
    _password = null;
    log?.debug('sp', '#$id（$uid4）已上锁');
  }

  /// uid 后 4 位（只用于日志；`0` = 未知）。
  String get uid4 => uid == 0 ? '未知' : '…${(uid % 10000).toString().padLeft(4, '0')}';

  /// 发包前：**受保护**路由且已解锁 → body 里加 `password` 字段
  /// （官方 `RequestProxy.as:97`：`rvo.param["password"] = …`）。
  ///
  /// 其余情况**原样返回**同一个对象：不注入空串字段 —— 服务端只在受保护路由
  /// 上读这个键，空串与不传没有可观察的差别。
  Object? before(String route, Object? body) {
    if (!unlocked) return body;
    if (!kSecondPasswordRoutes.contains(route)) return body;
    if (body is! Map) return body;
    return <String, Object?>{
      ...Map<String, Object?>.from(body),
      'password': _password,
    };
  }

  /// **方案 A（用户拍板，安全优先，P4 单点）**：这个账号**设了二级密码**、
  /// 却**当前未解锁**（会话内存里没有密码），而 [route] 是受保护路由时，
  /// 返回**面向用户**的拦截原因 —— 这一包**不发**（按「跳过」处理），
  /// 由会话发包单点（[sendWithSecondPasswordGuard]，见 [GameSession.request]）据此短路。
  ///
  /// 其余情况返回 null（照常发）：
  /// * 账号没设二级密码（[hasPassword] 假）→ 不拦；
  /// * 已解锁（[unlocked] 真）→ 照常带密码发（注入逻辑不变，见 [before]）；
  /// * 非受保护路由 → 不拦。
  ///
  /// **绝不**拿本地存的密码自动解锁 —— 官方此时是**弹输入框**要用户输密码，
  /// 我们只在日志里提示去账号页解锁（见 `docs/DEV.md §0` 行为差异登记）。
  String? blockReason(String route) {
    if (!hasPassword || unlocked) return null;
    return kSecondPasswordRoutes.contains(route) ? '需要二级密码，请到账号页解锁' : null;
  }

  /// 回包后：**`502` → 清空解锁状态**（官方 `RequestProxy.as:100-112`
  /// 的「清空密码 + 取消输入框 + 走失败回调」；我们没有输入框，那一步就是
  /// 账号页的按钮变回「解锁」）。
  void after(Object? resp) {
    if (resp is! Map) return;
    if (asInt(resp['code'], orElse: 0) != kCodeSecondPassword) return;
    _password = null;
    log?.debug('sp', '#$id（$uid4）收到 502 → 清空解锁态');
  }
}

/// 按 uid 取会话内的二级密码内存态。
///
/// 官方那边就是**全局单例**（`SecondPasswordManager.getIns()`，
/// `RequestProxy.as:97/104` 每处都直接 `getIns()`）；我们多账号并行，
/// 所以按 uid 分开 —— 语义与官方一致，只是把单例分了份。
/// `SessionRegistry` 在上线/断开时负责 [forgetSecondPassword]。
SecondPassword secondPasswordOf(int uid) =>
    _secondPasswords.putIfAbsent(uid, () => SecondPassword(uid));

final Map<int, SecondPassword> _secondPasswords = <int, SecondPassword>{};

/// 丢弃某 uid 的会话内存态（退出登录 / 断线 / 应用退出）：**密码不留过夜**。
///
/// **调用方负责打日志**（这里没有 logger；唯一调用方 `SessionRegistry` 有）。
void forgetSecondPassword(int uid) => _secondPasswords.remove(uid);

/// 会话态的**门面实现**：只给「值 + 动作」，**不把实例交出去**（见
/// [dom.SecondPasswordGate] 的说明 —— 交出实例就会被缓存，登出后写到被淘汰的旧实例上）。
class _SessionSecondPasswordGate implements dom.SecondPasswordGate {
  const _SessionSecondPasswordGate();

  @override
  bool hasPassword(int uid) => secondPasswordOf(uid).hasPassword;

  @override
  bool unlocked(int uid) => secondPasswordOf(uid).unlocked;

  @override
  void unlock(int uid, String password) =>
      secondPasswordOf(uid).unlock(password);

  @override
  void lock(int uid) => secondPasswordOf(uid).lock();
}

/// UI 取会话态的**唯一入口**（经 `services/second_password.dart` 暴露）。
const dom.SecondPasswordGate secondPasswordGate = _SessionSecondPasswordGate();

/// 握手 / 建连阶段的单次超时：**12 秒**。门牌（gate）建连、`queryEntry`
/// 共用这一档 —— 一次 TCP+TLS 握手加一次轻量 `queryEntry`
/// 够用，又不至于把上线整体卡死。
const Duration _kConnectTimeout = Duration(seconds: 12);

/// **游戏服（connector）建连**的单独超时：**6 秒**。
///
/// 依据（`tmp/zm5.log` 2026-10-29 实测）：正常节点建连 **140 毫秒**（g5 / g8），
/// 6 秒已是 40 倍余量；而 1 区的 3210 是「SYN 无回包」，只有超时才结束。
/// 短一点才能让「连不上 → 提示 → 重连」这一圈（官方 9~13 秒节拍）转起来。
const Duration _kGameConnectTimeout = Duration(seconds: 6);

/// `connector.entryHandler.auth` 的超时：**15 秒**。auth 要建会话并回
/// `user.records`，比纯握手 + `queryEntry` 重，故比 [_kConnectTimeout] 多给几秒。
///
/// 注：握手阶段的 `queryEntry`（走 [_kConnectTimeout] = 12s）与此处 auth（15s）
/// 同属「登录握手的一次请求」却取了不同值 —— 这是**既有行为**，按本次任务要求
/// **保持原值**、不擅自统一（要统一需另行拍板）。
const Duration _kAuthTimeout = Duration(seconds: 15);

/// 业务请求（[GameSession.request]）的**默认**超时：**20 秒**。单条游戏报文
/// 通常秒回，留 20 秒兜住服务端偶发慢响应，又不把连接层拖死。
const Duration _kRequestTimeout = Duration(seconds: 20);

/// 整档 `entry` 请求的超时：**30 秒**。entry 回包体量最大（背包 / 任务 / 每日
/// 一起下发），是本会话最重的一包 —— 故比默认 [GameSession.request] 更宽，
/// 用最宽的一档。
const Duration _kEntryTimeout = Duration(seconds: 30);

/// gate 建连的可注入实现（单测用；生产走 [PomeloConnection.open]）。
typedef GateOpenFn = Future<PomeloConnection> Function(
  String host,
  String sni,
  Duration timeout,
);

/// 游戏会话：`gate → queryEntry → connector → auth → entry`。
///
/// **不重试**（DEV.md P1）：任何一步失败都直接抛给调用方写日志。
class GameSession {
  GameSession._(this.conn, this._log, this.uid, this.token);

  final PomeloConnection conn;
  final Logger _log;
  final int uid;
  final String token;

  /// 登录摘要 / 诊断用（不是协议字段）。
  String roleName = '';
  int slotCount = 0;
  String gateHost = '';
  int gateAttempts = 0;
  String gameHost = '';
  int gamePort = 0;
  int connectMs = 0;

  /// 当前存档槽（0 起）。
  int slot = 0;

  /// `connector.entryHandler.auth` 的原始返回。
  Object? authBody;

  /// 会话内的二级密码内存态（官方 `SecondPasswordManager` 等价物，
  /// 按 uid 挂在全局表上 —— 见 [secondPasswordOf]）。
  /// 账号页的「解锁 / 上锁」按钮直接改它。
  SecondPassword get secondPassword => secondPasswordOf(uid);

  /// 服务端说这个账号有二级密码吗（登录回包 `user.secondPassword.havePwd`）。
  bool get hasSecondPassword => secondPassword.hasPassword;

  /// 断线事件（原因，透传连接层，P5-Q2A 状态回落的权威数据源）。
  Stream<String> get closed => conn.closed;

  /// 服务端推送流（心跳/踢人之外的服务器主动消息，如 `onQuestFinish`）。
  Stream<Msg> get pushes => conn.pushes;

  // ------------------------------------------------------------------

  /// 上一次登录成功的 gate（进程内记忆；下次优先复用它）。
  static String? _lastGoodGate;

  /// 测试用：忘掉上次成功的 gate，避免用例之间互相影响。
  static void resetGateMemoryForTest() => _lastGoodGate = null;

  /// 连上正式服并完成 auth。
  static Future<GameSession> connect({
    required int uid,
    required String token,
    required Logger log,
    String? gateOverride,
    Duration timeout = _kConnectTimeout,
    GateOpenFn? openGate,
  }) async {
    // 官方 `zm5.as:156` 是从 8 台里随机选；我们以前固定第一台，那一台抽风时
    // 所有新登录都超时（2026-10-31 日志 7 次 gate 超时全是 82.157.236.253）。
    // 这里：上次成功的优先，失败自动换下一台；最多 3 台 / 总 15 秒。
    final candidates =
        gateCandidates(override: gateOverride, lastGood: _lastGoodGate);
    final budget = Stopwatch()..start();
    final tried = <String>[];
    Object? lastError;
    PomeloConnection? gate;
    var gateMs = 0;

    for (final host in candidates) {
      if (tried.length >= gateFailoverTries) break;
      final remaining = gateFailoverBudget - budget.elapsed;
      if (remaining <= Duration.zero) break;
      // 调用方显式给了更短的 timeout 就尊重它（测试 / 诊断会传短值）。
      final perTry = timeout < gateAttemptTimeout ? timeout : gateAttemptTimeout;
      final attemptTimeout = remaining < perTry ? remaining : perTry;

      tried.add(host);
      // 多账号同时上线时错开一点，别让 SYN 同时打满同一个 IP。
      await GatePacer.instance.wait();
      final attempt = Stopwatch()..start();
      try {
        gate = await (openGate == null
            ? PomeloConnection.open(
                host: host,
                port: gatePort,
                sni: sniFor(host),
                log: log,
                tag: 'gate',
                timeout: attemptTimeout,
                quiet: true,
              )
            : openGate(host, sniFor(host), attemptTimeout));
        _lastGoodGate = host;
        gateMs = attempt.elapsedMilliseconds;
        log.debug('game', 'gate 建连完成：$host:$gatePort'
            '（第 ${tried.length} 台，$gateMs ms）');
        break;
      } on Object catch (e) {
        lastError = e;
        log.debug('game', 'gate 建连失败：$host:$gatePort'
            '（第 ${tried.length} 台，${attempt.elapsedMilliseconds}ms）：'
            '${Logger.redact('$e')}');
      }
    }
    if (gate == null) {
      _lastGoodGate = null;
      throw GateUnreachable(
        tried: List<String>.unmodifiable(tried),
        cause: lastError ?? '未知错误',
      );
    }

    final gateHost = tried.last;
    final gateSni = sniFor(gateHost);

    // 分段计时：连游戏服是四段（gate 建连 → queryEntry → 游戏服建连 → auth），
    // 「网络连接超时」定位不到是哪一段；这里只加 debug 日志，不改行为、不改超时。
    final seg = Stopwatch()..start();

    Object? query;
    try {
      query = await gate.request(
        'gate.gateHandler.queryEntry',
        <String, Object?>{'uid': uid},
        timeout: timeout,
      );
    } on Object catch (e) {
      log.debug('game',
          'queryEntry 失败（${seg.elapsedMilliseconds}ms）：${Logger.redact('$e')}');
      rethrow;
    } finally {
      await gate.close();
    }

    final code = codeOf(query);
    if (code != 200) {
      throw SessionException('queryEntry 失败：${clip(Logger.dump(query), 300)}');
    }
    final host = pick<String>(query, 'host');
    final port = pick<num>(query, 'port');
    if (host == null || port == null) {
      throw SessionException('queryEntry 未返回 host/port：${Logger.dump(query)}');
    }
    final queryMs = seg.elapsedMilliseconds;

    // connector 沿用 gate 的 SNI —— 与 tools/refimpl/client.py 实测行为一致
    seg.reset();
    final PomeloConnection conn;
    try {
      conn = await PomeloConnection.open(
        host: host,
        port: port.toInt(),
        sni: gateSni,
        log: log,
        tag: 'game',
        timeout: _kGameConnectTimeout,
        quiet: true,
      );
    } on Object catch (e) {
      log.debug('game', '游戏服建连失败：$host:${port.toInt()}'
          '（${seg.elapsedMilliseconds}ms）：${Logger.redact('$e')}');
      throw GameNodeUnreachable(
        host: host,
        port: port.toInt(),
        cause: e,
      );
    }
    final gameMs = seg.elapsedMilliseconds;

    final session = GameSession._(conn, log, uid, token);
    seg.reset();
    try {
      session.authBody = await conn.request(
        'connector.entryHandler.auth',
        <String, Object?>{'token': token, 'userAgent': browserUserAgent},
        timeout: _kAuthTimeout,
      );
    } on Object catch (e) {
      await conn.close();
      log.debug(
          'game', 'auth 失败（${seg.elapsedMilliseconds}ms）：${Logger.redact('$e')}');
      throw SessionException('auth 失败：$e');
    }
    final authMs = seg.elapsedMilliseconds;
    log.debug(
      'game',
      '连接详情：gate $gateHost:$gatePort（第 ${tried.length} 台，$gateMs ms）'
      ' → $host:${port.toInt()}（$gameMs ms）'
      ' → auth $authMs ms（query $queryMs ms，heartbeat ${conn.heartbeatSeconds}s）',
    );

    final authCode = codeOf(session.authBody);
    if (authCode != 200) {
      final body = session.authBody;
      await conn.close();
      throw SessionException('auth 返回 code=$authCode：${clip(Logger.dump(body), 300)}');
    }

    final user = (session.authBody is Map)
        ? (session.authBody as Map)['user']
        : null;
    final name = (user is Map) ? user['name'] : null;
    final slotCount = (user is Map && user['recordCount'] is num)
        ? (user['recordCount'] as num).toInt()
        : 0;
    // 二级密码是否存在 = 登录回包给的（`RecordUserManager.as:103`），不是存档字段。
    session.secondPassword
      ..log = log // 诊断用：解锁/上锁/502 都会打这个实例的编号
      ..hasPassword = hasSecondPasswordOf(session.authBody);
    // 只打这个标志的原始值与类型（`true` / `1` / `"1"` 都出现过的坑），
    // **绝不打印** question / 密码 / token 等任何其它字段。
    final havePwdRaw = rawHavePwdOf(session.authBody);
    // 诊断用：登录用的是哪个"二级密码实例"（配合解锁/跳过的 #编号 一起看）。
    log.debug('sp', '登录绑定实例 #${session.secondPassword.id}'
        '（${session.secondPassword.uid4}）');
    log.debug('game', 'auth user.secondPassword: 有=${session.secondPassword.hasPassword}'
        ' havePwd=$havePwdRaw(${havePwdRaw.runtimeType})');
    session
      ..roleName = '${name ?? ''}'
      ..slotCount = slotCount
      ..gateHost = gateHost
      ..gateAttempts = tried.length
      ..gameHost = host
      ..gamePort = port.toInt()
      ..connectMs = budget.elapsedMilliseconds;

    return session;
  }

  // ------------------------------------------------------------------

  /// **二级密码注入的单点**（用户要求：不把二级密码的逻辑塞进每个功能里）。
  ///
  /// 所有游戏请求最终都走 `PomeloConnection.request`，其上层只有两个入口 ——
  /// `RequestGate.request`（任务管线）与 `BagOps._send`（背包直连）——
  /// 两者都以本方法为准，故在这里统一：**方案 A** 未解锁时受保护路由不发包
  /// （[sendWithSecondPasswordGuard]），已解锁时注入官方那一个 `password` 字段
  /// （`RequestProxy.as:97`），并按 `502` 清空解锁态（`:100-112`）。
  ///
  /// [skipSecondPassword]：**官方对「战斗类道具」不查二级密码** ——
  /// `controllers/item/UseItemCmd.as:115-118`：`propVo.isBattle == 1` 时
  /// `hasPasswordCheck = false`，于是走 `:141` 的直连通道（**不塞 password**）。
  /// 调用方按 `Prop[id].isBattle` 判定后传 true（见 `RunService._makeGate`），
  /// 这里据此**不拦、也不注入**（与官方同构）。
  Future<Object?> request(String route, Object? body,
          {Duration timeout = _kRequestTimeout,
          bool skipSecondPassword = false}) =>
      sendWithSecondPasswordGuard(
        secondPassword,
        route,
        body,
        (r, b) => conn.request(r, b, timeout: timeout),
        log: _log,
        skipSecondPassword: skipSecondPassword,
      );

  /// 读取第 [index] 个存档槽。返回 `{code, info}`。
  Future<Object?> entry({int index = 0}) async {
    slot = index;
    // 进了哪一档由登录流在 info 级报（`{账号} 进入档N`），这里不再重复一条 debug。

    final resp = await request(
      'connector.entryHandler.entry',
      <String, Object?>{'index': index, 'userAgent': browserUserAgent},
      timeout: _kEntryTimeout,
    );
    if (codeOf(resp) != 200) {
      throw SessionException('entry 失败：${clip(Logger.dump(resp), 300)}');
    }
    return resp;
  }

  Future<void> close() => conn.close();

  /// 前台 → 后台：挂起「判死」看门狗（**不动回心跳**）。
  /// 见 `PomeloConnection.suspendKeepAlive` 的依据说明。
  void suspendKeepAlive() => conn.suspendKeepAlive();

  /// 后台 → 前台：按「最近一次收包」判活。
  ///
  /// `true` = 还活着（看门狗已复位）；`false` = 已经死了/判不了，
  /// 由 [SessionRegistry] 决定要不要走一次恢复。
  bool resumeKeepAlive() => conn.resumeKeepAlive();

  bool get isClosed => conn.isClosed;
}

/// **方案 A（P4 单点）：二级密码守卫下的单条发包** —— [GameSession.request] 的唯一实现。
///
/// 判据 = [SecondPassword.blockReason]：**账号设了二级密码却当前未解锁**、且 [route]
/// 是受保护路由时 → **这一包一个都不发**，返回一条 `code != 200` 的拦截哨兵
/// （`error` = 面向用户的原因，如「需要二级密码，请到账号页解锁」），按「跳过」处理。
/// 其余情况：把 [SecondPassword.before] 注入后的 [body] 发出去，回包给
/// [SecondPassword.after]（`502` → 清解锁，官方 `RequestProxy.as:100-112`）。
///
/// [skipSecondPassword]：**官方对战斗类道具（`isBattle == 1`）根本不走密码通道**
/// （`UseItemCmd.as:115-118` / `:141`）→ 这类请求既**不拦**也**不注入** password。
///
/// **顶层函数**（不捕获实例）便于单测直接验「未解锁 → 不发包 + 给原因」。
Future<Object?> sendWithSecondPasswordGuard(
  SecondPassword password,
  String route,
  Object? body,
  Future<Object?> Function(String route, Object? body) send, {
  Logger? log,
  bool skipSecondPassword = false,
}) async {
  if (skipSecondPassword) return send(route, body);
  final reason = password.blockReason(route);
  if (reason != null) {
    log?.warn('game', '⏭ 跳过：$reason');
    return <String, Object?>{
      'code': 503,
      'error': reason,
      'gate': true,
      'secondPassword': true,
    };
  }
  final resp = await send(route, password.before(route, body));
  password.after(resp);
  return resp;
}

/// 会话级失败（进日志，不重试）。
class SessionException implements Exception {
  const SessionException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// **登录入口（gate）全部连不上** —— 与「区服节点连不上」区分开。
///
/// 2026-10-31 日志：7 次 gate 超时全是固定第一台 `82.157.236.253:3010`；
/// 用户看到的“经常连不上游戏端口”主要就是它。换几台入口仍超时才抛这个。
class GateUnreachable extends SessionException {
  GateUnreachable({required this.tried, required this.cause})
      : super('4399 登录入口连不上（网络波动，不是密码或区服问题）'
            '：已试 ${tried.length} 台入口，等几秒再点「登录」');

  /// 实际尝试过的 gate IP（只进日志，不进 UI）。
  final List<String> tried;

  /// 最后一次原始异常（只进日志，不进 UI）。
  final Object cause;
}

/// **游戏服（connector）建连失败** —— 官方 `SocketProxy.onIoError` 的等价物。
///
/// 门牌（gate）已经正常应答、`queryEntry` 也给了地址，只有**这个区服节点**
/// 连不上（`tmp/zm5.log` 2026-10-29：景言被判到 `g1:3210`，该端口 12 秒无回包，
/// 同机 gate 3010 与其它节点的 g5/g8 都通）。官方遇此提示「服务器连接失败请刷新」
/// 并在随机 9~13 秒后重连（`LoginSocketProxy.onClose` / `reConnect`）。
class GameNodeUnreachable extends SessionException {
  const GameNodeUnreachable({
    required this.host,
    required this.port,
    required this.cause,
  }) : super('区服服务器连不上');

  final String host;
  final int port;

  /// 原始异常（只进日志，不进 UI）。
  final Object cause;
}

/// 是不是「登录态被判失效」（token 过期 / 被顶号，服务端常直接断开）？
///
/// 调用方据此决定是否**换凭据重新登录**（刷新，不是同凭据重试，P1 不变）。
bool isAuthInvalidError(Object e) {
  final m = '$e';
  return m.contains('auth 失败') || m.contains('auth 返回 code=');
}
