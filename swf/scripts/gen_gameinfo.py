# -*- coding: utf-8 -*-
"""GameInfo 提取器：cg1 bundle -> 配置表 JSON。

链路（唯一路径源见 swf/scripts/paths.py，勿硬编码盘符路径）：
    4399 游戏页 zmhj2.htm -> 入口页 v<版本><后缀>.htm -> 主 SWF v<版本>.swf
    -> 清单 assets/data/gameresources_<日期>_<序号>.xml
    -> 配置包 assets/data/cg1_<日期>_<序号>.swf
    -> 本脚本按 AssetLoader.parseFz 解析出各配置表

入口页后缀逐版变化且无语义（z -> m -> x），匹配时不猜字母，见 resolve_current_entry()。

parseFz 语义（客户端 AssetLoader.as）：
    head = readObject()            # {fn: N}
    for _ in range(N):
        entry = readObject(); entry.inflate()      # zlib
        w = entry.readObject()                     # {ver, data, prefixName}
        ver==2: data.uncompress("lzma"); fzDict[prefixName] = data.readObject()
        else:   data.uncompress();      fzDict[prefixName] = data.toString()

用法：
    python swf/scripts/gen_gameinfo.py --list                     # 只看本地已有 bundle 的表清单
    python swf/scripts/gen_gameinfo.py                            # 用最新的本地 cg1_*.swf 导出到 swf/out/gameinfo
    python swf/scripts/gen_gameinfo.py --fetch                    # 先按线上刷新到 swf/downloads 再导出
    python swf/scripts/gen_gameinfo.py --fetch --props            # 顺带更新 app/assets/props/*
"""
from __future__ import annotations

import argparse
import json
import lzma
import re
import struct
import sys
import urllib.request
import zlib
from pathlib import Path

sys.stdout.reconfigure(encoding="utf-8")

sys.path.insert(0, str(Path(__file__).resolve().parent))
from paths import DOWNLOADS, OUT, ROOT, read_version  # noqa: E402

GAME_PAGE = "https://www.4399.com/flash/zmhj2.htm"
# 资源根：来源见 swf/VERSION 注释（sda 目录固定，仅文件名带版本号）
BASE_DIR = "https://sda.4399.com/4399swf/upload_swf/ftp22/csya/20170622/1/"
UA = ("Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 "
      "(KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36")

OUT_DIR = OUT / "gameinfo"

# id 前 2 位 -> 表名（ItemVoManager.getPropConfigName）
TABLES = {
    "Prop": "10", "Equipment": "11", "Fashion": "12", "Magicweapon": "13",
    "Title": "14", "Wing": "15", "Feather": "16", "Pet": "17", "Card": "18",
    "Fairy": "19", "MonsterCard": "20", "Rune": "21", "FormationFlag": "22",
    "PetElf": "24", "PetBattleFuLu": "26", "WeaponSpirit": "28", "Emoji": "29",
    "MonthCard": "30",
}
# 不走 id 前缀、直接按 key 取的表
EXTRA_TABLES = {"FunctionOpen", "Activity", "MonthCard"}

