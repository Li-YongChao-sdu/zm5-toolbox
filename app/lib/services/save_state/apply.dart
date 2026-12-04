part of 'core.dart';

/// [SaveState.applyResponse] 的分块实现：按回包里的**数据家族**分组。
///
/// 为什么拆：原方法 540 多行，加一个回包字段要在一屏一屏地翻；拆开后每块只认一件事。
/// **块的调用顺序与原实现完全一致**（背包 / 法宝合成先后会影响同一件法宝的写入形态），
/// 新增字段时先想清楚它属于哪一块，别顺手挪动别的块。
extension _ApplyResponse on SaveState {
  /// 任务（官方 `TaskProxy` / `DailyTaskProxy`）。
  void _applyQuestBlock(
    Map<String, Object?> info,
    Map<String, Object?> m,
    String route,
  ) {
    // 任务（官方 TaskProxy / DailyTaskProxy）
    final quest = m['quest'];
    if (quest is Map) {
      final data = quest['data'];
      if (data is Map) {
        _mergeQuest(info, data); // activeAddQuestProgress：多一层
      } else {
        // commitQuest：官方 stateGetReward 硬编码置 3（TaskProxy.as:46）
        _mergeQuest(
          info,
          quest,
          forceStatus: route == 'scene.questHandler.commitQuest' ? 3 : null,
        );
      }
    }
    final newQuest = m['newQuest'];
    if (newQuest is List) {
      for (final q in newQuest) {
        _mergeQuest(info, q);
      }
    }
    final qId = asInt(m['qId'], orElse: -1); // giveUpQuest 回显
    if (qId >= 0) {
      _setQuestStatus(info, qId, 0);
    }
  }

  /// 幻兽喂养 + 羽毛洗练 / 镶嵌 / 卸下 + 翅膀升级（官方 `WingProxy` / `FairyManager`）。
  void _applyPetAndWingBlock(
    Map<String, Object?> info,
    Map<String, Object?> m,
    String route,
    Object? request,
  ) {
    // 幻兽喂养（官方 `FairyManager.updateFairyItemVo(data.fairy)`）：回包带
    // `fairy` 节点就按 `entityId` 写回背包 / p1/p2 装备条目 —— 喂完不重登也看得到新等级。
    final fairy = m['fairy'];
    if (fairy is Map) applyFairyUpdate(info, fairy);

    // 羽毛洗练（官方 `WingProxy.featherRestVipBack` / `FeatherSureMediator`）：
    // * 免费档 `needReplace == false` → 服务端已直接替换，立刻写镜像；
    // * 其余（材料/凤绒档、免费档 `needReplace == true`）先记「待确认」，
    //   等 `featherSureRest` 的 `replace` 回来再写新的或保留旧的。
    final feather = m['feather'];
    if (feather is Map) {
      final eid = '${feather['entityId'] ?? ''}';
      if (eid.isNotEmpty) {
        final auto =
            route == 'scene.wingHandler.featherVIPRest' &&
            !asBool(m['needReplace']);
        if (auto) {
          applyFeatherUpdate(info, feather);
          _pendingFeather = null;
        } else {
          _pendingFeather = <String, Object?>{
            'entityId': eid,
            'old': featherNodeOf(info, eid),
            'new': Map<String, Object?>.from(feather),
          };
        }
      }
    }
    if (route == 'scene.wingHandler.featherSureRest') {
      final req = request is Map ? request : null;
      final eid = '${req?['entityId'] ?? ''}';
      final pending = _pendingFeather;
      if (pending != null && '${pending['entityId']}' == eid) {
        final chosen = asBool(req?['replace'])
            ? pending['new']
            : pending['old'];
        if (chosen is Map) applyFeatherUpdate(info, chosen);
        _pendingFeather = null;
      } else if (m['feather'] is Map) {
        applyFeatherUpdate(info, m['feather']);
      }
    }

    // 翅膀升级 / 进阶（官方 `WingProxy.upgradeBack`）：回包 `give[0].data` 是
    // **更新后**的翅膀 vo —— `level == 1` 时官方走 `CMD_GIVE_ITEM`（进背包），
    // 其余（进阶）只 `updateWash` 本地 vo。不回并 → 解锁完镜像 level 还是 0：
    // 穿戴说「翅膀未解锁」、进阶又按 0 级那一行算材料（用户 2026-11-08 报
    // 「必须重登账号才正常」，重登就是重新整档读一遍）。
    if (route == 'scene.wingHandler.upgrade') {
      final give = m['give'];
      final first = give is List && give.isNotEmpty ? give.first : null;
      final node = first is Map ? (first['data'] ?? first) : null;
      applyWingUpdate(info, node, addIfMissing: true);
    }

    // 羽毛镶嵌 / 卸下（`WingProxy.featherInlayBack` / `featherUninlayBack`）：
    // 回包 `wing` 是更新后的 vo（`inlay` 已变）。不回并 → 孔位仍显示空的，
    // 同一根羽毛会被反复镶（官方 `WingManager.updateWingItemVo` 同源）。
    //
    // 背包那一侧也要跟着动：镶进去的从背包桶删掉、卸下来的放回背包 ——
    // 官方这两步都是**客户端本地**用 `CMD_CONSUME_ITEM` / `CMD_GIVE_ITEM` 补的
    // （`WingProxy.as:83-120`），服务端回包不带。
    if (route == 'scene.wingHandler.inlay' ||
        route == 'scene.wingHandler.uninlay') {
      applyWingUpdate(info, m['wing']);
      if (route == 'scene.wingHandler.uninlay') {
        addFeatherToBag(info, m['feather']);
      } else {
        dropBagFeathersInWing(info);
      }
    }

    // 分解羽毛（官方 `WingProxy.featherDiscardBack`）：回包 `featherEntityId`
    // 是**被吃掉的那根**，官方在本地 `CMD_CONSUME_ITEM` 扣背包；服务端不回整包
    // → 这里必须自己删，否则下一次挑候选还会挑中它（服务端「羽毛不存在」）。
    if (route == 'scene.wingHandler.discard') {
      final eid = '${m['featherEntityId'] ?? ''}'.trim();
      final bag = info['bag'];
      if (eid.isNotEmpty && bag is Map) {
        removeBagNodeByEntityId(bag['feather'], eid);
      }
    }
  }

