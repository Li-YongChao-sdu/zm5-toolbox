/// 账号模型。纯 data class，无 IO。
library;

import 'plan.dart';

/// 槽位信息接口：只暴露可执行性规则需要的字段（避免 tasks 层依赖具体 SlotInfo）。
abstract class SlotInfoRef {
  int get roleLevel;
}

/// 登录态 = **凭据态**（不是游戏连接）：只有拿到 uid/token 才是 `ok`。
///
/// 生命周期：`none`（未登录）→ `loggingIn`（进行中）→ `ok` / `failed`。
///
/// **运行时态，不落盘**（对齐官方 `GameData.isLogin` 不持久化）：
/// 每次启动所有账号都是 `none`（未登录、零校验），点「登录」才进入流转。
enum LoginState { none, loggingIn, ok, failed }

extension LoginStateLabel on LoginState {
  String get label => switch (this) {
        LoginState.none => '未登录',
        LoginState.loggingIn => '登录中',
        LoginState.ok => '已登录',
        LoginState.failed => '登录失败',
      };
}

/// 一个存档槽（`账号 × 槽 × 方案` 的中间层）。
///
/// 状态来自 `connector.entryHandler.auth` 的 `user.records`：
///  * `-1` = 还没探测过；
///  * `0`  = 空槽；
///  * `1`  = 有存档。
///
/// 槽内有两个角色：`p1`（主角色）与 `p2`（副角色，如档 0 的瑶瑶+二郎神）。
class SlotInfo implements SlotInfoRef {
  SlotInfo({
    required this.index,
    this.status = -1,
    this.roleName = '',
    this.roleLevel = 0,
    this.roleName2 = '',
    this.roleLevel2 = 0,
    this.probedAt,
    this.createdAt,
    this.blockTime,
    this.hasStudent = false,
    this.slotSettings = const SlotSettings(),
    List<SlotPlan>? plans,
  }) : plans = plans ??
            <SlotPlan>[
              SlotPlan(
                id: defaultPlanId,
                name: '默认方案',
                steps: <PlanStep>[],
              ),
            ];

  /// 旧数据迁移时的固定方案 id。
  static const String defaultPlanId = 'plan:default';

  /// 槽位号（0 起）。
  final int index;

  /// `-1` 未探测 / `0` 空槽 / `1` 有存档。
  int status;

  /// 主角色（`records[i].p1`）；entry 读到后回填。
  String roleName;
  @override
  int roleLevel;

  /// 第二角色（`records[i].p2`）；没有则空。
  String roleName2;
  int roleLevel2;

  /// 最近一次探测时间。
  DateTime? probedAt;

  /// 存档创建时间（`records[i].createTime`，官方 `RecordUserVo`，epoch 毫秒）。
  /// **运行时态元数据，不落盘**（与 `roleName`/`roleLevel` 同口径）：每次登录 /
  /// 刷新从 `user.records` 重新带回；`0`/缺失 = 未知（null）。
  DateTime? createdAt;

  /// 封号到期时间（官方 `RecordUserVo.blockTime`，epoch 毫秒）。**运行时态，不落盘**。
  /// 只有 [banned] 时有意义；官方对「全区封停」下发 `32503651200000`
  /// （3000-01-01，等价于永久），见 `RecordUserManager.init:73-77`。
  DateTime? blockTime;

  /// 是否封号（官方 `RecordUserVo.status == 3`，`RecordView` 画封条并禁止进入）。
  bool get banned => status == 3;

  /// 是否「永久封号」（官方全区封停的哨兵时间 = 3000-01-01 起）。
  bool get permanentBan =>
      blockTime != null && blockTime!.year >= 3000;

  // 注：存档**内容**（整档 `info` / 背包 `bag`）**不在这里** ——
  // 唯一权威源是会话存档镜像 `services/save_state/core.dart` 的 `SaveState`
  // （`SessionRegistry` 持有，`registry.saveState(id)`）。原先这里的两份副本
  // （`info` / `bag` / `bagAt`）已删（2026-10-17 收口，P4）：读存档一律走镜像，
  // 本类只留**账号卡片元数据**（status / 角色名 / 等级 / 师徒 / 方案）。

  /// 是否有徒弟（`getApprenticeshipSimpleData` 的 `my.userdata` 非空）。
  /// 探测时回填；授课任务据此判断能否执行。师父关系用 `info.masterUid` 判断。
  bool hasStudent;

