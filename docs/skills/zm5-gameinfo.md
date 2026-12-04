# zm5-gameinfo

> **用途**：取《造梦西游5》当前配置包（cg1）并解析成配置表 JSON，或查当前客户端版本。需要某张配置表（Activity / BlackMarket / TeacherLearn / VIP / LevelBag…）、游戏更新、或刷新 docs/GAME-REF 基线时用。
> **状态**：现行（流程正文）。流程正文唯一出处 = 本文件；各 agent 工具的 skill 目录只留指针（`.opencode/skills/zm5-gameinfo/SKILL.md` 指向本文件）。

线上版本 → 配置包 → 配置表 JSON。**只读网络与只读文件，不发任何游戏业务包。**

## 一、事实（唯一出处：`docs/GAME-REF.md` §5）

**不要在本 skill 重挖或复述**。资源根、入口页字母的坑（会重复 / 会没有 / 推导不出）、清单名在主 SWF 里硬编码、
防盗链（不带 `Referer` 拿 23,832B 存根且 HTTP 200）、`cg1_*.swf` **不是 SWF 容器**（裸 AMF3）、
版本从 `zmhj2.htm` 的 href 取（**不从公告取**）、「需要的表」唯一出处 = `app/lib/gameinfo/cg1.dart` 的 `hotTables`
—— 全部写在 **[`docs/GAME-REF.md`](../GAME-REF.md) §5**。本 skill 只讲**怎么跑**。

## 二、解析格式

```
# cg1（裸 AMF3，从头读）
head = readObject()            # {fn: 397}
for _ in range(fn):
    entry = readObject(); entry.inflate()      # zlib
    w = entry.readObject()                     # {ver, data, prefixName}
    ver==2: data.uncompress("lzma") -> readObject()     # ★ 实测 397/397 全是 ver==2
    else:   data.uncompress()       -> toString()
```

- 实测 **397 表，394 解析成功**（`filterworld`/`MAi`/`Skill` 失败，与本项目无关）；**全部 `ver==2`（LZMA）**，0 张 zlib。
- `swf/scripts/gen_gameinfo.py` 是这套语义的 Python 实现（AMF3 + zlib + lzma，纯标准库）。

## 三、定位清单名的两条路（性能实测）

| 方案 | 成本 | 说明 |
|---|---|---|
| **日期降序扫描**（推荐） | **4 次 HEAD / ~0.7 s / 0 字节** | 资源日期 ≤ 今天，从今天往回 HEAD，第一个 200 即当前。**旧版文件都还在**，所以必须**降序取第一个**，不能升序 |
| 读主 SWF（确定性兜底） | 2.33 MB 下载(286 ms) + LZMA 解容器(原生 166 ms；**纯 Dart 会慢 10~30×**) | SWF 是 **ZWS(LZMA)**；布局 `8B头 + 4B压缩长度 + 5B props + 原始流`（`dict_size=0` 视为 8 MB） |

> 主 SWF 只在"扫描失败"时用。SWF 也可能是 CWS(zlib)/FWS，见 `gen_gameinfo.py` 的 `swf_strings()`。

## 四、运行时只解「需要的表」（性能关键）

`hotTables` 的**唯一出处是 `app/lib/gameinfo/cg1.dart`**（改它必须同步 `swf/scripts/gen_gameinfo.py` 的 `HOT_TABLES`）。
**本 skill 不罗列清单**（会漂移）。
> Dart 侧：`Cg1Bundle.parse(cg1, only: hotTables)` **只解这些、跳过其余表**；实测全量 ~3s → 需要的表 **~300ms**（纯 Dart）。
> 基准脚本：`app/tool/bench_gameinfo.dart`。机制与「需要的表」口径见 `docs/GAME-REF.md` §5 / `docs/DEV.md` §11.4。

## 五、命令（开发期）

```powershell
. .\scripts\env.ps1           # 仓库根执行；带 Python + Flutter
python swf/scripts/gen_gameinfo.py --list                      # 看本地最新 bundle 的表清单
python swf/scripts/gen_gameinfo.py --fetch --props             # 拉线上最新 + 导出全表 + 刷 app/assets/props
python swf/scripts/gen_gameinfo.py --out swf/out/gameinfo      # 导出到指定目录
```

- `--fetch`：按上面链路刷新 `swf/downloads/`（v<版本>.swf / manifest / cg1_*.swf，**已带 Referer**）。
- 默认 bundle = `swf/downloads/` 里文件名最大的 `cg1_*.swf`。
- 全量表写 `swf/out/gameinfo/*.json`；`--props` 额外刷
  `app/assets/props/{props,activity,functionopen,monthcard}.json`。

## 六、兜底与旁证

- sda 目录整批搬家（罕见）→ 脚本拉不到时，用 `swf/scripts/read_inetcache.ps1`
  （WinINet `FindFirstUrlCacheEntry` 读 IE 缓存里的**真实 URL**）反推新地址，再更新本 skill + `swf/VERSION`。
- 旁证：微端目录 `%LOCALAPPDATA%\4399\GameLogin\Zmxyol\`、IE 缓存
  `%LOCALAPPDATA%\Microsoft\Windows\INetCache\IE\`（`v<版本>[n].swf` / `V47_x_*.png` / `cg1_*.swf`）。

## 禁止

- 不改 `app/` 代码（配置表是数据，改了走正常流程 + 测试）。
- 不对正式服发任何包。