  /// 法宝洗练 / 符魂洗练 + 阵法洗练（官方 `MagicWeaponProxy` / `ForProxy`）。
  void _applyWeaponAndFormationBlock(
    Map<String, Object?> info,
    Map<String, Object?> m,
    String route,
    Object? request,
  ) {
    // 法宝洗练（官方 `MagicWeaponProxy.tryResetAttrBack`）：回包 `newMagicWeapon`
    // 就是**已经生效**的新法宝，没有「保留 / 替换」确认 → 直接写回镜像
    // （p1/p2 装备 + 背包桶，`domain/magic_weapon.dart`）。
    final magicWeapon = m['newMagicWeapon'];
    if (magicWeapon is Map) applyMagicWeaponUpdate(info, magicWeapon);

    // 符魂洗练（官方 `MagicWeaponProxy.washRuneBack` / `washRuneSureBack`）：
    // 洗练回包只给候选 `newAttr`，不发 `confirmResetRuneAttr` 服务端就保留原属性
    // → 先记「待确认」，确认回包回来才按它写（回包带 `rune` 用它，没带用 pending 的 new）。
    if (route == 'scene.magicWeaponHandler.tryResetRuneAttr') {
      final newAttr = m['newAttr'];
      if (newAttr is Map) {
        final req = request is Map ? request : null;
        final eid = '${newAttr['entityId'] ?? req?['entityId'] ?? ''}'.trim();
        if (eid.isNotEmpty) {
          _pendingRune = <String, Object?>{
            'entityId': eid,
            'old': runeNodeOf(info, eid),
            'new': Map<String, Object?>.from(newAttr),
          };
        }
      }
    }
    if (route == 'scene.magicWeaponHandler.confirmResetRuneAttr') {
      final rune = m['rune'];
      if (rune is Map) {
        applyRuneUpdate(info, rune);
      } else {
        final candidate = _pendingRune?['new'];
        if (candidate is Map) applyRuneUpdate(info, candidate);
      }
      _pendingRune = null;
    }

    // 阵法洗练（官方 `ForProxy.as:96-119`）：洗练回包先记「待确认」，
    // `formationFlagSureRest` 的 `replace` 决定写新的还是保留旧的。
    if (route == 'scene.formationHandler.formationFlagRest') {
      final flag = m['formationFlag'];
      if (flag is Map) {
        final req = request is Map ? request : null;
        final eid = '${flag['entityId'] ?? req?['entityId'] ?? ''}'.trim();
        if (eid.isNotEmpty) {
          _pendingFormation = <String, Object?>{
            'entityId': eid,
            'old': formationFlagNodeOf(info, eid),
            'new': Map<String, Object?>.from(flag),
          };
        }
      }
    }
    if (route == 'scene.formationHandler.formationFlagSureRest') {
      final req = request is Map ? request : null;
      final eid = '${req?['entityId'] ?? ''}';
      final pending = _pendingFormation;
      if (pending != null && '${pending['entityId']}' == eid) {
        final chosen = asBool(req?['replace'])
            ? pending['new']
            : pending['old'];
        if (chosen is Map) applyFormationFlagUpdate(info, chosen);
      } else if (m['formationFlag'] is Map) {
        // 没有待确认（例如重登后首次确认）：回包带了整条阵旗就直接写。
        applyFormationFlagUpdate(info, m['formationFlag']);
      }
      _pendingFormation = null;
    }
  }

