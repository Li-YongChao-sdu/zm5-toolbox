"""灵宠乱斗：匹配后进入房间并保持在线，战斗阶段不发送操作或伪造结算。"""

import argparse
import json
import queue
import time
from pathlib import Path

from teacher_trial import connect, enter

R_INFO = "scene.petPvpHandler.getPetPVPInfo"
R_MATCH = "scene.petPvpHandler.matchStart"
R_CANCEL = "scene.petPvpHandler.matchCancel"
R_READY = "room.waitingRoomHandler.changePlayerStatus"
R_LOADED = "room.petPvpRoomHandler.loadingEnd"
DUNGEON = 2000101
EVENTS = ("onPVPMatchResult", "onPrepareCreateOnlineCopy", "onPetPvpBtlChangeState",
          "onPetPVPFinish", "onPetPvpBtlExit", "kicked")


def _message(body):
    if not isinstance(body, dict):
        return {}
    inner = body.get("message")
    return inner if isinstance(inner, dict) else body


def _checked(result, name):
    if not isinstance(result, dict) or result.get("code") != 200 or result.get("error"):
        detail = result.get("error") or result.get("code") if isinstance(result, dict) else result
        raise RuntimeError("%s：%s" % (name, detail))
    return result


def _robot_result(flow, copy_id, before_coin, slot, wait_seconds=9, win=False):
    """机器人局：不跑本地战斗，按小局直接提交胜负结算。

    抓包实测（2026-12-15）：enterPveWait -> setPetPvpWaitPet -> startPveBattle
    -> endPveBattle{btlResult:4, roomId:null, hps:[0,1]} 为判负，共 3 小局，
    最后一局回包带最终 winType。判胜沿用万兽秘境已实测的 btlResult:5/hps:[1,0]，
    乱斗场景尚未在线复测。
    """
    label = "判胜" if win else "失败"
    _checked(flow.request("scene.petPvpHandler.enterPveWait", {"copyId": copy_id}),
             "进入机器人战斗")
    for number, index in enumerate((2, 0, 1), 1):
        try:
            flow.request("scene.petPvpHandler.setPetPvpWaitPet",
                         {"index": index, "roomId": None})
        except Exception as exc:
            print("[灵宠乱斗] 第%d小局设置出战宠物失败：%s" % (number, exc), flush=True)
        _checked(flow.request("scene.petPvpHandler.startPveBattle", {}),
                 "开始第%d小局" % number)
        if wait_seconds > 0:
            time.sleep(wait_seconds)
        params = ({"btlResult": 5, "roomId": None, "hps": [1, 0]} if win
                  else {"btlResult": 4, "roomId": None, "hps": [0, 1]})
        reply = _checked(flow.request("scene.petPvpHandler.endPveBattle", params),
                         "提交第%d小局%s" % (number, label))
        print("[灵宠乱斗] 第%d小局已提交%s：finish=%s winType=%s addPetBtlM=%s"
              % (number, label, reply.get("finish"), reply.get("winType"), reply.get("addPetBtlM")), flush=True)
        if reply.get("finish"):
            break
    for _ in range(5):
        latest = enter(flow, slot)
        coin = int(latest.get("petBtlM") or 0)
        if coin > before_coin:
            print("[灵宠乱斗] 乱斗币 %d → %d（+%d），本场奖励已到账"
                  % (before_coin, coin, coin - before_coin), flush=True)
            return True
        time.sleep(2)
    print("[灵宠乱斗] 已提交%s，但乱斗币未到账" % label, flush=True)
    return False


def _daily_coin(info):
    return int((info.get("everyDaySetting") or {}).get("addPetPvpM") or 0)


def _daily_limit():
    """每日乱斗币上限，配置在 PetBattleHelper.petBattleMoneyDayNum。"""
    from game_version import config_table_path
    try:
        data = json.loads(config_table_path("PetBattleHelper").read_text(encoding="utf-8-sig"))
        return int((data.get("1") or {}).get("petBattleMoneyDayNum") or 20)
    except Exception:
        return 20