  /// 这个存档的**存档级设置**（对该存档所有任务生效，随存档落盘）。
  /// 读不到旧数据时用默认值（全部关闭）。
  SlotSettings slotSettings;

  /// 这个槽的方案列表（**可以为 0 个** —— 用户可把方案全删光；
  /// 只有全新槽才会补一个默认方案，步骤默认为空）。
  List<SlotPlan> plans;

  /// 默认方案（= 首个方案）的步骤；`RunTarget` 不带清单时的兜底。
  ///
  /// 方案被删到 0 个时安全返回空清单（原来 `plans.first` 会直接崩）。
  List<PlanStep> get dailies =>
      plans.isEmpty ? const <PlanStep>[] : plans.first.steps;

  bool get probed => status >= 0;
  bool get occupied => status == 1;

  String get label => '档$index';

  /// 槽内角色汇总文案（`p1、p2`，只列非空）。
  String get rolesLabel =>
      [roleName, roleName2].where((n) => n.isNotEmpty).join('、');

  /// **只落盘用户配置**（`index` + `plans`）。
  ///
  /// `status/角色名/师徒` 都是**会话运行时态，不落盘**（官方同构：
  /// `PlayerInfoVO`/`BagModelManager` 只在内存，退出即丢 —— 整档与背包更不落盘，
  /// 它们只在会话镜像里）——重启后为「未探测」，登录进入档再补。
  /// 删掉的键旧 store.json 里若有，读取时忽略。
  Map<String, Object?> toJson() => {
        'index': index,
        'plans': plans.map((p) => p.toJson()).toList(),
        'slotSettings': slotSettings.toJson(),
      };

  factory SlotInfo.fromJson(Map<String, Object?> j) {
    // 区分「没有 plans 键」（旧数据 / 新槽 → 补一个默认方案）与
    // 「有 plans 键但为空数组」（用户把方案删光了 → **如实保留 0 个**）。
    final raw = j['plans'];
    if (raw is! List) {
      return SlotInfo(
        index: (j['index'] as num?)?.toInt() ?? 0,
        slotSettings: SlotSettings.fromJson(j['slotSettings']),
      );
    }
    final plans = raw
        .whereType<Map>()
        .map((e) => SlotPlan.fromJson(Map<String, Object?>.from(e)))
        .toList();
    return SlotInfo(
      index: (j['index'] as num?)?.toInt() ?? 0,
      plans: plans,
      slotSettings: SlotSettings.fromJson(j['slotSettings']),
    );
  }
}

/// 存档级设置：只属于某一个存档、对该存档下所有任务生效的开关集合。
///
/// 纯用户配置（不是游戏存档内容），随 [SlotInfo.toJson] 落盘；新增开关时
/// 在这里加字段并更新序列化，旧数据缺字段一律取默认值（关闭）。
class SlotSettings {
  const SlotSettings({this.bagWarehouse = false, this.gemAlgo = false});

  /// 背包-仓库算法（**双向**，2026-11-06）：
  /// * 用材料前 → 从仓库 + 背包检索，把需要的材料搬回背包（`ensureItemNeeds`）；
  /// * 领物品前格子不够 → 一键入库直到仓库存满（`freeBagRoom`）。
  ///
  /// 默认关闭；关闭时所有任务行为与不开启时完全一致（`Stock` 自己把
  /// `bagAndWarehouse` 退化成 `bag`）。
  final bool bagWarehouse;

  /// 装备-宝石算法（**单向统计 + 精确取放**，2026-11-10 用户拍板）：
  /// * 统计范围 = 全身所有宝石（1p/2p 在穿、背包装备、宠物装备、背包/仓库散装）；
  /// * 宝石合成需要某颗已镶嵌的宝石时，可**指定卸下那一颗**（不整件一键卸）；
  /// * 宝石镶嵌任务在镶完 p1 后，把剩余散装宝石继续镶到有空孔的装备上，腾背包格子。
  ///
  /// 默认关闭；关闭时宝石任务只看背包/仓库散装宝石，与原来一致。
  final bool gemAlgo;

  SlotSettings copyWith({bool? bagWarehouse, bool? gemAlgo}) => SlotSettings(
    bagWarehouse: bagWarehouse ?? this.bagWarehouse,
    gemAlgo: gemAlgo ?? this.gemAlgo,
  );

