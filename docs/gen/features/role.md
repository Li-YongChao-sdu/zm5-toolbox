# 角色养成

> 装备、技能、法宝、翅膀、光环、时装、阵法、秘技等全部数值养成线。涉及 `refine` / `magicWeapon` / `wing` / `halo` / `fashion` / `formations` 等 20 个命名空间。

返回：[主页](../README.md) · [路由总表](../ROUTES.md)

## 职业技能

| code | 路由 | 中文名 |
|---:|---|---|
| 701 | `scene.skillHandler.skillUpgrade` | 技能升级 |
| 289 | `scene.characterHandler.resetAllSkill` | 重置全部技能 |
| 285 | `scene.characterHandler.changeJob` | 转职 |
| 290 | `scene.characterHandler.resetJob` | 重置职业 |

## 角色战力

| code | 路由 | 中文名 |
|---:|---|---|
| 286 | `scene.characterHandler.getPower` | 查询角色战力 |

## 装备锁定

| code | 路由 | 中文名 |
|---:|---|---|
| 345 | `scene.equipHandler.lock` | 装备上锁 |

## 衣橱（装备外观）

| code | 路由 | 中文名 |
|---:|---|---|
| 288 | `scene.characterHandler.putOnEquip` | 衣橱穿戴装备 |
| 297 | `scene.characterHandler.takeOffEquip` | 衣橱脱下装备 |
| 334 | `scene.equipHandler.activeWardRobe` | 激活衣橱 |

## 装备精炼

**时序**：精炼 → 进阶

| code | 路由 | 中文名 |
|---:|---|---|
| 348 | `scene.equipHandler.refine` | 装备精炼 |
| 335 | `scene.equipHandler.advance` | 装备进阶 |
| 336 | `scene.equipHandler.advanceWithTicket` | 点券装备进阶 |

## 装备洗练

**时序**：洗练 → 确认

| code | 路由 | 中文名 |
|---:|---|---|
| 349 | `scene.equipHandler.reset` | 装备洗练 |
| 350 | `scene.equipHandler.resetAttr` | 单条属性洗练 |
| 337 | `scene.equipHandler.confirmReset` | 确认装备洗练 |

## 宝石镶嵌

**时序**：镶嵌 → 摘除 → 提取 / 继承

| code | 路由 | 中文名 |
|---:|---|---|
| 344 | `scene.equipHandler.inlay` | 镶嵌宝石 |
| 351 | `scene.equipHandler.uninlay` | 摘除宝石 |
| 352 | `scene.equipHandler.uninlayAll` | 一键摘除宝石 |
| 342 | `scene.equipHandler.inject` | 注入属性 |
| 338 | `scene.equipHandler.extract` | 提取宝石 |
| 340 | `scene.equipHandler.inheritExtract` | 继承提取 |

## 宝石孔位

| code | 路由 | 中文名 |
|---:|---|---|
| 354 | `scene.equipHandler.upgradeHoleQuality` | 升级宝石孔品质 |

## 装备重铸

| code | 路由 | 中文名 |
|---:|---|---|
| 346 | `scene.equipHandler.recast` | 装备重铸 |
| 347 | `scene.equipHandler.recastSkill` | 重铸技能 |

## 宝石与道具分解

| code | 路由 | 中文名 |
|---:|---|---|
| 339 | `scene.equipHandler.gemResolve` | 宝石分解 |
| 463 | `scene.haloHandler.haloItemResolve` | 光环道具分解 |
| 700 | `scene.skillHandler.secretItemResolve` | 秘技道具分解 |

## 强运洗炼

| code | 路由 | 中文名 |
|---:|---|---|
| 675 | `scene.recordHandler.strongLuckRefine` | 强运洗炼 |

## 法宝升级与进阶

| code | 路由 | 中文名 |
|---:|---|---|
| 530 | `scene.magicWeaponHandler.upgrade` | 法宝升级 |
| 517 | `scene.magicWeaponHandler.advance` | 法宝进阶 |
| 518 | `scene.magicWeaponHandler.compose` | 法宝合成 |

## 法宝属性洗练

**时序**：尝试重置 → 确认

| code | 路由 | 中文名 |
|---:|---|---|
| 524 | `scene.magicWeaponHandler.tryResetAttr` | 尝试法宝属性重置 |
| 519 | `scene.magicWeaponHandler.confirmResetAttr` | 确认法宝属性重置 |
| 525 | `scene.magicWeaponHandler.tryResetAttrFree` | 免费法宝属性重置 |
| 526 | `scene.magicWeaponHandler.tryResetAttrFreeVIP` | VIP免费法宝属性重置 |
| 527 | `scene.magicWeaponHandler.tryResetLuckyAttr` | 尝试法宝幸运属性 |
| 520 | `scene.magicWeaponHandler.confirmResetLuckyAttr` | 确认法宝幸运属性 |

## 法宝符文

| code | 路由 | 中文名 |
|---:|---|---|
| 523 | `scene.magicWeaponHandler.inlayRune` | 镶嵌法宝符文 |
| 529 | `scene.magicWeaponHandler.uninlayRune` | 摘除法宝符文 |
| 528 | `scene.magicWeaponHandler.tryResetRuneAttr` | 尝试法宝符文重置 |
| 521 | `scene.magicWeaponHandler.confirmResetRuneAttr` | 确认法宝符文重置 |
| 522 | `scene.magicWeaponHandler.inheritRune` | 继承法宝符文 |