  /// 每日 / 每周设置、共享次数池、云梯、采集、药园（官方各 `initData`）。
  void _applyWorldSettingsBlock(
    Map<String, Object?> info,
    Map<String, Object?> m,
  ) {
    // 每日设置（官方 EveryDaySetting.initData：任何回包带就整块合并）
    final ed = m['everyDaySetting'];
    if (ed is Map) {
      final cur = info['everyDaySetting'];
      final dst = cur is Map ? cur : <String, Object?>{};
      for (final e in ed.entries) {
        dst['${e.key}'] = e.value;
      }
      info['everyDaySetting'] = dst;
    }

    // 通天河回包按 TTRManager.initData 整块替换，缺 escortData 表示已经离港或领奖。
    // ActivityManager.updateCyclicTrial replaces this block on each successful response.
    final halo = m['halo'];
    if (halo is Map) info['halo'] = Map<String, Object?>.from(halo);
    final rebirth = m['rebirthTower'];
    if (rebirth is Map) {
      info['rebirthTower'] = Map<String, Object?>.from(rebirth);
    }
    final river = m['tongtianRiver'];
    if (river is Map) {
      info['tongtianRiver'] = Map<String, Object?>.from(river);
    }

    // 共享宝箱次数池（官方 `EveryDaySetting.setDataOther("dungeonTreasure")`：
    // 读的是 **`info` 顶层**的同名键，任何回包带就整块合并 —— 这是"刷完噩梦，宝箱数不刷新"
    // 的根因：我们只读了进档快照，没有把回包里的新值并回来）
    final dt = m['dungeonTreasure'];
    if (dt is Map) {
      final cur = info['dungeonTreasure'];
      final dst = cur is Map ? cur : <String, Object?>{};
      for (final e in dt.entries) {
        dst['${e.key}'] = e.value;
      }
      info['dungeonTreasure'] = dst;
    }

    // 云梯棋盘（官方 `CloudLadderProxy.cloudLadder`：回包带 `cloudLadder` 就整体替换
    // `info.cloudLadder` —— `{pos, event, reward}`；`reward` 是「已领里程碑」的累积记录，
    // 必须并回来，否则领完奖 chip 不会更新）。
    final cl = m['cloudLadder'];
    if (cl is Map) {
      final cur = info['cloudLadder'];
      final dst = cur is Map ? cur : <String, Object?>{};
      for (final e in cl.entries) {
        dst['${e.key}'] = e.value;
      }
      info['cloudLadder'] = dst;
    }

    // 灵宠采集（官方 `CollectManager.initData(param1)` 接收 `collectData`）。
    // 服务端只下发**本次动到的位**（探针实测：开一个位只回 `{"0": ...}`，
    // 取消回 `{"0": null}`），所以这里**按位合并**、`null` 视为清空该位 ——
    // 整块替换会把其他正在采集的位擦掉。
    final collectData = m['collectData'];
    if (collectData is Map) {
      info['collectData'] = petCollectApplyCollectData(
        info['collectData'],
        collectData,
      );
    }

    // 幻兽派遣（官方 `FSendManager.initData(param1)`：`data = param1.fairyCollectData`）。
    // 三个回包（派遣 / 领奖 / 刷新）都可能只带动到的那一位，所以同灵宠采集一样
    // **按位合并**、`null` 视为清空该位 —— 回包缺键时不会把棋盘擦成空。
    final fairyCollect = m['fairyCollectData'];
    if (fairyCollect is Map) {
      info['fairyCollectData'] = fairyTrialApplyCollectData(
        info['fairyCollectData'],
        fairyCollect,
      );
    }

    // 灵宠试炼（官方 `PetTowerManager.updatePetDungeonSetting`：回包带
    // `petDungeonSetting` 就把 `layerId` / `dungeonHistory` / `trialStone`
    // **整块换掉**，不是按字段合并）。进下一周天 / 重置 / 结算都会带；
    // 不合并 → 同会话再跑一次仍按旧层数、旧通关记录规划。
    final petTower = m['petDungeonSetting'];
    if (petTower is Map) {
      info['petDungeonSetting'] = Map<String, Object?>.from(petTower);
    }

    // 联盟药园（官方 `GardenProxy.updateSoil`：每次都用回包整块重建 `GardenOwnVo`，
    // `GardenProxy.as:263-268`）。回包里的 `garden` 就是这座药园的**全量现状**
    // （包括铲掉之后少了的位），所以 `soil` 给了就整体换、没给只并标量。
    final garden = m['garden'];
    if (garden is Map) {
      info['garden'] = gardenApplyGarden(info['garden'], garden);
    }
  }

