"""法宝跨阶合成 DLC：配置、归属核对及单次提交。导入本模块不会登录。"""
from __future__ import annotations

import contextlib
from dataclasses import dataclass
from datetime import datetime, timezone, timedelta
import hashlib
import io
import json
from pathlib import Path
import sys
import uuid


class DLCError(RuntimeError):
    """可以直接显示给用户的错误，不包含登录凭据。"""


def integer(value, label):
    if isinstance(value, bool):
        raise DLCError(f"{label}数据异常，请重新查询")
    try:
        return int(str(value))
    except (TypeError, ValueError):
        raise DLCError(f"{label}数据异常，请重新查询") from None


def checked(reply, action):
    if not isinstance(reply, dict) or reply.get("code") != 200 or reply.get("error"):
        code = reply.get("code", "未知") if isinstance(reply, dict) else "未知"
        error = str(reply.get("error") or "无有效回包")[:120] if isinstance(reply, dict) else "无有效回包"
        raise DLCError(f"{action}失败（{code}）：{error}")
    return reply


def find_app_dir(explicit=None):
    candidates = [Path(explicit)] if explicit else [p / "app" for p in Path(__file__).resolve().parents[:3]]
    for base in candidates:
        for path in (base, base / "app"):
            if (path / "teacher_trial.py").is_file() and (path / "pypomelo" / "flow.py").is_file():
                return path.resolve()
    raise DLCError("未找到工具箱源码。请把DLC放到工具箱的 dlc/magic_weapon_skip 目录，或用 --toolbox-dir 指定工具箱目录。")


def add_app_path(app_dir):
    value = str(app_dir)
    if value not in sys.path:
        sys.path.insert(0, value)


def bag_quantity(info, item_id):
    bag = info.get("bag")
    if not isinstance(bag, dict) or not isinstance(bag.get("item"), dict):
        raise DLCError("缺少背包数据，请重新查询")
    total = 0
    for key, row in bag["item"].items():
        if not isinstance(row, dict):
            raise DLCError("背包数据异常，请重新查询")
        if str(row.get("id", key)) == str(item_id):
            total += integer(row.get("count", 0), "材料数量")
    return total


@dataclass(frozen=True)
class Material:
    item_id: str
    name: str
    need: int
    have: int


@dataclass(frozen=True)
class Candidate:
    target_id: int
    name: str
    order: int
    series: str
    player: int
    materials: tuple[Material, ...]
    reason: str
    signature: str
    tested: bool

    @property
    def allowed(self):
        return not self.reason

    def cost_text(self):
        return "；".join(f"{m.name} {m.have}/{m.need}" for m in self.materials) or "无可用合成配方"