  Map<String, Object?> toJson() => {
    'bagWarehouse': bagWarehouse,
    'gemAlgo': gemAlgo,
  };

  factory SlotSettings.fromJson(Object? raw) {
    if (raw is! Map) return const SlotSettings();
    return SlotSettings(
      bagWarehouse: raw['bagWarehouse'] == true,
      gemAlgo: raw['gemAlgo'] == true,
    );
  }
}

/// 一个游戏账号。
///
/// 凭据只落在**本地数据目录**（不在仓库里），日志与 UI 一律走脱敏。
class Account {
  Account({
    required this.id,
    required this.label,
    required this.username,
    this.password = '',
    this.uid,
    this.token = '',
    this.roleName = '',
    this.proxy = '',
    this.secondPassword = '',
    this.lastRunAt,
    this.loginState = LoginState.none,
    this.lastLoginAt,
    this.loginMessage = '',
    this.defaultSlot,
    List<SlotInfo>? slots,
    Map<String, String>? webCookies,
  })  : slots = slots ?? <SlotInfo>[SlotInfo(index: 0)],
        webCookies = webCookies ?? <String, String>{};

  /// 本地主键（不是游戏里的 uid）。
  final String id;

  /// 显示名。
  String label;

  /// 4399 账号名。
  String username;

  /// 4399 密码。仅用于自动重新登录；日志/UI 不得明文展示。
  String password;

  /// 4399 uid（`get_role_info.php` 拿到的）。
  int? uid;

  /// 游戏会话 token：`uid|user|name|timestamp|sign`。
  String token;

  /// 游戏内角色名（token 第 3 段 / entry 返回）。
  String roleName;

  /// **默认存档**：登录后自动进入的档；null = 未设置（登录后不选档，
  /// 由用户在「存档」Tab 点一个档进入）。用户配置，**落盘**。
  int? defaultSlot;

  /// 4399 网页登录态 Cookie：`user_auth` **免密**换 token 用（源码 LoginProxy.getAuth）。
  /// 与密码同级敏感，只落本地数据目录，日志/UI 不得展示。
  Map<String, String> webCookies;

  /// 可选代理，形如 `127.0.0.1:7890`，空 = 直连。
  String proxy;

  /// **游戏内二级密码**（不是 4399 密码）：出售道具 / 使用物品 / 一键开启这三条
  /// 路由服务端要它，缺了就回 `code=502`（官方 `RequestProxy.as:97/100-112`）。
  ///
  /// **可选**：没填就是没填（账号页不显示解锁按钮，或解锁时提示先填）。
  /// 与 4399 密码同级敏感：**只落本地数据目录**，列表/日志/详情一律脱敏。
  /// 解锁时它被拷进**会话内存**（`GameSession.secondPassword`），会话结束即丢。
  String secondPassword;

  DateTime? lastRunAt;

  /// 登录态（凭据态，见 [LoginState]）。**运行时态，不落盘** ——
  /// 对齐官方 `GameData.isLogin`：启动恒 `none`（未登录），点「登录」才进入
  /// `loggingIn → ok/failed`，仅在本次会话内有效。
  LoginState loginState;

  /// 最近一次登录成功时间（唯一落盘的登录相关字段，纯历史展示）。
  DateTime? lastLoginAt;

  /// 最近一次登录失败原因（脱敏，不含凭据）。**运行时态，不落盘**。
  String loginMessage;

  /// 存档槽（至少有一个：新建账号默认给未探测的档 0）。
  List<SlotInfo> slots;

  /// 是否已经具备连接条件。
  bool get canConnect => uid != null && token.isNotEmpty;

  /// 按槽号取；不存在返回 null。
  SlotInfo? slotOrNull(int index) {
    for (final s in slots) {
      if (s.index == index) return s;
    }
    return null;
  }

  /// 按槽号取；不存在则补一个未探测的占位槽并返回。
  SlotInfo ensureSlot(int index) {
    final existing = slotOrNull(index);
    if (existing != null) return existing;
    final s = SlotInfo(index: index);
    slots.add(s);
    slots.sort((x, y) => x.index.compareTo(y.index));
    return s;
  }

  /// 这个槽的默认方案步骤（槽不存在 = 空清单）。
  List<PlanStep> dailiesOf(int index) =>
      slotOrNull(index)?.dailies ?? const <PlanStep>[];