  /// 商城 / 镇妖塔 / 联盟 / 福利 / 成长 / 礼包 / 月卡 + 服务器时间。
  void _applyWorldPanelsBlock(
    Map<String, Object?> info,
    Map<String, Object?> m,
    String route,
  ) {
    // 商城「永久限购」已购计数（官方 `ShopMallManager.getIns().initData(param1)`：
    // 顶层 `shop` 存在时，本地 `shopLimitForever` 为空 → 整体替换、非空 → 按键合并，
    // 见 `ShopMallManager.as:49-63`）。限时抢购 / 快速养成的「买满没」读的就是
    // `info.shop[id].buyCount`（`shopBuy`）——没合并回包 → 买完仍显示可执行，
    // 重登读整档才对得上，与用户报的现象一致。任何回包带就合并。
    final shop = m['shop'];
    if (shop is Map) {
      final cur = info['shop'];
      if (cur is! Map || cur.isEmpty) {
        info['shop'] = shop; // 本地空 → 整体替换
      } else if (shop.isNotEmpty) {
        for (final e in shop.entries) {
          cur['${e.key}'] = e.value; // 本地非空 → 按键合并（旧键保留）
        }
      }
    }

    // 镇妖塔数据（官方 `DTManager.initData(param1)`：`demonTower.count` = 剩余挑战
    // 次数、`cur/bestRecord` 是层信息 —— 时光能量兑换 `buyDemonTowerCnt` 的回包就
    // 靠它更新；进档时 `EnterRecordCmd.as:161` 也走同一处）。任何回包带就整块合并。
    final dtRaw = m['demonTower'];
    if (dtRaw is Map) {
      final cur = info['demonTower'];
      final dst = cur is Map ? cur : <String, Object?>{};
      for (final e in dtRaw.entries) {
        dst['${e.key}'] = e.value;
      }
      info['demonTower'] = dst;
    }

    // 每周设置（官方 EveryWeekSetting.initData：联盟捐献 `devote` 在这里）
    final ew = m['everyWeekSetting'];
    if (ew is Map) {
      final cur = info['everyWeekSetting'];
      final dst = cur is Map ? cur : <String, Object?>{};
      for (final e in ew.entries) {
        dst['${e.key}'] = e.value;
      }
      info['everyWeekSetting'] = dst;
    }

    // 联盟自身数据（官方 `UnionManager.updateDevote` → `initData({"league":param1.self})`）
    final self = m['self'];
    if (self is Map &&
        (self.containsKey('leagueId') || self.containsKey('leagueDevote'))) {
      final cur = info['league'];
      final dst = cur is Map ? cur : <String, Object?>{};
      for (final e in self.entries) {
        dst['${e.key}'] = e.value;
      }
      info['league'] = dst;
    }

    // 盛典福利（官方 `HWManager.initData(param1)`：任何回包带 `holidayWelfare`
    // 就整体覆盖 `holidayMoney`/`rewardHistory`/`open`）。
    final hw = m['holidayWelfare'];
    if (hw is Map) {
      final cur = info['holidayWelfare'];
      final dst = cur is Map ? cur : <String, Object?>{};
      for (final e in hw.entries) {
        dst['${e.key}'] = e.value;
      }
      info['holidayWelfare'] = dst;
    }

    // 新手养成（官方 `WDTProxy.backFun`：`Unify.player.whiteDragon = param1.whiteDragon`
    // —— **整块替换**）。
    final wd = m['whiteDragon'];
    if (wd is Map) {
      info['whiteDragon'] = Map<String, Object?>.from(wd);
    }

    // 成长挑战（官方 `GrowthManager.initData(param1)`：回包带 `growthChallenge` 就
    // 整块重建 `lv / exp / rewards / endTime`，见 `GrowthManager.as:56-72`）。
    // `rewards` 领过一档就多一个键 —— 不回并，领完仍显示「可领」、会反复重领。
    final gc = m['growthChallenge'];
    if (gc is Map) {
      info['growthChallenge'] = Map<String, Object?>.from(gc);
    }

    // 新成长登录有礼（官方 `LoginRewardProxy.getRewardBack` →
    // `LoginRewardManager.initData(param1.landingReward)` —— **整块替换**：
    // `day` / `lastGetTime` / `activeId` 由服务端这一包说了算，见
    // `LoginRewardManager.as:29-41`）。
    final lr = m['landingReward'];
    if (lr is Map) {
      final key = route == 'scene.activityHandler.getLandingRewardOther'
          ? 'landingRewardOther'
          : 'landingReward';
      info[key] = Map<String, Object?>.from(lr);
    }

    final relic = m['relicTreasure'];
    if (relic is Map) {
      info['relicTreasure'] = Map<String, Object?>.from(relic);
    }

    // 每日任务得时装（官方 `DailyTaskProxy.signInBack`/`getRewardBack`：
    // `DailyTaskManager.initData(param1.data)` —— 数据在回包 `data` 里）。
    if (route == 'scene.dailyTaskHandler.dailyTaskSignIn' ||
        route == 'scene.dailyTaskHandler.getReward') {
      final dt = m['data'];
      if (dt is Map) {
        final cur = info['dailyTaskSpecial'];
        final dst = cur is Map ? cur : <String, Object?>{};
        for (final e in dt.entries) {
          dst['${e.key}'] = e.value;
        }
        info['dailyTaskSpecial'] = dst;
      }
    }

    // 已领礼包（官方 `GiftBagManager.initData` → `pushHandler`：按键合并；签订红包
    // 回包带 `gift` 时把新领的 giftId 记进本地，`hasGiftById` 才说得对）。
    final gift = m['gift'];
    if (gift is Map) {
      final cur = info['gift'];
      final dst = cur is Map ? cur : <String, Object?>{};
      for (final e in gift.entries) {
        dst['${e.key}'] = e.value;
      }
      info['gift'] = dst;
    }

    // 月卡（官方 `MonthCardProxy.getRewardBack`：`monthCardData = param1.monthCard` —— 整块替换）。
    // 不回并 → 领完仍显示「未领取」：可领判据读 `history[今天]`（`month_card.dart`），
    // 本地那份停在进档快照 → 领完仍判「今天没领」。只整块替换，**不**按卡 id 合并、
    // 也**不**在本地伪造 `history` 条目（P0：不篡改服务端结果）。
    final mc = m['monthCard'];
    if (mc is Map && mc.isNotEmpty) {
      info['monthCard'] = Map<String, Object?>.from(mc);
    }

    // 服务器时间（官方多处直接覆盖 GameData.serverTime）
    final st = m['serverTime'];
    if (st is num) {
      _timeBase = DateTime.fromMillisecondsSinceEpoch(st.toInt());
      _timeLocal = clock.now();
      info['serverTime'] = st.toInt();
    }
  }

