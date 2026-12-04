/// 游戏数据表：从客户端配置表里抠出来的**只读事实**。
///
/// 这些表以前只存在于 `ref/` 的配置导出里，谁要用谁现场查；现在收一处，
/// 助手与抓包工具共用一份，改的时候只改这里。
library;

/// 上古蛮荒（官方模块 `teamThree`）的 13 关：`dungeonId -> 关卡名`。
///
/// 来源：配置表 `Dungeon.json` 的 `1400101~1400113`（`onlineCopy=1`、
/// `teamMinNum=2`），逐字一致，含表里的生僻字。
///
/// 为什么只放这 13 关、不把 979 条副本全塞进来：目前只有「蛮荒联机局」需要
/// 按名字落盘（有战斗服、有 `keyOperation`，回放才有意义）。单人版
/// `1410101~1410113` 虽然也是蛮荒，但官方在房里只有一个人时直接走
/// `createSinglePlayerCopy`（`docs/mech/multiplayer.md` §1），没有战斗服、
/// 没有路由流程。要扩别的玩法时按同样格式加一张表，别往这张里混。
const Map<int, String> kManhuangMaps = <int, String>{
  1400101: '九江穴',
  1400102: '瑶碧山',
  1400103: '太山',
  1400104: '鹿吴之山',
  1400105: '谯明之河',
  1400106: '小次之山',
  1400107: '极渊',
  1400108: '北极柜山',
  1400109: '荒域',
  1400110: '圭阝山',
  1400111: '钩吾山谷',
  1400112: '洪蒙金山',
  1400113: '北冥',
};

/// 玩法的对外短名（文件名里用短的，不写「上古蛮荒」四个字占地方）。
const String kManhuangModeName = '蛮荒';

/// 蛮荒联机关的副本 id 区间（闭区间）。检测「这是不是蛮荒局」用它，
/// 比 `containsKey` 更宽松：将来加关卡时，即使名字还没补进表里也能识别出来。
const int kManhuangDungeonMin = 1400101;
const int kManhuangDungeonMax = 1400113;

/// 这个副本 id 是不是蛮荒联机关卡。
bool isManhuangDungeon(int? dungeonId) =>
    dungeonId != null &&
    dungeonId >= kManhuangDungeonMin &&
    dungeonId <= kManhuangDungeonMax;

/// 关卡名；不在表里就返回 `null`（调用方用 `副本<id>` 兜底，不猜名字）。
String? manhuangMapName(int? dungeonId) =>
    dungeonId == null ? null : kManhuangMaps[dungeonId];
