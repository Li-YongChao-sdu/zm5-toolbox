# zm5-game-ref

> **用途**：《造梦西游5》官方玩法设定 / 名称 / 机制 / 数据来源的查询入口。要知道某个玩法真实叫什么、官方客户端实际调哪些路由、某个日常 / 活动怎么运作、某张配置表从哪来、某状态存在哪个 `info.*` 字段时，先读本文件。
> **状态**：现行（流程正文）。流程正文唯一出处 = 本文件；各 agent 工具的 skill 目录只留指针（`.opencode/skills/zm5-game-ref/SKILL.md` 指向本文件）。

**涉及游戏机制 / 玩法名 / 路由 / 配置表 / 存档字段时，先读 `docs/GAME-REF.md`。**

## 三条铁律（先记住，能省几小时）

1. **路由名不可信，以客户端调用链为准**：一条路由常服务多个活动（`scene.activityHandler.*` 是通用领奖口，
   靠 `activeId` 区分）；有些路由名与玩法完全不对应（`scene.rebirthTowerHandler.*` = 轮回试炼）。
2. **路由存在 ≠ 客户端在用**：`tools/routes/routes_prod.json` 是**服务端路由表**，含客户端从不调用的项
   （例：`scene.questHandler.getQuestList` 存在，但客户端任务列表来自 entry `info.quest`）。
3. **名称从源码取，不要翻译**：
   - 全量官方名：`swf/decompiled/scripts/controllers/createModule/CreateGmCmd.as:141-153`（names）+ `onSelect`
   - 活动官方名：`app/assets/props/activity.json` 每行的 `name`
   - 兜底：模块 view 里的中文字串

## 怎么查（常用命令）

```powershell
# 1) 某个玩法的真实入口/调用链：先找模块，再找 Proxy
Get-ChildItem swf\decompiled\scripts\modules\<模块> -Recurse -Filter *.as
Select-String -Path swf\decompiled\scripts\modules\*\**\*.as -Pattern 'sendMessage\("scene\.'   # 谁发了什么

# 2) 某条路由到底谁在用
Select-String -Path (Get-ChildItem swf\decompiled\scripts -Recurse -Filter *.as).FullName -Pattern '<路由名>'

# 3) 官方名/活动分发
Select-String -Path swf\decompiled\scripts\controllers\createModule\CreateGmCmd.as -Pattern 'push\('
```

## 已沉淀的机制（按域查，先查再挖）

机制正文已按域拆到 **`docs/mech/*.md`**（自 `GAME-REF.md` §6 迁出）：
`bag.md`（背包 / 仓库 / 背包满判定）、`dungeon.md`（单人副本 / 星级 / 掉落 / 四族）、
`dungeon-run.md`（参数默认值 / 次数 / 背包闸）、`sweep.md`（扫荡）、
`shop.md`（黑市 / 月卡 / GlobalBuy）、`activity.md`（登高采菊 / 在线奖励 / 龙宫 / 成长有礼 / 盛典…）、
`arena.md`（竞技场 / 斗宠）、`social.md` + `system.md` + `elite_daily.md` + `multiplayer.md`。
`GAME-REF.md` §6 是索引。**先查再挖**。

## 输出要求

回答或实现涉及上述内容时，**引用 `文件:行`**；改名字一律用官方名；发现路由名与玩法不符时，
把机制结论回写到 `docs/mech/<域>.md`（名称表回写 `docs/GAME-REF.md` §2）。