  /// 货币 / 经验 / 背包 / 穿脱（官方 `GiveItemCmd` / `BagModelManager`）。
  void _applyAssetBlock(
    Map<String, Object?> info,
    Object? resp,
    String route,
    Object? request,
  ) {
    // `give` 是地图掉落清单、不是到手物的路由：整块资产增量都不认
    // （官方只 addDrops，不进 CMD_GIVE_ITEM；依据见 [kDropListGiveRoutes]）。
    if (kDropListGiveRoutes.contains(route)) return;

    // 货币/资源（官方 GiveItemCmd/ConsumeItemCmd → updateMoney）
    applyCoinDelta(info, resp);

    // 角色经验/等级（官方 GiveItemCmd → addExp → UserVO.updateExp）：
    // 回包 give 里 coin/exp 即按 EXP 表逐级升级，写回 p1，无需重登。
    applyRoleExpDelta(info, resp, tableReader);

    // 背包（官方 BagModelManager 增删）
    final bag = info['bag'];
    if (bag is Map) {
      final bagMap = bag.cast<String, Object?>();
      applyBagDelta(bagMap, resp, onSkip: (_) {});
      // 仓库互转（官方 WarehouseProxy：用本地发起参数 / `moved` 更新内存模型）。
      applyWarehouseDelta(bagMap, route, resp, request: request);
      // 锁定 / 解锁（官方 BagMediator → checkLock(回包 equip)）。
      final req = request is Map ? request : null;
      applyLockDelta(
        bagMap,
        resp,
        type: '${req?['type'] ?? ''}',
        entityId: req?['entityId'],
      );
      // 出售（官方 `SellItemCmd.backFunction`：回包**顶层** `{id, count, type}`
      // → 删/扣该条目）。出售不走 give/consume，漏了它 → 卖完列表不刷新。
      applySellDelta(bagMap, route, resp);
    }

    // 开格（官方 `BackpackProxy.bagExtendBack` → `BagModelManager.updateBagItemMax`：
    // 回包 `{type, newMax}` → 对应袋子的 `*BagMax`）。不回并 → 开完仍显示旧格数。
    if (route == 'scene.recordHandler.openPack') {
      applyBagExtend(info, resp);
    }

    // 穿上装备（官方 `PutonItemCmd.backFunction`：新装备进 `equipments[part]`、
    // 旧装备回背包）。不回并 → 背包/在穿列表停在旧状态。
    //
    // **翅膀走同一条路由**（`type == "wing"`），但落位与装备不同（桶是 `bag.wing`、
    // 槽位是 `equipments.wing`）→ 交给 `applyWingPutOn`。不分支的话镜像停在
    // 「没穿」，后面的羽毛镶嵌会再穿一次 → 服务端「翅膀不存在!」（2026-11-08）。
    // **称号同理**（`type == "title"`，桶 `bag.title` / 槽位 `equipments.title`）：
    // 不分支的话镜像里称号既没离开背包也没穿上 → 门槛误判「已完成·已穿戴」，
    // 实际上一个都没穿（2026-11-09）。
    // **法宝也走这条路由**（`type == "amulet"`，桶 `bag.magicWeapon` /
    // 槽位 `equipments.amulet`）：不分支的话镜像停在「没穿」，合成任务报
    // 「穿戴结果未变化」、下一次穿戴被回「该法宝已装备」（2026-11-18 日志）。
    if (route == 'scene.characterHandler.putOnEquip') {
      final reqType = request is Map ? '${request['type']}' : '';
      if (reqType == 'wing') {
        applyWingPutOn(info, request, resp);
      } else if (reqType == 'title') {
        applyTitlePutOn(info, request, resp);
      } else if (reqType == 'amulet') {
        applyAmuletPutOn(info, request, resp);
      } else if (reqType == 'pet') {
        // 宠物桶与出战栏由统一的 applyPetTrainingResponse 合并。
      } else {
        applyPutOnEquip(info, request, resp);
      }
    }
  }