# 运行时热表（与 Dart 侧 lib/gameinfo/cg1.dart 的 hotTables 保持一致）
HOT_TABLES = [
    "CreateRole", "Card", "Emoji", "Fairy", "Fashion", "MonthCard", "Monster",
    "MonsterCard", "PetBattleFuLu", "PetElf", "Skill", "UnionWarehouse",
    "WeaponSpirit", "WorldBoss",
    "Activity", "BlackMarket", "BlackMarket_activity", "BuffScene", "Challenge",
    "ChallengeApply", "ClimbHigh", "CloudLadder", "CloudLadderHelp", "Collect", "Common", "Compose", "ComposeLevel", "ConsumeConfig",
    "DailyTask", "DailyTaskHelper", "DailyTaskReward", "DailyTaskSignIn",
    "DemonTowerChallenge",
    "Double11Common", "Double11Dog",
    "DragonTreasureGuess", "DragonTreasureHelper",
    "DragonTreasureMap_0", "DragonTreasureMap_1", "DragonTreasureMap_11",
    "DragonTreasureMap_12", "DragonTreasureMap_13", "DragonTreasureMap_2",
    "DragonTreasureMap_3", "DragonTreasureTask",
    "Dungeon", "DungeonGrade", "DungeonHelper", "DungeonTower", "DungeonTreasureShare",
    "Drop", "EquAdvance", "Equipment", "EquRefine", "EquReset", "EXP", "FairyExp", "FairyFeed", "FairySend", "FairySendHelp", "Feather", "FeatherAdvance", "FormationFlag", "FunctionOpen",
    "Garden", "GardenLand", "GardenPlant",
    "GlobalBuy", "GrowthChallengeReward", "GrowthChallengeTask", "GrowthHelper", "GrowthNewPlayerTask",
    "Heart", "HeartLev", "HolidayWelfare", "HolidayWelfareHelper",
    "HolidayWelfareTask", "LandingReward", "LandingReward15", "LandingReward15Helper", "LevelBag", "Liveness",
    "LivenessReward", "Magicweapon", "MagicweaponAdvance", "MagicweaponEments", "MagicweaponLev", "Mail",
    "MazeDeploy", "MazeEvent", "MazeGoods", "MazeProp", "MazeReward", "Medical",
    "MonsterCardLottery", "MysteryShop", "NewPlayerTask", "ObjectType", "OnlineReward", "OpenPack",
    "Pet", "PetChallengeLayer", "PetChallengDungeon",
    "PetElfLottery", "PowerAttribute", "Prop", "PropExchange", "QualityColor", "Reward", "Rune", "Scene", "Shop", "SpeedDevelop", "Sweep", "TaskType", "Teacher", "TeacherLearn",
    "TimeEnergy", "Title", "TitleOpen", "VIP", "WhiteDragonHelper", "WhiteDragonReward", "WhiteDragonTask",
    "Wing", "WingFacade", "Wish", "WishCommon", "WorldBossHelper",
]


def display_version(ver: str) -> str:
    """`4750` -> `V47.5`；`4731` -> `V47.3.1`。"""
    if len(ver) < 3:
        return "v" + ver
    patch = "" if ver[-1] == "0" else "." + ver[-1]
    return "V%s.%s%s" % (ver[:-2], ver[-2], patch)


def dump_hot(fz: dict, out_dir: Path, bundle: Path) -> None:
    """只写 `_meta.json`（内置版本信息）。

    hotTables 不再内置（程序离线本就不可用，必须联网登录），运行时完全靠在线
    快照；内置只留 generatedTables（`DungeonArea` / `DungeonRoute` /
    `DemonTowerBoss`，由各自的 gen_* 脚本生成）。
    """
    out_dir.mkdir(parents=True, exist_ok=True)
    m = re.search(r"cg1_(\d{8})_\d+\.swf", bundle.name)
    ver = read_version().lstrip("v")
    (out_dir / "_meta.json").write_text(
        json.dumps({"version": ver, "display": display_version(ver),
                    "resourceDate": m.group(1) if m else ""},
                   ensure_ascii=False, separators=(",", ":")), encoding="utf-8")
    print("meta -> %s（_meta.json；hotTables 不再内置）" % out_dir)