  /// 用服务端探测结果刷新槽位：已有方案/勾选保留，状态与探测时间以服务端为准；
  /// 角色名/等级：探测带回的非空值覆盖，空的保留旧值；本地多出的未探测槽保留。
  void mergeSlots(
      Iterable<
          ({
            int index,
            int status,
            String roleName,
            int roleLevel,
            String roleName2,
            int roleLevel2,
            DateTime? createdAt,
            DateTime? blockTime,
          })> probed,
      {required DateTime at}) {
    final old = <int, SlotInfo>{for (final s in slots) s.index: s};
    final out = <SlotInfo>[];
    for (final p in probed) {
      final o = old[p.index];
      out.add(SlotInfo(
        index: p.index,
        status: p.status,
        roleName: p.roleName.isNotEmpty ? p.roleName : o?.roleName ?? '',
        roleLevel: p.roleLevel > 0 ? p.roleLevel : o?.roleLevel ?? 0,
        roleName2: p.roleName2.isNotEmpty ? p.roleName2 : o?.roleName2 ?? '',
        roleLevel2:
            p.roleLevel2 > 0 ? p.roleLevel2 : o?.roleLevel2 ?? 0,
        probedAt: at,
        // 存档内容（整档 / 背包）不在槽里 —— 探测也不带它（唯一权威源是会话镜像）。
        hasStudent: o?.hasStudent ?? false, // 关系数据探测不带，旧值保留
        plans: o?.plans, // null → 新槽给一个默认方案
        // 存档级设置探测不返回，必须保留旧值，否则每次登录/执行后刷新都会被重置成关闭。
        slotSettings: o?.slotSettings ?? const SlotSettings(),
        createdAt: p.createdAt ?? o?.createdAt, // 不变的量，新值优先、空保留旧值
        blockTime: p.blockTime ?? o?.blockTime,
      ));
    }
    for (final s in slots) {
      if (!probed.any((p) => p.index == s.index)) out.add(s);
    }
    out.sort((x, y) => x.index.compareTo(y.index));
    slots = out;
  }

  Map<String, Object?> toJson() => {
        'id': id,
        'label': label,
        'username': username,
        'password': password,
        'uid': uid,
        'token': token,
        'roleName': roleName,
        'defaultSlot': defaultSlot,
        'webCookies': webCookies,
        'proxy': proxy,
        'secondPassword': secondPassword,
        'lastRunAt': lastRunAt?.toIso8601String(),
        // loginState/loginMessage 是运行时态，**不落盘**（对齐官方
        // GameData.isLogin 不持久化：每次启动都从「未登录」开始，零校验）。
        'lastLoginAt': lastLoginAt?.toIso8601String(),
        'slots': slots.map((s) => s.toJson()).toList(),
      };

  factory Account.fromJson(Map<String, Object?> j) {
    final slots = ((j['slots'] as List?) ?? const [])
        .whereType<Map>()
        .map((e) => SlotInfo.fromJson(Map<String, Object?>.from(e)))
        .toList(growable: true);
    return Account(
        id: j['id'] as String,
        label: j['label'] as String? ?? '',
        username: j['username'] as String? ?? '',
        password: j['password'] as String? ?? '',
        uid: (j['uid'] as num?)?.toInt(),
        token: j['token'] as String? ?? '',
        roleName: j['roleName'] as String? ?? '',
        defaultSlot: (j['defaultSlot'] as num?)?.toInt(),
        webCookies: ((j['webCookies'] as Map?) ?? const {})
            .map((k, v) => MapEntry('$k', '$v')),
        proxy: j['proxy'] as String? ?? '',
        secondPassword: j['secondPassword'] as String? ?? '',
        lastRunAt: j['lastRunAt'] == null
            ? null
            : DateTime.tryParse(j['lastRunAt'] as String),
        // loginState/loginMessage 恒回默认值：旧 store.json 里的残留键一律
        // 忽略（对齐官方：启动即未登录，登录只在点击后发生、只活在内存里）。
        lastLoginAt: j['lastLoginAt'] == null
            ? null
            : DateTime.tryParse(j['lastLoginAt'] as String),
        slots: slots.isEmpty ? <SlotInfo>[SlotInfo(index: 0)] : slots,
      );
  }
}