  /// 心法 / 丹药 / 装备强化 / 炼丹炉（客户端本地自增或整件替换）。
  void _applyCharacterBlock(
    Map<String, Object?> info,
    Map<String, Object?> m,
    Object? resp,
    String route,
    Object? request,
  ) {
    // 心法升级（官方 `HeartMedicalProxy.backHeartUpgrade` → `HeartMedicalManager.setDataById`：
    // 回包只带 `heartId`，新等级由客户端**本地自增**（`currentNode.data[heartId]++`）。
    // 不回并 → 「初阶心法进阶」的状态停在进档快照，升完仍提示可升，重登才刷新）。
    if (route == 'scene.characterHandler.heartUpgrade') {
      final heartId = m['heartId'];
      if (heartId != null) {
        final req = request is Map ? request : const <String, Object?>{};
        final index = asInt(req['index'], orElse: 0);
        final role = info['p${index == 0 ? 1 : 2}'];
        final heart = role is Map ? role['heart'] : null;
        if (heart is Map) {
          final key = '$heartId';
          heart[key] = asInt(heart[key], orElse: 0) + 1;
        }
      }
    }

    // 服用丹药（官方 `HeartMedicalProxy.backFun` → `HeartMedicalManager.setDataById`：
    // 回包回显 `medicalId`，已吃颗数由客户端**本地自增**（`currentNode.data[id]++`，
    // 第一次 = 1）。`medicalId` 是 `Medical` 表的 9 位键（101008001），存档
    // `p1.medical` 也按它计数。不回并 → 「还差几颗」永远按旧值算，会一直吃到
    // `numMax` 被服务端拒；仓库一次取来一批时更明显（2026-11-11）。
    if (route == 'scene.characterHandler.useMedical') {
      final req = request is Map ? request : const <String, Object?>{};
      final rawId = m['medicalId'] ?? req['medicalId'];
      final medicalId = rawId == null ? '' : '$rawId';
      if (medicalId.isNotEmpty) {
        final index = asInt(req['index'], orElse: 0);
        final role = info['p${index == 0 ? 1 : 2}'];
        if (role is Map) {
          final cur = role['medical'];
          final medical = cur is Map ? cur : <String, Object?>{};
          medical[medicalId] = asInt(medical[medicalId], orElse: 0) + 1;
          role['medical'] = medical;
        }
      }
    }

    // 强化 / 进阶（官方 `RefineProxy.updateData`：回包 `equip` 是更新后的整件装备）。
    // **镶嵌 / 摘除宝石走同一个 `updateData`**（`RefineProxy.as:310-333`）：
    // 回包 `equip.inlay` 变了，不合并回去 → 孔位永远是空的，同一颗宝石会被反复镶。
    if (route == 'scene.equipHandler.refine' ||
        route == 'scene.equipHandler.advance' ||
        route == 'scene.equipHandler.inlay' ||
        route == 'scene.equipHandler.uninlay' ||
        route == 'scene.equipHandler.uninlayAll') {
      final equip = m['equip'];
      if (equip is Map) applyEquipUpdate(info, equip);
    }

    // 炼丹炉合成（官方服务端在回包顶层 `compose` 整体返回最新炉状态：level/exp）。
    // 不回并 → 本地 info.compose 停在进档快照，门槛会误判等级、任务也会反复发。
    if (route == 'scene.itemHandler.compose') {
      final c = m['compose'];
      if (c is Map) {
        final dst = <String, Object?>{};
        final cur = info['compose'];
        if (cur is Map) dst.addAll(cur.cast<String, Object?>());
        c.forEach((k, v) => dst['$k'] = v);
        info['compose'] = dst;
      }
    }
  }