## 翅膀升级与进阶

| code | 路由 | 中文名 |
|---:|---|---|
| 765 | `scene.wingHandler.upgrade` | 翅膀升级 |
| 761 | `scene.wingHandler.feathterAdvance` | 翅膀进阶 |
| 756 | `scene.wingHandler.discard` | 分解羽毛 |
| 763 | `scene.wingHandler.oneKeyDiscard` | 一键分解羽毛 |

## 翅膀羽毛培养

| code | 路由 | 中文名 |
|---:|---|---|
| 757 | `scene.wingHandler.featherRest` | 羽毛培养 |
| 758 | `scene.wingHandler.featherSureRest` | 确认羽毛培养 |
| 759 | `scene.wingHandler.featherTicketRest` | 点券羽毛培养 |
| 760 | `scene.wingHandler.featherVIPRest` | VIP羽毛培养 |

## 翅膀宝石

| code | 路由 | 中文名 |
|---:|---|---|
| 762 | `scene.wingHandler.inlay` | 镶嵌翅膀宝石 |
| 764 | `scene.wingHandler.uninlay` | 摘除翅膀宝石 |

## 翅膀技能

| code | 路由 | 中文名 |
|---:|---|---|
| 766 | `scene.wingHandler.upgradeWingSkill` | 升级翅膀技能 |
| 296 | `scene.characterHandler.setWingSkillInWar` | 翅膀战斗技能开关 |

## 翅膀外形

| code | 路由 | 中文名 |
|---:|---|---|
| 754 | `scene.wingHandler.activeFacade` | 激活翅膀外形 |
| 755 | `scene.wingHandler.changeFacade` | 切换翅膀外形 |
| 295 | `scene.characterHandler.setShowWing` | 设置翅膀显示 |

## 光环获取与穿戴

| code | 路由 | 中文名 |
|---:|---|---|
| 457 | `scene.haloHandler.activeHalo` | 激活光环 |
| 460 | `scene.haloHandler.equipHalo` | 穿戴光环 |
| 456 | `scene.haloHandler.activeFacade` | 激活光环外形 |
| 459 | `scene.haloHandler.changeFacade` | 切换光环外形 |
| 292 | `scene.characterHandler.setShowHalo` | 设置光环显示 |

## 光环培养

| code | 路由 | 中文名 |
|---:|---|---|
| 464 | `scene.haloHandler.trainHalo` | 培养光环 |

## 时装进阶与传承

| code | 路由 | 中文名 |
|---:|---|---|
| 368 | `scene.fashionHandler.advance` | 时装进阶 |
| 369 | `scene.fashionHandler.advanceByItem` | 材料批量进阶 |
| 373 | `scene.fashionHandler.fashionInheritNew` | 时装传承(新) |
| 372 | `scene.fashionHandler.fashionInherit` | 时装传承 † |
| 371 | `scene.fashionHandler.discards` | 时装分解(新) |
| 370 | `scene.fashionHandler.discard` | 时装分解 † |
| 367 | `scene.fashionHandler.addBaoZhuExp` | 参与宝珠经验 |

## 称号

| code | 路由 | 中文名 |
|---:|---|---|
| 704 | `scene.titleHandler.activeTitle` | 激活称号 |
| 293 | `scene.characterHandler.setShowTitle` | 设置称号显示 |

## 武器之灵

| code | 路由 | 中文名 |
|---:|---|---|
| 284 | `scene.characterHandler.advanceWeaponSpirit` | 武器之灵进阶 |
| 294 | `scene.characterHandler.setShowWeaponSpirit` | 武器之灵显示 |

## 心法

| code | 路由 | 中文名 |
|---:|---|---|
| 287 | `scene.characterHandler.heartUpgrade` | 心法升级 |
| 299 | `scene.characterHandler.useMedical` | 使用心法 |

## 阵法旗

**时序**：装备 → 洗练 → 丢弃 / 卸下

| code | 路由 | 中文名 |
|---:|---|---|
| 376 | `scene.formationHandler.equip` | 装备阵法旗 |
| 380 | `scene.formationHandler.unequip` | 卸下阵法旗 |
| 377 | `scene.formationHandler.formationFlagRest` | 阵法旗洗练 |
| 378 | `scene.formationHandler.formationFlagSureRest` | 确认阵法旗洗练 |
| 375 | `scene.formationHandler.discardFormationFlag` | 丢弃阵法旗 |
| 379 | `scene.formationHandler.oneKeyDiscardFormationFlag` | 一键丢弃阵法旗 |

## 秘技

| code | 路由 | 中文名 |
|---:|---|---|
| 702 | `scene.skillHandler.upgradeSecretSkill` | 升级秘技 |
| 698 | `scene.skillHandler.equipSecretSill` | 装备秘技 |
| 699 | `scene.skillHandler.resetSecretSkill` | 重置秘技 |

## 成长与变强

| code | 路由 | 中文名 |
|---:|---|---|
| 298 | `scene.characterHandler.trainProgress` | 提交成长进度 |
| 516 | `scene.livenessHandler.getReward` | 领取成长奖励 |