def _print_grade(flow):
    """打印灵宠乱斗段位、人机连败阈值和按 log 推算的连败。"""
    from game_version import config_table_path
    grades = json.loads(config_table_path("PvpGrade").read_text(encoding="utf-8-sig"))
    reply = _checked(flow.request(R_INFO, {}), "读取乱斗战绩")
    pet = ((reply.get("petPvp") or {}).get("2") or {})
    level = int(pet.get("level") or 1)
    grade = grades.get(str(level)) or {}
    streak = 0
    for line in pet.get("log") or []:
        parts = str(line).split()
        if len(parts) > 1 and str(parts[1]) == "0":
            streak += 1
        else:
            break
    print("[灵宠乱斗] 段位 %s(id=%s) 积分=%s 人机阈值=%s 当前连败(按log推算)=%s"
          % (grade.get("name", "未知"), level, pet.get("score"),
             grade.get("failNumMacthAI"), streak), flush=True)


def _one_match(flow, events, match_seconds, battle_seconds, exit_seconds=20, controller=None,
               keepalive=True, robot_fail=False, robot_win=False, robot_only=False, robot_wait=9,
               slot=0, coin_before=0, state=None, human_escape=False, human_escape_load=False):
    before = _checked(flow.request(R_INFO, {}), "读取乱斗状态")
    before_total = int(((before.get("petPvp") or {}).get("2") or {}).get("total") or 0)
    reply = _checked(flow.request(R_MATCH, {}), "发起匹配")
    if reply.get("pvpRobot"):
        if robot_fail or robot_win:
            done = (state or {}).get("robot", 0) + 1
            label = "判胜" if robot_win else "失败"
            print("[灵宠乱斗] 匹配到机器人（连续第 %d 场），按策略直接提交 3 小局%s" % (done, label), flush=True)
            ok = _robot_result(flow, reply.get("copyId"), coin_before, slot, robot_wait, win=robot_win)
            if state is not None and ok and not robot_win:
                state["robot"] = done
            return ok
    else:
        if state is not None:
            state["robot"] = 0
        if human_escape:
            print("[灵宠乱斗] 匹配到真人，按 --human-escape 直接断开连接逃跑（会被计入逃跑）", flush=True)
            return "human_escape"
        if robot_only:
            try:
                flow.request(R_CANCEL, {})
            except Exception:
                pass
            print("[灵宠乱斗] 匹配到真人，按 --robot-only 取消并停止", flush=True)
            return False
    print("[灵宠乱斗] 已发起匹配，等待对手", flush=True)
    room_id = None
    matched = False
    loading = False
    finished = False
    total_ok = False
    next_loading = 0.0
    match_deadline = time.monotonic() + match_seconds
    battle_deadline = None
    exit_deadline = None
    try:
        while True:
            if controller is not None:
                controller.process(flow)
            now = time.monotonic()
            deadline = exit_deadline if exit_deadline is not None else battle_deadline if battle_deadline is not None else match_deadline
            if now >= deadline:
                if finished:
                    print("[灵宠乱斗] 结算后等待房间关闭超时（%d秒），按已结算处理" % exit_seconds, flush=True)
                    return total_ok
                if not matched:
                    print("[灵宠乱斗] 等待匹配超时", flush=True)
                else:
                    print("[灵宠乱斗] 已入房，挂机观察时间结束；服务器尚未推送最终结算", flush=True)
                return False
            if loading and now >= next_loading:
                reply = flow.request(R_LOADED, {"roomId": room_id})
                if reply.get("code") == 500:
                    loading = False
                elif reply.get("code") != 200 or reply.get("error"):
                    raise RuntimeError("上报加载状态失败：%s" % (reply.get("error") or reply.get("code")))
                next_loading = time.monotonic() + 2
            timeout = min(0.2 if controller is not None else 2, max(0.1, deadline - time.monotonic()))
            try:
                route, body = events.get(timeout=timeout)
            except queue.Empty:
                continue
            data = _message(body)
            if route == "kicked":
                raise RuntimeError("服务器断开了当前连接")
            if route == "onPVPMatchResult":
                if str(data.get("battleType") or "8") != "8":
                    continue
                if data.get("code") != 200:
                    raise RuntimeError("匹配失败：%s" % (data.get("error") or data.get("code")))
                matched = True
                battle_deadline = time.monotonic() + battle_seconds
                print("[灵宠乱斗] 已匹配到对手", flush=True)
            elif route == "onPrepareCreateOnlineCopy":
                if int(data.get("dungeonId") or 0) != DUNGEON:
                    continue
                room_id = data.get("roomId")
                if not room_id:
                    raise RuntimeError("准备入房时服务器未提供 roomId")
                if loading:
                    continue
                matched = True
                battle_deadline = time.monotonic() + battle_seconds
                _checked(flow.request(R_READY, {"roomId": room_id, "status": 4}), "准备入房")
                loading = True
                next_loading = time.monotonic()
                print("[灵宠乱斗] 已准备入房，开始保持加载与心跳", flush=True)
            elif route == "onPetPvpBtlChangeState":
                if matched:
                    if human_escape_load:
                        print("[灵宠乱斗] 已进入战斗，按 --human-escape-load 断开连接逃跑", flush=True)
                        return "human_escape"
                    print("[灵宠乱斗] 战斗阶段：回合%s，阶段%s，剩余%s秒；继续挂机" %
                          (data.get("session"), data.get("btlStage"), data.get("time")), flush=True)
            elif route == "onPetPVPFinish":
                print("[灵宠乱斗] 服务器已推送最终结算", flush=True)
                if data.get("error"):
                    print("[灵宠乱斗] 结算提示：%s" % data["error"], flush=True)
                finished = True
                loading = False
                total_ok = False
                for _ in range(5):
                    latest = _checked(flow.request(R_INFO, {}), "核对乱斗战绩")
                    total = int(((latest.get("petPvp") or {}).get("2") or {}).get("total") or 0)
                    if total > before_total:
                        print("[灵宠乱斗] 战绩场次 %d → %d，本场已计入" % (before_total, total), flush=True)
                        total_ok = True
                        break
                    time.sleep(2)
                if not total_ok:
                    print("[灵宠乱斗] 已结算但战绩尚未增加，本场不继续下一场", flush=True)
                if not keepalive:
                    print("[灵宠乱斗] 本场已结算，直接准备下一场", flush=True)
                    return matched and total_ok
                exit_deadline = time.monotonic() + exit_seconds
                print("[灵宠乱斗] 保持心跳，等待房间关闭通知（最多%d秒）" % exit_seconds, flush=True)
            elif route == "onPetPvpBtlExit":
                if finished:
                    print("[灵宠乱斗] 收到房间退出通知，本场正常结束", flush=True)
                    return matched and total_ok
                print("[灵宠乱斗] 收到房间退出通知", flush=True)
                return False
    finally:
        if not matched:
            try:
                result = flow.request(R_CANCEL, {})
                print("[灵宠乱斗] 取消排队：%s" % (result.get("error") or result.get("code")), flush=True)
            except Exception as exc:
                print("[灵宠乱斗] 取消排队未确认：%s" % exc, flush=True)