# ---------------------------------------------------------------- AMF3
class Amf3:
    def __init__(self, b: bytes, i: int = 0):
        self.b = b
        self.i = i
        self.strs = []
        self.traits = []
        self.objs = []

    def u29(self) -> int:
        # 前 3 字节各 7 位，第 4 字节是完整 8 位（不是 7 位）。
        v = 0
        for i in range(4):
            c = self.b[self.i]
            self.i += 1
            if i == 3:
                return (v << 8) | c
            v = (v << 7) | (c & 0x7F)
            if not c & 0x80:
                return v
        return v

    def string(self) -> str:
        v = self.u29()
        if v & 1:
            n = v >> 1
            s = self.b[self.i:self.i + n].decode("utf-8", "replace")
            self.i += n
            if n:
                self.strs.append(s)
            return s
        return self.strs[v >> 1] if (v >> 1) < len(self.strs) else ""

    def value(self, m: int):
        self.i += 1
        if m in (0x00, 0x01):
            return None
        if m == 0x02:
            return False
        if m == 0x03:
            return True
        if m == 0x04:
            v = self.u29()
            return v - (1 << 29) if v & (1 << 28) else v
        if m == 0x05:
            v = struct.unpack(">d", self.b[self.i:self.i + 8])[0]
            self.i += 8
            return v
        if m == 0x06:
            return self.string()
        if m == 0x0A:
            return self.object()
        if m == 0x09:
            return self.array()
        if m == 0x07:
            return self.string()
        if m == 0x0C:
            n = self.u29() >> 1
            out = self.b[self.i:self.i + n]
            self.i += n
            return out
        raise ValueError("marker %#x at %d" % (m, self.i))

    def array(self):
        n = self.u29() >> 1
        self.u29()  # dense keys
        if n == 0:
            out = {}
            while self.b[self.i] != 0x01:
                k = self.string()
                out[k] = self.value(self.b[self.i])
                self.i += 1
            self.i += 1
            return out
        out = []
        for _ in range(n):
            out.append(self.value(self.b[self.i]))
        while self.b[self.i] != 0x01:
            k = self.string()
            if isinstance(out, list):
                out = {str(x): x for x in out}
            out[k] = self.value(self.b[self.i])
            self.i += 1
        self.i += 1
        return out

    def object(self):
        traits = self.u29()
        if (traits & 3) == 3:
            cnt = traits >> 4
            ext = (traits >> 3) & 1
            dyn = (traits >> 2) & 1
            self.string()
            names = [self.string() for _ in range(cnt)]
            obj = {}
            self.traits.append((cnt, ext, dyn, names))
            self.objs.append(obj)
        else:
            idx = traits >> 2
            cnt, ext, dyn, names = self.traits[idx]
            obj = {}
            self.objs.append(obj)
        for n in names:
            obj[n] = self.value(self.b[self.i])
        if dyn or ext:
            while self.b[self.i] != 0x01:
                n = self.string()
                obj[n] = self.value(self.b[self.i])
            self.i += 1
        return obj

    def reset_ctx(self):
        self.strs, self.traits, self.objs = [], [], []

    def read(self):
        self.reset_ctx()
        return self.value(self.b[self.i])


def try_inflate(b: bytes) -> bytes:
    for wbits in (15, -15):
        try:
            return zlib.decompress(b, wbits)
        except Exception:
            continue
    return b


def parse_fz(path: Path) -> dict:
    a = Amf3(path.read_bytes())
    head = a.read()
    fn = int(head.get("fn", 0)) if isinstance(head, dict) else 0
    out, fails = {}, 0
    for n in range(fn):
        try:
            entry = a.read()
        except Exception as e:
            print("  entry %d read FAIL @%d %r" % (n, a.i, e))
            break
        if isinstance(entry, bytes):
            try:
                w = Amf3(try_inflate(entry)).read()
            except Exception as e:
                fails += 1
                print("  entry %d wrap FAIL %r" % (n, e))
                continue
        elif isinstance(entry, dict):
            w = entry
        else:
            fails += 1
            continue
        if not isinstance(w, dict) or "prefixName" not in w:
            fails += 1
            continue
        ver, data, key = w.get("ver"), w.get("data"), w.get("prefixName")
        if not isinstance(data, (bytes, bytearray)):
            fails += 1
            continue
        data = bytes(data)
        try:
            if ver == 2:
                out[key] = Amf3(lzma.decompress(data, format=lzma.FORMAT_ALONE)).read()
            else:
                out[key] = try_inflate(data).decode("utf-8", "replace")
        except Exception as e:
            fails += 1
            if fails < 8:
                print("  entry %d %s ver=%s FAIL %r" % (n, key, ver, e))
    print("  fn=%d parsed=%d fails=%d" % (fn, len(out), fails))
    return out


# ---------------------------------------------------------------- fetch
def http_get(url: str) -> bytes:
    req = urllib.request.Request(url, headers={"User-Agent": UA, "Referer": GAME_PAGE})
    with urllib.request.urlopen(req, timeout=90) as r:
        return r.read()


