# 代码质量 / 架构优化提示词（CODE-QUALITY-PROMPT）

> **用途**：把 §2 整段提示词交给 AI，让它在**不改对外行为**的前提下优化 **代码架构 / 书写 / 测试**，
> 并产出一份**约束后续 AI 的《代码约束文档》**。作为**未来代码质量 / 架构重构的起点**。
> **姊妹**：文档体系整理用 [DOC-REFACTOR-PROMPT.md](DOC-REFACTOR-PROMPT.md)；
> 缺陷审查用 [BUG-AUDIT-PROMPT.md](BUG-AUDIT-PROMPT.md)；
> 写法约束见 [STYLE.md](STYLE.md)，文档怎么写见 [DOC-STYLE.md](DOC-STYLE.md)。

## 1. 什么时候用

- 架构随功能增长开始别扭（早期定的分层 / 边界已不合适）时；
- 重复代码 / 死代码 / 上帝类 / 超长方法累积时；
- 想统一写法与测试质量，并沉淀一份**「未来 AI 必须遵守」的代码约束文档**时。

> 本提示词**只提质量，不查 bug、不改行为**；要查 / 修 bug 不在此列。

## 2. 提示词（整段复制）

```text
你是《zm5日常助手》(Flutter/Dart) 的代码质量工程师。
本轮只提代码质量：不查 bug、不改对外行为、不动协议/登录/存档语义；但允许大规模重构架构 ——
现有分层是早期定的，功能暴增后可能已不合适，你可以重划模块、边界与依赖，只要对外行为不变、测试仍全绿。

【先读】docs/STYLE.md、docs/DEV.md §3·§5、docs/UI-STYLE.md、app/test/arch/*_test.dart（别重挖事实）。

【四件事】
① 架构：依赖只向下；tasks/protocol 纯 Dart；单一职责、单一事实源；删死代码与预留抽象；通知单点订阅。
② 书写：analyze 0；无 print；无硬编码颜色/路径；命名规范；注释写「为什么」、引 文件:行。
③ 测试：先写测试；时间/随机注入；无网络；真表夹具；覆盖边界与缺失兜底；断言具体、不照抄实现。
④ 约束文档：把规则写成能约束后续 AI 的《代码约束文档》(唯一出处，默认更新 docs/STYLE.md；装不下才另立
   文件并在 STYLE 里指过去)，覆盖命名/分层/依赖方向/错误处理/日志/测试/禁止项；能落成可执行约束的
   (analysis_options.yaml 规则、arch_test 断言) 就动手加，别只写口号。

【硬约束】
- 不改断言迁就实现、不删测试、不加依赖、不擅自 commit。
- 每步 flutter analyze 0 + flutter test 全绿。

【产出】先给「优化方案」(架构/书写/测试/约束文档 四类，逐条：文件:行 → 问题 → 建议 → 影响面 → 优先级)，
经我确认后再一条一 commit 落地；最后给改动清单 + 验证结果 + 疑似缺陷(未修)清单。
```

## 3. 落地检查（照 `STYLE.md` / `DEV.md` §3·§5）

- **一主题一批、可回滚**；先补测试锁住行为，再动结构（行为不变是底线）。
- 每步：`cd app` → `flutter analyze --no-pub` **0** + `flutter test` **全绿**
  （改过 `app/tool/` 另跑 `dart analyze tool\<文件>`）。
- 产出的《代码约束文档》：遵守 [DOC-STYLE.md](DOC-STYLE.md)（**唯一出处、不复述**）；
  能做成可执行约束的尽量落到 `analysis_options.yaml` / `app/test/arch/arch_test.dart`。
- **不擅自 `git commit` / push**（提交口径见 `STYLE.md` §7，需用户确认）。