  /// 法宝合成 / 升级 / 符魂镶嵌（官方 `MagicWeaponProxy` 各回包）。
  void _applyWeaponTailBlock(
    Map<String, Object?> info,
    Map<String, Object?> m,
    String route,
  ) {
    // 法宝合成（官方 `MagicWeaponProxy.composeBack`：新法宝在 `give[0].data`，
    // 不是 `consume/give` 的普通道具形态）。
    if (route == 'scene.magicWeaponHandler.compose') {
      final give = m['give'];
      if (give is List) {
        for (final e in give) {
          if (e is! Map || '${e['type']}' != 'amulet') continue;
          applyMagicWeaponAdd(info, e['data']);
        }
      }
    }

    // 法宝升级 / 进阶（官方 `MagicWeaponProxy.upgradeBack` / `advanceBack`：
    // 回包 `magicWeapon` 是更新后的整件法宝）。不回并 → 任务会反复发同一级。
    if (route == 'scene.magicWeaponHandler.upgrade' ||
        route == 'scene.magicWeaponHandler.advance') {
      applyMagicWeaponUpdate(info, m['magicWeapon']);
    }

    // 符魂镶嵌 / 卸下（官方 `MagicWeaponProxy.updateInlayBack`，两条路由共用）：
    // 回包 `magicWeapon` 是更新后的整件法宝（`inlay` 已变）；
    // * `runeEntityId` = 这次**镶进去**的那根 → 从符魂包扣掉（官方
    //   `BagModelManager.runes.removeItemByEntityId`，本地删，回包不带 give）；
    // * `rune` = 这次**卸下来**的那根 → 放回符魂包（官方 `runes.addItem`）。
    //
    // 不回并的后果（用户 2026-11-18 日志）：第一次镶嵌服务端已成功，镜像里符魂
    // 还在背包、孔位还是空的 → 下一轮挑中同一根再镶一次 → 服务端「灵符不在背包中」。
    if (route == 'scene.magicWeaponHandler.inlayRune' ||
        route == 'scene.magicWeaponHandler.uninlayRune') {
      applyMagicWeaponUpdate(info, m['magicWeapon']);
      final bag = info['bag'];
      if (bag is Map) {
        final consumed = '${m['runeEntityId'] ?? ''}'.trim();
        if (consumed.isNotEmpty) {
          removeBagNodeByEntityId(bag['rune'], consumed);
        }
        final back = m['rune'];
        if (back is Map) {
          final node = Map<String, Object?>.from(back.cast<Object?, Object?>());
          final eid = '${node['entityId'] ?? ''}'.trim();
          if (eid.isNotEmpty) {
            bag['rune'] ??= <String, Object?>{};
            addBagNode(bag['rune'], node);
          }
        }
      }
    }
  }