def main():
    parser = argparse.ArgumentParser(description="灵宠乱斗匹配并挂机")
    parser.add_argument("--matches", type=int, default=4)
    parser.add_argument("--match-seconds", type=int, default=90)
    parser.add_argument("--battle-seconds", type=int, default=600)
    parser.add_argument("--exit-seconds", type=int, default=20, help="结算后保持心跳、等待房间关闭的秒数")
    parser.add_argument("--interactive", action="store_true", help="打开准备阶段手动选宠、上符窗口")
    parser.add_argument("--robot-fail", action="store_true", help="机器人局直接提交 3 小局失败，不跑本地战斗")
    parser.add_argument("--robot-win", action="store_true", help="机器人局直接提交 3 小局胜利，不跑本地战斗")
    parser.add_argument("--robot-fail-streak", type=int, default=0, help="机器人连续失败 N 场后停止；遇到真人正常挂机并重置连续计数")
    parser.add_argument("--robot-only", action="store_true", help="只打机器人局，匹配到真人立即取消并停止")
    parser.add_argument("--human-escape", action="store_true", help="遇到真人直接断开连接逃跑并重连，用于累积连败求遇机器人；会计入逃跑，慎用")
    parser.add_argument("--human-escape-load", action="store_true", help="遇到真人先完成入房加载、进入战斗后再断开连接逃跑，可能被服务器判为逃跑")
    parser.add_argument("--escape-limit", type=int, default=3, help="连续逃跑达到该次数后停止，默认3；0为不限制")
    parser.add_argument("--robot-wait", type=int, default=9, help="机器人每小局提交前的等待秒数，默认9")
    parser.add_argument("--account", default="", help="账号文件名或路径，默认 account.local.json")
    parser.add_argument("--slot", type=int, default=-1, help="存档槽，默认取账号文件 record_index")
    args = parser.parse_args()
    if args.matches < 1:
        parser.error("匹配场数须为正整数")
    if args.robot_fail and args.robot_win:
        parser.error("--robot-fail 与 --robot-win 不能同时使用")
    if args.match_seconds < 10 or not 60 <= args.battle_seconds <= 1800:
        parser.error("匹配至少等待10秒，单场挂机时间须为60～1800秒")
    if not 5 <= args.exit_seconds <= 120:
        parser.error("结算等待须为5～120秒")
    if not 0 <= args.robot_wait <= 60:
        parser.error("机器人每小局等待须为0～60秒")
    if not 0 <= args.robot_fail_streak <= 20:
        parser.error("机器人连续失败场数须为0～20")
    if not 0 <= args.escape_limit <= 10:
        parser.error("逃跑上限须为0～10")
    flow = None
    try:
        root = Path(__file__).resolve().parent
        if args.account:
            account_path = Path(args.account)
            if not account_path.is_file():
                name = args.account if args.account.endswith(".json") else args.account + ".json"
                account_path = root / "accounts" / name
        else:
            account_path = root / "account.local.json"
        with account_path.open(encoding="utf-8") as stream:
            account = json.load(stream)
        slot = args.slot if args.slot >= 0 else int(account.get("record_index", 0))
        flow, info = connect(account, slot)
        coin_before = int(info.get("petBtlM") or 0)
        daily_limit = _daily_limit()
        daily_used = _daily_coin(info)
        print("[灵宠乱斗] 使用存档槽 %d，乱斗币 %d，今日已获 %d/%d"
              % (slot, coin_before, daily_used, daily_limit), flush=True)
        if daily_used >= daily_limit:
            print("[灵宠乱斗] 今日乱斗币已满 %d/%d，停止" % (daily_used, daily_limit), flush=True)
            return 0
        try:
            _print_grade(flow)
        except Exception as exc:
            print("[灵宠乱斗] 段位信息读取失败：%s" % exc, flush=True)
        if args.interactive:
            from pet_brawl_control import run_window
            args.record_index = slot
            run_window(flow, account['uid'], args)
            return 0
        events = queue.Queue()
        for route in EVENTS:
            flow.on(route, lambda body, name=route: events.put((name, body)))
        state = {"robot": 0}
        robot_fail = args.robot_fail or args.robot_fail_streak > 0
        played = 0
        escapes = 0
        while True:
            while not events.empty():
                events.get_nowait()
            print("[灵宠乱斗] 已打 %d/%d 场，逃跑 %d 次" % (played, args.matches, escapes), flush=True)
            result = _one_match(flow, events, args.match_seconds, args.battle_seconds, args.exit_seconds,
                                keepalive=False, robot_fail=robot_fail,
                              robot_win=args.robot_win, robot_only=args.robot_only, robot_wait=args.robot_wait,
                              slot=slot, coin_before=coin_before, state=state,
                              human_escape=args.human_escape, human_escape_load=args.human_escape_load)
            if result == "human_escape":
                escapes += 1
                print("[灵宠乱斗] 已断开连接逃跑，2 秒后重连继续匹配（逃跑不占场数）", flush=True)
                if args.escape_limit and escapes >= args.escape_limit:
                    print("[灵宠乱斗] 已连续逃跑 %d 次，达到上限停止" % escapes, flush=True)
                    break
                try:
                    flow.disconnect()
                except Exception:
                    pass
                flow = None
                time.sleep(2)
                flow, info = connect(account, slot)
                for route in EVENTS:
                    flow.on(route, lambda body, name=route: events.put((name, body)))
                coin_before = int(info.get("petBtlM") or 0)
                continue
            if not result:
                break
            played += 1
            if args.robot_fail_streak and state["robot"] >= args.robot_fail_streak:
                print("[灵宠乱斗] 已连续 %d 场机器人失败，按策略停止" % state["robot"], flush=True)
                break
            if played >= args.matches:
                print("[灵宠乱斗] 已完成 %d 场，停止" % played, flush=True)
                break
            latest_info = enter(flow, slot)
            coin_before = int(latest_info.get("petBtlM") or 0)
            daily_used = _daily_coin(latest_info)
            if daily_used >= daily_limit:
                print("[灵宠乱斗] 今日乱斗币已满 %d/%d，停止" % (daily_used, daily_limit), flush=True)
                break
            time.sleep(3)
    except RuntimeError as exc:
        print("[灵宠乱斗] %s" % exc, flush=True)
        return 1
    finally:
        if flow:
            flow.disconnect()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