class Catalog:
    PROVEN = frozenset((130100002, 130010006))

    def __init__(self, weapons, recipes, props, source=""):
        if not all(isinstance(t, dict) and t for t in (weapons, recipes, props)):
            raise DLCError("法宝或材料配置不完整，请先更新工具箱配置")
        self.weapons, self.recipes, self.props = weapons, recipes, props
        self.source = str(source)

    @classmethod
    def load(cls, app_dir):
        add_app_path(app_dir)
        from game_version import config_table_path
        tables = []
        paths = []
        for name in ("Magicweapon", "MagicweaponLev", "Prop"):
            path = config_table_path(name, root=app_dir)
            try:
                tables.append(json.loads(path.read_text(encoding="utf-8-sig")))
            except (OSError, ValueError):
                raise DLCError(f"无法读取{name}配置，请先更新工具箱配置") from None
            paths.append(str(path))
        return cls(*tables, source="；".join(paths))

    def owned(self, info, player=None, series=None):
        """背包按index归属，已装备法宝按所在角色归属；不按实体ID猜角色。"""
        bag = info.get("bag", {}).get("magicWeapon")
        if not isinstance(bag, dict):
            raise DLCError("缺少法宝背包数据，请重新查询")
        entries = [(v, v.get("index") if isinstance(v, dict) else None) for v in bag.values()]
        for index, actor in enumerate(("p1", "p2")):
            item = ((info.get(actor) or {}).get("equipments") or {}).get("amulet")
            if item:
                entries.append((item, index))
        result = {}
        for item, owner in entries:
            if not isinstance(item, dict):
                raise DLCError("法宝归属数据异常，请重新查询")
            cfg = self.weapons.get(str(item.get("id")))
            if not cfg:
                raise DLCError("存档有未识别的法宝，请更新配置后重新查询")
            if series is not None and str(cfg.get("series")) != str(series):
                continue
            if owner is None or str(owner) not in ("0", "1"):
                raise DLCError("法宝缺少1P/2P归属，已停止合成")
            owner = int(owner)
            if player is not None and owner != player:
                continue
            key = (owner, str(item.get("entityId", item.get("id"))))
            result[key] = {"player": owner, "id": str(item["id"]),
                           "entityId": item.get("entityId"), "level": item.get("level"),
                           "name": cfg.get("name", "法宝"), "data": item}
        return list(result.values())

    def candidate(self, info, target_id, player):
        if type(player) is not int or player not in (0, 1):
            raise DLCError("请选择1P或2P")
        cfg = self.weapons.get(str(target_id))
        if not cfg or integer(cfg.get("order"), "法宝阶数") < 2:
            raise DLCError("目标不是配置中可识别的高阶法宝")
        target_id = integer(cfg.get("id"), "法宝ID")
        series = str(cfg.get("series"))
        if cfg.get("series") is None:
            raise DLCError("法宝配置缺少系列，未允许合成")
        recipe = self.recipes.get(f"{target_id}_0") or {}
        signature = hashlib.sha256(json.dumps([cfg, recipe], sort_keys=True, ensure_ascii=False).encode()).hexdigest()
        reason = "" if info.get("p1" if player == 0 else "p2") else "所选角色不存在"
        try:
            existing = self.owned(info, player, series)
            if existing:
                reason = "所选角色已有同系列法宝：" + "、".join(v["name"] for v in existing)
        except DLCError as exc:
            reason = str(exc)
        requirements = {}
        if recipe.get("consume_type") != "item" or integer(recipe.get("level", -1), "配方等级") != 0:
            reason = reason or "未提供仅消耗材料的合成配方"
        else:
            ids = str(recipe.get("consume_subType", "")).split(",")
            nums = str(recipe.get("consume_count", "")).split(",")
            if len(ids) != len(nums):
                reason = reason or "合成配方不完整"
            else:
                for pid, number in zip(ids, nums):
                    if not pid.isdigit() or integer(number, "配方数量") <= 0:
                        reason = reason or "合成配方数据异常"
                        requirements = {}
                        break
                    requirements[pid] = requirements.get(pid, 0) + int(number)
        materials = tuple(Material(pid, self.props.get(pid, {}).get("name", pid), n, bag_quantity(info, pid))
                          for pid, n in requirements.items())
        if not materials:
            reason = reason or "缺少材料合成配方"
        if any(m.have < m.need for m in materials):
            reason = reason or "背包材料不足"
        return Candidate(target_id, str(cfg.get("name", target_id)), int(cfg["order"]), series, player,
                         materials, reason, signature, target_id in self.PROVEN)

    def candidates(self, info, player):
        rows = [self.candidate(info, k, player) for k, v in self.weapons.items()
                if integer(v.get("order", 0), "法宝阶数") >= 2]
        return sorted(rows, key=lambda r: (not r.allowed, int(r.series), -r.order, r.target_id))


def canonical(value):
    return json.dumps(value, ensure_ascii=False, sort_keys=True, separators=(",", ":"))


def wallet(user):
    return {key: integer(user.get(key), "余额") for key in ("ticket", "yuanbao")}


def clean_reply(value):
    if isinstance(value, dict):
        return {k: clean_reply(v) for k, v in value.items()
                if not any(word in k.lower() for word in ("cookie", "password", "token", "pauth", "uauth", "xauth", "sessionid"))}
    if isinstance(value, list):
        return [clean_reply(v) for v in value]
    return value


