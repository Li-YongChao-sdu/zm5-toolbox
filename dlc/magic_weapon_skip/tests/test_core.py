import copy
import json
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from core import Catalog, DLCError, Journal, Session, clean_reply


TARGET = 130010006
PID = "101301021"
USER = "test-only-not-a-real-account"


def catalog():
    weapons = {
        "130010001": {"id": 130010001, "name": "两仪伞", "series": 1, "order": 1},
        str(TARGET): {"id": TARGET, "name": "六阶两仪伞", "series": 1, "order": 6},
        "130100002": {"id": 130100002, "name": "二阶兵魂天书", "series": 10, "order": 2},
    }
    recipes = {f"{TARGET}_0": {"level": 0, "consume_type": "item", "consume_subType": PID, "consume_count": "30"},
               "130100002_0": {"level": 0, "consume_type": "item", "consume_subType": "101301019", "consume_count": "26"}}
    return Catalog(weapons, recipes, {PID: {"name": "混元柱"}, "101301019": {"name": "灵剑胚"}})


def info(count=63):
    return {"uid": USER, "index": 0, "p1": {"level": 40, "equipments": {}},
            "p2": {"level": 40, "equipments": {}},
            "bag": {"magicWeapon": {}, "item": {PID: {"id": PID, "count": count}}}}


def weapon(index=0, item_id=130010001):
    return {"entityId": f"fake-player-{index}-weapon", "index": index, "id": item_id, "level": 1}


class FakeFlow:
    user_agent = "offline-test"

    def __init__(self, mode="success"):
        self.info = info()
        self.user = {"uid": USER, "ticket": 7, "yuanbao": 9, "records": [{"index": 0, "status": 1}]}
        self.mode = mode
        self.writes = []

    def request(self, route, params):
        if route == "connector.roleHandler.getUserInfo":
            return {"code": 200, "user": copy.deepcopy(self.user)}
        if route == "connector.entryHandler.entry":
            return {"code": 200, "info": copy.deepcopy(self.info)}
        if route != "scene.magicWeaponHandler.compose":
            raise AssertionError("Unexpected route " + route)
        self.writes.append(copy.deepcopy(params))
        if self.mode == "timeout":
            raise TimeoutError()
        if self.mode == "reject":
            return {"code": 500, "error": "法宝已经存在"}
        if self.mode == "malformed":
            return {}
        self.info["bag"]["item"][PID]["count"] -= 30
        new = weapon(params["index"], TARGET)
        self.info["bag"]["magicWeapon"][new["entityId"]] = new
        if self.mode == "wrong-charge":
            self.user["ticket"] -= 1
        if self.mode == "wrong-material":
            self.info["bag"]["item"][PID]["count"] += 1
        if self.mode == "lost-reply":
            raise TimeoutError()
        return {"code": 200, "give": [{"data": new}], "consume": [{"subType": PID, "count": 30}]}


class CatalogTests(unittest.TestCase):
    def test_other_player_has_series_but_selected_has_none(self):
        i = info()
        i["bag"]["magicWeapon"]["other"] = weapon(1)
        self.assertTrue(catalog().candidate(i, TARGET, 0).allowed)
        self.assertFalse(catalog().candidate(i, TARGET, 1).allowed)

    def test_equipped_weapon_blocks_same_series(self):
        i = info()
        i["p1"]["equipments"]["amulet"] = weapon(0)
        self.assertIn("已有同系列", catalog().candidate(i, TARGET, 0).reason)

    def test_unknown_ownership_never_assumes_other_player(self):
        i = info()
        row = weapon()
        del row["index"]
        i["bag"]["magicWeapon"]["unknown"] = row
        self.assertFalse(catalog().candidate(i, TARGET, 0).allowed)

    def test_p2_missing_and_insufficient_materials_are_not_selectable(self):
        i = info(29)
        self.assertIn("材料不足", catalog().candidate(i, TARGET, 0).reason)
        del i["p2"]
        self.assertIn("角色不存在", catalog().candidate(i, TARGET, 1).reason)

    def test_wallet_recipe_not_allowed(self):
        c = catalog()
        c.recipes[f"{TARGET}_0"]["consume_type"] = "coin"
        self.assertFalse(c.candidate(info(), TARGET, 0).allowed)

    def test_same_item_in_multiple_stacks_and_duplicate_costs(self):
        c = catalog()
        c.recipes[f"{TARGET}_0"].update(consume_subType=PID + "," + PID, consume_count="10,20")
        i = info(15)
        i["bag"]["item"]["second"] = {"id": PID, "count": 15}
        target = c.candidate(i, TARGET, 0)
        self.assertTrue(target.allowed)
        self.assertEqual((target.materials[0].need, target.materials[0].have), (30, 30))


class SubmissionTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.patcher = patch.object(Catalog, "load", side_effect=lambda *_: catalog())
        self.patcher.start()
        self.addCleanup(self.patcher.stop)

    def session(self, mode="success"):
        s = Session(Path(self.tmp.name), Path(self.tmp.name) / "records")
        s.flow = FakeFlow(mode)
        s.account_key = "fake-key"
        s.account_uid = USER
        s.refresh(0)
        return s

    def test_success_confirms_real_ownership_consumption_and_peer_unchanged(self):
        s = self.session()
        s.flow.info["p2"]["equipments"]["amulet"] = weapon(1)
        s.refresh(0)
        result, path = s.compose(s.catalog.candidate(s.info, TARGET, 0))
        self.assertIn("成功", result)
        row = json.loads(path.read_text(encoding="utf-8"))
        self.assertEqual(row["status"], "confirmed")
        self.assertEqual(s.flow.writes, [{"magicWeaponId": TARGET, "index": 0}])
        self.assertEqual(s.flow.info["bag"]["item"][PID]["count"], 33)
        with self.assertRaises(DLCError):
            s.compose(s.catalog.candidate(s.info, TARGET, 0))
        self.assertEqual(len(s.flow.writes), 1)

    def test_preflight_catches_material_changes_and_same_series(self):
        for change in ("material", "existing"):
            with self.subTest(change=change):
                s = self.session()
                preview = s.catalog.candidate(s.info, TARGET, 0)
                if change == "material":
                    s.flow.info["bag"]["item"][PID]["count"] = 29
                else:
                    s.flow.info["bag"]["magicWeapon"]["new"] = weapon(0)
                with self.assertRaises(DLCError):
                    s.compose(preview)
                self.assertEqual(s.flow.writes, [])

    def test_changed_recipe_requires_new_confirmation(self):
        s = self.session()
        preview = s.catalog.candidate(s.info, TARGET, 0)
        def updated(*_):
            c = catalog()
            c.recipes[f"{TARGET}_0"]["consume_count"] = "31"
            return c
        with patch.object(Catalog, "load", side_effect=updated), self.assertRaises(DLCError):
            s.compose(preview)
        self.assertEqual(s.flow.writes, [])

    def test_server_rejection_is_not_retried(self):
        s = self.session("reject")
        result, path = s.compose(s.catalog.candidate(s.info, TARGET, 0))
        self.assertIn("拒绝", result)
        self.assertEqual(len(s.flow.writes), 1)
        self.assertEqual(json.loads(path.read_text(encoding="utf-8"))["status"], "rejected")

    def test_invalid_reply_is_unknown_even_when_inventory_is_unchanged(self):
        s = self.session("malformed")
        with self.assertRaises(DLCError):
            s.compose(s.catalog.candidate(s.info, TARGET, 0))
        self.assertEqual(len(s.journal.pending(s.account_key, 0)), 1)
        self.assertEqual(len(s.flow.writes), 1)

    def test_timeout_persists_and_blocks_new_submission_after_restart(self):
        s = self.session("timeout")
        preview = s.catalog.candidate(s.info, TARGET, 0)
        with self.assertRaises(DLCError):
            s.compose(preview)
        self.assertEqual(len(s.flow.writes), 1)
        s2 = self.session()
        with self.assertRaises(DLCError):
            s2.compose(s2.catalog.candidate(s2.info, TARGET, 0))
        self.assertEqual(s2.flow.writes, [])

    def test_lost_success_reply_reconciles_by_read_only_refresh(self):
        s = self.session("lost-reply")
        with self.assertRaises(DLCError):
            s.compose(s.catalog.candidate(s.info, TARGET, 0))
        s.refresh(0)
        self.assertEqual(s.reconcile(), ["六阶两仪伞"])
        self.assertEqual(s.journal.pending(s.account_key, 0), [])
        self.assertEqual(len(s.flow.writes), 1)

    def test_unexpected_charge_or_material_use_is_not_reported_as_success(self):
        for mode in ("wrong-charge", "wrong-material"):
            with self.subTest(mode=mode), tempfile.TemporaryDirectory() as folder:
                s = self.session(mode)
                s.journal = Journal(folder)
                with self.assertRaises(DLCError):
                    s.compose(s.catalog.candidate(s.info, TARGET, 0))
                self.assertEqual(len(s.journal.pending(s.account_key, 0)), 1)

    def test_wrong_slot_or_uid_cannot_compose(self):
        s = self.session()
        preview = s.catalog.candidate(s.info, TARGET, 0)
        s.flow.info["index"] = 1
        with self.assertRaises(DLCError):
            s.compose(preview)
        self.assertEqual(s.flow.writes, [])

    def test_auth_secrets_never_enter_reply_journal(self):
        value = clean_reply({"give": [{"id": 1}], "token": "not-real", "nested": {"cookies": "not-real", "password": "not-real"}})
        self.assertEqual(value, {"give": [{"id": 1}], "nested": {}})


if __name__ == "__main__":
    unittest.main()