def resolve_current_entry() -> str | None:
    """从游戏页 href 里找本作当前入口页 URL（形如 .../v4760x.htm）。

    后缀的形状和字母都不猜（实测 2026-10-13）：v4740z.htm -> v4750m.htm ->
    v4760x.htm 逐版变化，每个版本**只有一个** .htm（同版本其它字母全 404），
    而 .swf 永远叫 v<版本>.swf（不带后缀）；几个入口页 HTML 也完全一致 ——
    字母只是 4399 发布时的命名标签，没有微端/网页之类的语义。
    认本作靠的是 BASE_DIR（资源目录固定），不是字母。
    切分规则：版本号 = 紧跟 v 的那段数字，其后到 .htm 之前的都算后缀（可以没有，
    也可以带数字/下划线）。
    """
    html = http_get(GAME_PAGE).decode("utf-8", "replace")
    pat = re.compile(re.escape(BASE_DIR) + r"v(\d+)[^./?#]*\.htm")
    hits = [m.group(0) for m in pat.finditer(html)]
    if not hits:
        return None
    return max(hits, key=lambda u: int(re.search(r"v(\d+)", u).group(1)))


def swf_strings(data: bytes) -> bytes:
    """SWF 可能是 FWS(未压缩)/CWS(zlib)/ZWS(lzma)；返回可搜索的字节。"""
    if data[:3] == b"CWS":
        try:
            return zlib.decompress(data[8:])
        except Exception:
            return data
    if data[:3] == b"ZWS":
        # 布局：8 字节头 + 4 字节压缩长度 + 5 字节 LZMA props + 原始 LZMA 流
        try:
            props, comp = data[12:17], data[17:]
            b = props[0]
            lc, rest = b % 9, b // 9
            lp, pb = rest % 5, rest // 5
            ds = int.from_bytes(props[1:5], "little") or (1 << 23)
            filters = [{"id": lzma.FILTER_LZMA1, "lc": lc, "lp": lp, "pb": pb, "dict_size": ds}]
            return lzma.LZMADecompressor(format=lzma.FORMAT_RAW, filters=filters).decompress(comp)
        except Exception:
            return data
    return data


def fetch_current() -> Path:
    DOWNLOADS.mkdir(parents=True, exist_ok=True)
    # 入口页地址从游戏页现取（后缀可能是 x/z/m…）；拿不到才退回 swf/VERSION
    # 记的版本号拼 m.htm（老路径，4399 改版后可能 404，失败即报错不静默）。
    entry_url = resolve_current_entry()
    if entry_url is None:
        entry_url = BASE_DIR + "v%sm.htm" % read_version().lstrip("v")
    ver = re.search(r"v(\d+)", entry_url).group(1)
    print("current version:", ver, "entry:", entry_url)

    entry = http_get(entry_url).decode("utf-8", "replace")
    m = re.search(r'<param\s+name="movie"\s+value="([^"]+)"', entry, re.I)
    swf_name = Path(m.group(1)).name if m else "v%s.swf" % ver

    swf = http_get(BASE_DIR + swf_name)
    (DOWNLOADS / swf_name).write_bytes(swf)
    mm = re.search(rb"gameresources_\d{8}_\d+\.xml", swf_strings(swf))
    manifest_name = mm.group(0).decode() if mm else "gameresources.xml"
    print("  %s (%d bytes) manifest=%s" % (swf_name, len(swf), manifest_name))

    xml = None
    try:
        xml = http_get(BASE_DIR + "assets/data/" + manifest_name)
        (DOWNLOADS / manifest_name).write_bytes(xml)
        print("  %s (%d bytes)" % (manifest_name, len(xml)))
    except Exception as e:
        print("  manifest %s FAIL: %r" % (manifest_name, e))

    if xml:
        cfg = re.search(r"assets/data/cg1_\d{8}_\d+\.swf", xml.decode("utf-8", "replace"))
        if cfg:
            name = Path(cfg.group(0)).name
            try:
                data = http_get(BASE_DIR + cfg.group(0))
                (DOWNLOADS / name).write_bytes(data)
                print("  %s (%d bytes)" % (name, len(data)))
            except Exception as e:
                print("  config %s FAIL: %r" % (name, e))
    return newest_bundle()