  /// 副本通关记录 / 建本记次数 / 盛夏登录有礼（官方 `finishSingleCopy` / `LR15Proxy`）。
  void _applyDungeonBlock(
    Map<String, Object?> info,
    Map<String, Object?> m,
    String route,
    Object? request,
  ) {
    // 副本通关进度（官方 `finishSingleCopy` 回包 `dungeon` = 该关最新单条记录；
    // 形状 `{id, star, starInfo, dailyCount, passNum}`）
    final dungeonRec = m['dungeon'];
    final mergedDungeon =
        dungeonRec is Map &&
        dungeonRec['id'] != null &&
        (dungeonRec.containsKey('passNum') ||
            dungeonRec.containsKey('dailyCount'));
    if (mergedDungeon) {
      _mergeDungeonRecord(info, dungeonRec);
    }

    // **建本成功 = 这一关今天的次数已经用掉一轮**，官方客户端在进战斗场景时
    // 就把 `dailyCount` 本地加 1（`CreateBattleCmd.as:104-107` → `LevelRecordVO.dailyFight()`）。
    // 不跟这一步，从建本到结算之间镜像会少算一轮：这期间界面说「还剩 N 次」，
    // 服务端那边已经用掉了 —— 2026-11-13 用户报的九宫塔「显示还有 1 次、
    // 执行说没次数」就是在这段窗口里。
    //
    // 回包自己带了这一关的 `dungeon` 记录（服务端权威值）时就以回包为准，不再加，
    // 免得同一次建本算两遍。
    if (!mergedDungeon && route == 'scene.copyHandler.createSinglePlayerCopy') {
      _mirrorDailyFight(info, request);
    }

    // 登录有礼·限时 15 天（官方 `LR15Proxy.rewardOneBack` → `LR15Manager.initData(param1)`：
    // 官方就是**从这条领取回包**读 `param1.summerLogin[activityId]` 更新本地存档，
    // 不是我们编出来的更新通道）。按活动 id 整块替换、其它活动保留 ——
    // 不回并 → `totalReward` 永久停在进档那一份，领完了仍提示可领（bug#4）。
    final sl = m['summerLogin'];
    if (sl is Map) {
      final cur = info['summerLogin'] is Map
          ? Map<String, Object?>.from(info['summerLogin'] as Map)
          : <String, Object?>{};
      for (final e in sl.entries) {
        cur['${e.key}'] = e.value;
      }
      info['summerLogin'] = cur;
    }
  }
}