class Journal:
    """先落盘再发送；窗口重开也禁止重发结果不明的请求。"""
    def __init__(self, root):
        self.root = Path(root)

    def write(self, path, row):
        self.root.mkdir(parents=True, exist_ok=True)
        temp = path.with_suffix(".tmp.private.json")
        with temp.open("w", encoding="utf-8") as out:
            json.dump(row, out, ensure_ascii=False, indent=2)
            out.flush()
            import os
            os.fsync(out.fileno())
        temp.replace(path)

    def pending(self, account_key, slot):
        found = []
        for path in self.root.glob("*.private.json"):
            try:
                row = json.loads(path.read_text(encoding="utf-8"))
            except (OSError, ValueError):
                raise DLCError("有无法读取的合成记录，需先人工核查，未允许再次提交") from None
            if row.get("account_key") == account_key and row.get("slot") == slot and row.get("status") in ("sending", "unknown"):
                found.append((path, row))
        return found

    def begin(self, account_key, slot, candidate, before):
        if self.pending(account_key, slot):
            raise DLCError("该存档有结果未确认的合成请求，请先核查游戏及DLC记录；不会重复提交")
        name = datetime.now(timezone(timedelta(hours=8))).strftime("%Y%m%d_%H%M%S_%f") + "_" + uuid.uuid4().hex[:6]
        path = self.root / (name + ".private.json")
        row = {"status": "sending", "account_key": account_key, "slot": slot, "player": candidate.player,
               "target_id": candidate.target_id, "target_name": candidate.name,
               "route": "scene.magicWeaponHandler.compose",
               "params": {"magicWeaponId": candidate.target_id, "index": candidate.player},
               "cost": [{"id": m.item_id, "need": m.need} for m in candidate.materials], "before": before}
        self.write(path, row)
        return path, row