# ---------------------------------------------------------------- main
def newest_bundle() -> Path:
    bundles = sorted(DOWNLOADS.glob("cg1_*.swf"))
    if not bundles:
        raise SystemExit("没有本地 bundle：先 --fetch，或把 cg1_*.swf 放进 swf/downloads/")
    return bundles[-1]


def dump_all(fz: dict, out_dir: Path):
    out_dir.mkdir(parents=True, exist_ok=True)
    print("\n%-24s %-8s %s" % ("table", "kind", "size"))
    for key in sorted(fz):
        v = fz[key]
        if isinstance(v, str):
            try:
                v = json.loads(v)
            except Exception:
                (out_dir / ("%s.txt" % key)).write_text(v, encoding="utf-8")
                print("%-24s %-8s %d chars" % (key, "text", len(v)))
                continue
        (out_dir / ("%s.json" % key)).write_text(
            json.dumps(v, ensure_ascii=False, separators=(",", ":")), encoding="utf-8")
        print("%-24s %-8s %s" % (key, type(v).__name__, len(v)))


def apply_props(fz: dict):
    props_dir = ROOT / "app" / "assets" / "props"
    props_dir.mkdir(parents=True, exist_ok=True)
    for t in EXTRA_TABLES:
        if t not in fz:
            continue
        data = fz[t]
        if isinstance(data, str):
            try:
                data = json.loads(data)
            except Exception:
                continue
        if isinstance(data, dict):
            (props_dir / ("%s.json" % t.lower())).write_text(
                json.dumps({str(k): data[k] for k in sorted(data)},
                           ensure_ascii=False, separators=(",", ":")), encoding="utf-8")
            print("  props/%s.json (%d)" % (t.lower(), len(data)))

    def norm_id(k):
        s = str(k)
        if len(s) not in (9, 11):
            return None
        core = s.split("_", 1)[0]
        if not (core.isdigit() and len(core) == 9):
            return s if (s.isdigit() and len(s) == 11) else None
        if "_" in s and not s.split("_", 1)[1].isdigit():
            return None
        return s

    merged = {}
    for key in sorted(fz):
        v = fz[key]
        if isinstance(v, str):
            try:
                v = json.loads(v)
            except Exception:
                continue
        if not isinstance(v, dict) or key not in TABLES:
            continue
        for k, item in v.items():
            if not (isinstance(item, dict) and isinstance(item.get("name"), str)):
                continue
            ik = norm_id(k)
            if ik:
                merged.setdefault(ik, item["name"])
    (props_dir / "props.json").write_text(
        json.dumps({str(k): merged[k] for k in sorted(merged)},
                   ensure_ascii=False, separators=(",", ":")), encoding="utf-8")
    print("  props/props.json (%d)" % len(merged))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--bundle", help="cg1_*.swf 路径（默认取 swf/downloads 里最新的）")
    ap.add_argument("--out", help="导出目录（默认 swf/out/gameinfo）")
    ap.add_argument("--fetch", action="store_true", help="先按线上刷新到 swf/downloads")
    ap.add_argument("--props", action="store_true", help="顺带更新 app/assets/props/*")
    ap.add_argument("--list", action="store_true", help="只列出表，不写文件")
    ap.add_argument("--hot", action="store_true",
                    help="只写 _meta.json（hotTables 不再内置；默认落 app/assets/gameinfo）")
    args = ap.parse_args()

    bundle = Path(args.bundle) if args.bundle else (fetch_current() if args.fetch else newest_bundle())
    print("bundle:", bundle)
    fz = parse_fz(bundle)

    if args.list:
        for key in sorted(fz):
            v = fz[key]
            print("  %-24s %s" % (key, type(v).__name__))
        return

    if args.hot:
        dump_hot(fz, Path(args.out) if args.out else (ROOT / "app" / "assets" / "gameinfo"), bundle)
        return

    dump_all(fz, Path(args.out) if args.out else OUT_DIR)
    if args.props:
        print("\nprops:")
        apply_props(fz)


if __name__ == "__main__":
    main()