class Session:
    def __init__(self, app_dir, journal_dir):
        self.app_dir = Path(app_dir)
        self.journal = Journal(journal_dir)
        self.flow = None
        self.account_key = None
        self.account_uid = None
        self.records = []
        self.slot = None
        self.info = None
        self.user = None
        self.catalog = None

    def close(self):
        if self.flow:
            with contextlib.suppress(Exception):
                self.flow.disconnect()
        self.flow, self.info, self.slot = None, None, None

    def login(self, path):
        self.close()
        try:
            account = json.loads(Path(path).read_text(encoding="utf-8-sig"))
        except (OSError, ValueError):
            raise DLCError("无法读取账号JSON文件") from None
        if not isinstance(account, dict) or not all(account.get(k) for k in ("uid", "username", "cookies")):
            raise DLCError("账号文件缺少uid、username或cookies")
        if not isinstance(account["cookies"], dict) or not all(account["cookies"].get(k) for k in ("Pauth", "Uauth", "Xauth", "USESSIONID")):
            raise DLCError("账号Cookie不完整，请在主程序重新登录并保存")
        add_app_path(self.app_dir)
        from teacher_trial import GATES, GameLoginFlow, fetch_game_token
        self.catalog = Catalog.load(self.app_dir)
        last_type = "连接失败"
        # 原登录库会输出会话信息。截获输出，不写入日志或账号文件。
        with contextlib.redirect_stdout(io.StringIO()), contextlib.redirect_stderr(io.StringIO()):
            try:
                token = fetch_game_token(account["uid"], account["username"], account["cookies"])
            except Exception as exc:
                raise DLCError(f"登录凭据校验失败（{type(exc).__name__}），请检查Cookie或网络") from None
            for gate in GATES[:3]:
                flow = GameLoginFlow(uid=account["uid"], token=token)
                try:
                    host, port = flow.query_entry(gate, 3010)
                    checked(flow.auth(host, port), "游戏服认证")
                    user = checked(flow.request("connector.roleHandler.getUserInfo", {}), "查询存档")["user"]
                    if str(user.get("uid")) != str(account["uid"]):
                        raise DLCError("账号身份核对未通过")
                    if not isinstance(user.get("records"), list):
                        raise DLCError("未读到存档列表")
                    self.flow, self.user, self.records = flow, user, user["records"]
                    break
                except Exception as exc:
                    flow.disconnect()
                    last_type = type(exc).__name__
            else:
                raise DLCError(f"游戏服连接失败（{last_type}），未执行合成")
        self.account_uid = str(account["uid"])
        self.account_key = hashlib.sha256(self.account_uid.encode()).hexdigest()
        preferred = account.get("record_index")
        return self.records, preferred

    def refresh(self, slot):
        if not self.flow:
            raise DLCError("请先连接账号")
        user = checked(self.flow.request("connector.roleHandler.getUserInfo", {}), "查询存档")["user"]
        if str(user.get("uid")) != self.account_uid:
            raise DLCError("账号身份已变化，未允许合成")
        matches = [r for r in user.get("records", []) if r.get("index") == slot]
        if len(matches) != 1 or matches[0].get("status") != 1:
            raise DLCError("该槽位为空、已冻结或状态不明，未进入存档")
        reply = checked(self.flow.request("connector.entryHandler.entry", {"index": slot, "userAgent": self.flow.user_agent}), "读取存档")
        info = reply.get("info")
        if not isinstance(info, dict) or str(info.get("uid")) != self.account_uid or info.get("index") != slot:
            raise DLCError("实际存档身份核对未通过，未允许合成")
        self.catalog = Catalog.load(self.app_dir)
        self.user, self.info, self.slot, self.records = user, info, slot, user["records"]
        return info

    def audit_state(self, candidate):
        return {"wallet": wallet(self.user),
                "materials": {m.item_id: bag_quantity(self.info, m.item_id) for m in candidate.materials},
                "selected": self.catalog.owned(self.info, candidate.player, candidate.series),
                "other_player": self.catalog.owned(self.info, 1 - candidate.player, candidate.series)}

    @staticmethod
    def verified(row, after):
        before = row["before"]
        selected = after["selected"]
        return (not before["selected"] and len(selected) == 1
                and str(selected[0]["id"]) == str(row["target_id"])
                and after["wallet"] == before["wallet"]
                and canonical(after["other_player"]) == canonical(before["other_player"])
                and all(before["materials"][r["id"]] - after["materials"][r["id"]] == r["need"] for r in row["cost"]))

    def reconcile(self):
        """只读核对：只在新增目标及全部消耗均匹配时解除不明状态。"""
        if self.slot is None or self.info is None:
            return []
        resolved = []
        for path, row in self.journal.pending(self.account_key, self.slot):
            target = self.catalog.candidate(self.info, row["target_id"], row["player"])
            after = self.audit_state(target)
            if self.verified(row, after):
                row.update(status="confirmed", after=after, reconciled=True)
                self.journal.write(path, row)
                resolved.append(target.name)
        return resolved

    def compose(self, preview):
        if self.slot is None or not self.flow:
            raise DLCError("请先读取目标存档")
        slot = self.slot
        if self.journal.pending(self.account_key, slot):
            raise DLCError("该存档有结果不明的合成记录，已阻止再次提交；请先重新查询核对")
        self.refresh(slot)
        target = self.catalog.candidate(self.info, preview.target_id, preview.player)
        if target.signature != preview.signature:
            raise DLCError("目标配置已变化，请重新查询并确认消耗")
        if not target.allowed:
            raise DLCError(target.reason)
        before = self.audit_state(target)
        path, row = self.journal.begin(self.account_key, slot, target, before)
        try:
            reply = self.flow.request("scene.magicWeaponHandler.compose", row["params"])
            row["reply"] = clean_reply(reply)
            # 先把回包落盘，再做只读核查；核查失败仍按未确认处理。
            self.journal.write(path, row)
            self.refresh(slot)
            after = self.audit_state(target)
            row["after"] = after
            if isinstance(reply, dict) and reply.get("code") == 200 and not reply.get("error"):
                if not self.verified(row, after):
                    raise DLCError("返回成功但目标、材料或余额未核对通过")
                row["status"] = "confirmed"
                result = f"合成成功：{target.name}，归属{target.player + 1}P；材料及点券、元宝核对通过。"
            else:
                if not (isinstance(reply, dict) and type(reply.get("code")) is int
                        and reply["code"] != 200 and reply.get("error")):
                    raise DLCError("未收到明确的成功或拒绝回包")
                if canonical(before) != canonical(after):
                    raise DLCError("返回拒绝但存档状态发生变化")
                row["status"] = "rejected"
                code = reply.get("code", "未知") if isinstance(reply, dict) else "未知"
                error = str(reply.get("error") or "未提供原因")[:120] if isinstance(reply, dict) else "回包无效"
                result = f"服务器拒绝（{code}）：{error}。材料和点券、元宝未变化。"
            self.journal.write(path, row)
            return result, path
        except Exception as exc:
            row.update(status="unknown", error_type=type(exc).__name__)
            self.journal.write(path, row)
            raise DLCError(f"请求已发送，结果尚未核对完成，不会重发。请先重新查询存档，并查看本地记录：{path.name}") from None
