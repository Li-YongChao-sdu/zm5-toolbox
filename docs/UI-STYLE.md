# UI 风格约束

> 本文是「界面怎么写、长什么样」的约束；「做什么」看 [DEV.md](DEV.md)，代码 / 命名 / 提交看
> [STYLE.md](STYLE.md)。**违反本文的 UI 改动不合并。**
>
> 生效方式：关键条目由 `app/test/arch/ui_style_test.dart` **可执行地**守住 ——
> 违反了 `flutter test` 直接红（对照表见本文 §11）。所以本文不写「建议」「尽量」，
> 只写「必须 / 禁止」，并且每条都能指出唯一实现文件。

**唯一事实源（改风格先改这些，不要就地改调用处）**

| 文件 | 管什么 |
|---|---|
| `app/lib/ui/tokens.dart` | 数值（`Radii` / `Gaps` / `Rows`）、字号（`Zm5Text`）与语义色（`Zm5Colors`）；极值色 `Zm5Ink`；种子色 |
| `app/lib/ui/theme.dart` | 明暗两套主题、内嵌字体 `Zm5Sans` 与回退链、输入框 / 卡片 / Tab / Tooltip 等默认样式（**不再管按钮**） |
| `app/lib/ui/widgets/toast.dart` | 顶部轻提示（瞬态反馈的唯一出口） |
| `app/lib/ui/widgets/search_entry.dart` | 搜索入口 |
| `app/lib/ui/widgets/zm5_icon_button.dart` | 行内图标按钮 |
| `app/lib/ui/widgets/zm5_button.dart` | 标准按钮（层级 / 尺寸 / 配色） |
| `app/lib/ui/widgets/zm5_switch.dart` | 开关 / 开关行 |
| `app/lib/ui/widgets/section_header.dart` | 区块小标题 / 可折叠区标题 |
| `app/lib/ui/widgets/empty_state.dart` | 空状态 |
| `app/lib/ui/widgets/tag.dart` + `status_badge.dart` | 小标签 / 状态徽章 |
| `app/lib/ui/widgets/dialogs.dart` | 确认框、参数弹窗外壳 |
| `app/lib/ui/widgets/zm5_dropdown.dart` | 下拉选择 |

---

## 0. 三条总则

**0.1 同名同形态的控件必须同一实现。**
一次改动，处处一致；不允许「日常页的搜索框」和「背包的搜索框」各写一份。
> 正例：搜索入口只有 `SearchEntry`（日常页 / 背包 / 关卡表头共用）。
> 反例：`daily_page.dart` 与 `dungeon_editor.dart` 原来各写一套 `_searchEntry()`
> —— 展开了撑不撑高、叉号常不常驻、失焦收不收，三处结论都不一样。

**0.2 相似功能必须同形态、同位置。**
「搜索、轻提示、空状态、区块标题、行内动作、小标签、可折叠区」这几类，全程序各只有
一种长相。判定标准：**把它们并排放在一屏里，用户会不会以为这是两个不同的东西？** 会，就是不一致。
> 正例：所有空态都是 `EmptyState`（图标 + 灰字说明，居中）。
> 反例：`accounts_page.dart` / `batch_page.dart` / `changelog_page.dart` / `log_view.dart`
> 原来各写一句 `Center(child: Text('…'))` —— 字号 12 / 12.5 / 默认 14 各不相同、没有图标。

**0.3 宁可抽控件，也不许复制第二份；但**单处不抽**（DEV.md P3）。**
新写一段 UI 之前先问：这段东西在别处是不是已经有了一份？有 → 抽出来（第 2 处就是抽的时机）；
只有这一处 → 就地写，别为将来预留。
> 反例：`accounts_page._tag` 与 `daily_page._stepSummaryChip` 是把同一段
> `Container(padding: 6×1, radius 4, Text(10.5))` 抄了四遍，各自还漂了 0.5px。

---

## 1. 瞬态反馈（点下去之后，用户怎么知道发生了什么）

### 1.1 三个渠道，各有边界

| 渠道 | 唯一实现 | 用来干什么 | 例子 |
|---|---|---|---|
| **日志** | `runtimeProvider.log`（`core/logger.dart`） | 操作**结果**与**可追溯记录**：谁在什么时候对谁做了什么、成没成、服务端原话是什么 | 背包道具操作结果（`bag_pane._logResult`）、一键日常每步 ✅/❌ |
| **顶部轻提示** | `showTopToast`（`ui/widgets/toast.dart`） | 点下去的**即时反馈**：用户当场就要看见的一件小事；不需要留痕 | 「已登录」「这件道具没有可执行的操作」「已复制 N 行」 |
| **确认对话框** | `confirm()`（`ui/widgets/dialogs.dart`） | **破坏性 / 不可逆**操作的二次确认 | 删除方案、删除存档、出售道具 |

- **判断谁是结果、谁是提示**：需要「事后还能翻到」→ 日志；只要「现在知道一下」→ 轻提示。
  两者可以同时用（先弹提示，再写日志），但**不能只弹提示而不留日志**（面向用户的成功/失败动作）。
- **禁止 `ScaffoldMessenger.showSnackBar` / `SnackBar`。**
  为什么：底部条会**盖住日志面板**（用户反馈的原始症状 —— 日志是本程序的核心界面，DEV.md P1），
  而且底部条与顶部的漂浮位置不一致，用户原话要求「漂浮的提示位置一致」。
  （已由 UI-1 守住；`theme.dart` 里的 `snackBarTheme` 也已一并删除 —— 不留禁用控件的样式位。）

### 1.2 位置与样式**只能**来自 `toast.dart` 一处

- 位置：顶部下滑淡入、`MediaQuery.padding.top + 10`、水平居中、最大宽 520；**同时只留一条**
  （新的顶掉旧的）；2.2 秒自动消失，**点一下也能立刻消掉**。
- 样式：圆角药丸 + `surface` 底 + 细分隔色描边 + 语义色图标（`zc.ok` / `zc.danger`）+ 13px 字。
- **禁止在别处自建 `OverlayEntry` / 自建 `Positioned` 漂浮层去做提示**
  —— 否则位置、时长、消掉方式立刻分叉（已由 UI-2 守住）。
- 调用形态：
  ```dart
  showTopToast(context, '已加入「联盟贡献」');            // 常态（成功/中性）
  showTopToast(context, '打开失败：$path', danger: true); // 失败/危险
  ```
  页面里允许保留一行私有别名（如 `void _snack(String m) => showTopToast(context, m);`），
  但**不许**在别名里另做样式或另找位置。

---

## 2. 搜索入口（`SearchEntry`）

**统一形态**：收起态**一个小图标** → 点开**就地**展开一个窄输入框 →
输入框里**叉号常驻**（点了 = 清空关键词 + 收起）→ 结果**浮在内容上**（不顶布局）。

| 规矩 | 为什么 |
|---|---|
| 只能经 `SearchEntry`（`ui/widgets/search_entry.dart`） | 三处实现就三种行为；形态分叉后用户要重新学一遍 |
| 展开 / 收起**不改变所在行的高度** | 2026-10-14 用户点名：搜索框一弹出来整行被顶高，上面的分隔线和下面的列表全被顶开。控件高度固定 `kSearchEntryHeight = 26`，所在行固定 `Rows.tabRow = 30` |
| 叉号**常驻**（刚展开就有） | 原来「没打字就没有叉」→ 展开后根本关不掉，只能自己敲键盘删光 |
| **失焦且关键词为空**时自动收起 | 把空间还给那一行；有词时保持展开（否则点结果那一刻列表先没了） |
| 关键词经 `onChanged` 上抛，结果怎么显示由**调用方**决定 | 控件不认识业务：日常页搜「任务名 / 分类 / 说明」、关卡表头只搜**当前档位**、背包**跨二级分类**搜 —— 三套搜索口径不能塞进控件 |
| 宽度统一 170 | 同类控件同宽才叫同形态（控件留着 `width` 参数，但不要随手指一个数） |
| 收起态 tooltip 想更具体时传 `tooltip:`（不与输入框 hint 共用） | hint 在框里必须短；tooltip 该说清范围（如「搜索关卡（本档位）」）—— 别为了统一而丢信息 |
| Key 固定为 `<前缀>-search` / `-search-toggle` / `-search-clear` | 测试与自动化靠它钉形态（§10） |

> 正例：日常页 tab 行右侧、背包二级分类行右侧、关卡表头右侧 —— 三处**同一份控件**、
> 同一行高、同一个展开动画。
> 反例（已被改掉）：`dungeon_editor.dart` 自己写了一份，展开时输入框高 26、收起时图标 16，
> 结果一个字都不带 `key`，叉号在 13px 上；背包那份又把上限写成 32×32。

**结果为空**时也用空状态（§7）：`EmptyState(message: '没有匹配「x」的…', icon: Icons.search_off)`。

---

## 3. 区块标题 / 分组 / 可折叠区

- **区块小标题**（分组用）：`SectionHeader`（`ui/widgets/section_header.dart`）——
  12px、`FontWeight.w600`、`context.zc.muted`。可选右侧补充信息（`trailing`，如关区「已通 3/10」）；
  对话框内的分组加一条细线（`rule: true`）。
  > 正例：日常页分类小标题、关卡「大地图」小标题、设置页「关于 / 高级」分段标题、
  > 参数弹窗里的「高级」。
  > 反例：原来四处分别是 11 / 11.5 / 12 / 12px，有两处还带细线。
- **可折叠区标题**（「高级」这类）：`CollapsibleHeader` —— **整行可点**（高 `Rows.collapseHeader` = 36），
  左侧 `expand_more / chevron_right`（18，muted），标题 12.5 muted，右侧常驻「展开 / 收起」（11.5 muted）。
  展开状态由调用方持有，`key` 由调用方给（`advanced-toggle` / `settings-advanced-toggle`）。
  > 为什么整行可点：原来是一行 12px 小字，手机上几乎点不准。
  > 反例：刷图编辑器 36 高 / 设置页 38 高、字号 12.5 / 13、内边距 10 / 12 —— 各写一份。
- **卡片标题**（「一键方案」「档3 · 瑶瑶 Lv.60」这类）与上面不同：13px、`w600`、默认前景色，
  不带灰、不带线。**别把它俩混用**：灰字 + 12px 是「分组小标题」，13px w600 是「卡片标题」。
- **表格列头**（`DataTable` 的 `headingTextStyle` 与手写表头的 `dungeon_editor._h`）：
  12px、`w600`、`zc.muted`。
- **弹层标题**（对话框 / 底部菜单）：15px `w600`（`dialogTheme.titleTextStyle`）。

---

## 4. 图标按钮（`zm5IconButton`）

行内动作统一走 `zm5IconButton()`（`ui/widgets/zm5_icon_button.dart`）：

| 规矩 | 说明 |
|---|---|
| **`tooltip` 必填** | 是函数的必填参数 —— 编译期就拦。含义不直观的图标必须给人话说明 |
| **语义图标只有一套**（`Zm5Icons`，`ui/tokens.dart`） | **配置 / 设置 = 齿轮 `Icons.settings_outlined`**；**重命名 = 笔 `Icons.edit_outlined`**。不许各页再挑 `tune` / `drive_file_rename_outline` 这类近义图标（用户 2026-11-09 拍板） |
| **置灰（`onPressed == null`）时 tooltip 写原因** | 例：「未登录 —— 先在「账号」页登录」「最后一个存档不能删除」 |
| `VisualDensity.compact` + `padding: EdgeInsets.zero` + `26×26` 上限 | 统一密度；原来各页写 24 / 26 / 30 / 32 四种上限 |
| 图标 `size` 默认 **17**（行内动作 16~17） | 不用 18 / 20 随手写；输入框内的装饰图标用 15、AppBar 动作位可用 20~22 |
| 禁止裸 `IconButton(` | 已由 UI-5 守住（`zm5_icon_button.dart` 自身除外） |

> 为什么是一个函数而不是一个 widget：调用方拿到的仍是 `IconButton`，
> 测试可以 `tester.widget<IconButton>(...)` 直接断言 `onPressed` / `tooltip`，也不多一层。

---

## 5. 按钮层级与动作顺序

| 层级 | 控件 | 用在哪 |
|---|---|---|
| 主操作 | `Zm5Button.primary` / `Zm5Button.danger` | 对话框的确认、页面的「就它了」按钮（如「一键日常」）；危险操作确认 |
| 次操作 | `Zm5Button.tonal` / `Zm5Button.secondary` / `Zm5Button.ghost` | 轻强调（启用 / 执行）、入口类次操作、取消 / 行内动作 |
| 破坏性次操作 | `Zm5Button.dangerOutline` | 表格格子里的「铲除」这类描边红动作 |
| 行内图标动作 | `IconButton`（经 `zm5IconButton`） | 行末的参数 / 移除 / 同步等 |

- **同一行里动作顺序与位置保持一致**：主操作**靠右**，次要动作在它左边。
  对话框底部固定「取消（`ghost`）→ 确认（`primary`）」。
- 一行的动作**不超过 2 个带文字的按钮**；再多就收成图标按钮 + tooltip。
- 破坏性动作的图标按钮用 `context.zc.danger` 上色（如「移除」「删除」，配合 §1 的确认框）。

### 5.1 按钮只有 `Zm5Button` 一种实现

**唯一实现**：`app/lib/ui/widgets/zm5_button.dart`。六档 `Zm5ButtonKind`：
`primary`（实心种子色 + 白字，确认 / 运行）、`tonal`（淡种子色底 + 种子色字，
启用 / 执行这类轻强调）、`secondary`（透明底 + 细分隔色描边，入口类次操作）、
`ghost`（纯文字、弱化字色，取消 / 行内动作）、`danger`（实心危险色）、
`dangerOutline`（描边危险色，表格里的破坏性小动作）。

统一几何（改风格改控件，不要在调用处覆写）：
**高 30**（`Rows.tabRow`）、圆角 `Radii.field`（8，与输入框 / 下拉框同形）、
字号 `Zm5Text.body`（13）、左右内边距 12、前置图标 15。
实心档是**上浅下深的半透明渐变 + 很淡的同色光晕**（不是纯色块）；
次操作 / 轻强调档用半透明底，背景微微透出弹窗底色。

禁止直接用 M3 默认按钮：`FilledButton` / `TextButton` / `OutlinedButton` 默认
最小高 40、左右内边距 24、胶囊圆角，和本项目「纤细紧凑」的字段摆在一起像两套 UI。
`theme.dart` 也不再定义按钮主题（不留第二个样式入口）。

> 全局替换完成（2026-11-09），`ui_style_test.dart` 的 **UI-12** 守着裸按钮。
> 唯一例外：洗练规则弹窗里的「品质范围」小色块（`rule_dialog.dart`），它是
> **可选品质档**、按品质上色，不是动作按钮 —— 保持原样。

---

## 6. 对话框

- **外壳三段式**（标题 / 说明 / 内容 / 底部按钮）：多字段表单走 `showParamDialog` 的
  `_ParamDialogShell`（`dialogs.dart`）—— 标题区 + 两条分隔线 + **内容区独立滚动**，
  标题与按钮永远留在原位。
- **简单确认 / 单个输入**用 `AlertDialog`（宽度由 `content: SizedBox(width: …)` 控制）：
  确认类走 `confirm()`；标题一句话、正文一句话。
- **弹层标题 / 正文口径**（写在 `dialogTheme` 里，两种外壳共用）：标题 15px `w600`；
  正文 13px。**不要**让 `AlertDialog` 用 M3 默认的 22px 标题 —— 同一个程序里两种弹窗标题
  大小，看起来就是两套 UI。
- **宽度上下限**：参数弹窗 300~380dp（`_kParamDialogMaxWidth/_kParamDialogMinWidth`），
  窄屏按实际可用宽度再收窄（`LayoutBuilder`），**411dp 竖屏不许溢出**。
- **打图类简单弹窗走紧凑形态**（用户 2026-11-09）：有 `DungeonConfigSpec`、无专用编辑器、
  可见参数 ≤3 的任务（藏宝洞 / 镇妖塔 / 噩梦天树王 / 竞技场 / 斗宠 / 活动BOSS）宽度收 300~360、
  单列表单、行高 34→30，标题与按钮栏上下留白各收一档（`showTaskParamDialog(dense: true)`）。
- **打图项编辑器的模式行**：`模式 [下拉] [齿轮] [?] [材料处理]`（用户 2026-11-12）——
  材料处理紧跟在设置 / 提示簇右侧（`Gaps.sm`，略大于齿轮 ↔ 问号的 `Gaps.xs`），
  **不许用 `Spacer` 顶到弹窗最右边**。
- **材料处理弹窗**：`AlertDialog` 显式收窄 `titlePadding/contentPadding/actionsPadding`；
  内容宽 = 三列宽度之和（240），别再额外留 32dp —— 那会变成「换到」列右侧的大块空白。
- **底部按钮栏统一右侧收口**（用户 2026-11-12）：`[后台] [取消] [主按钮]` 挨在一起、
  间距一律 `Gaps.sm`（8dp），不再用 `Spacer` 把「后台」推到最左、和按钮之间空一大片。
  「后台」是 `Zm5SlimToggle`（文案在框里），由外壳的 `footerLeading` 统一画 ——
  药园这类任务也一样，正文里不再复制一枚。
- **问号只给真的需要解释的东西**（`Icons.help_outline`，13px，紧贴 label，`Tooltip` 承载长说明）。
  用户明确反对「为了增加问号而增加」：**模式说明 / 标题本身不需要问号**，
  只有「这个参数到底怎么填」这类才配。**问号必须画在 label 块里面**（与文字同一个
  `Row`），不许在定宽 label 列右侧单独悬着 —— 短标签会在字和问号之间空出一大段
  （用户 2026-11-12）；`TaskParamForm` 的定宽形态仍占 `labelWidth + 28`，保证行与行右侧对齐。
- **一行说一件事：时光能量兑换**（用户 2026-11-12「紧凑两件套」）：
  `时光能量兑换次数 ? [次数框] [换满]`。填几 = 免费次数跑完后再换几次，`0` = 不换
  （含义只写在问号里，不铺一行小字）；「换满」是 `Zm5SlimToggle`，开时次数框置灰、
  不可点；两件之间只隔 `Gaps.sm`。实现是共用的 `EnergyExchangeFields` / `EnergyExchangeRow`
  （`ui/widgets/energy_exchange.dart`），任务弹窗与刷图项设置弹窗同一份。
  兑换行的「换满」没有自己的参数行（`visibleWhen: (_) => false`），值由开关写进兄弟键
  `exchangeFull`；参数弹窗保存时**用户改过的隐藏键也要存**。
- 破坏性确认框的确认键用 `zc.danger` 底 + `Zm5Ink.onDark` 字（`confirm(danger: true)`，默认开）。

---

## 7. 列表 / 行 / 空状态 / 小标签

- **空状态一律 `EmptyState`**（`ui/widgets/empty_state.dart`）：居中，上图标（默认
  `inbox_outlined`，搜索无结果用 `search_off`）、下灰字说明，可选一个动作按钮。
  **禁止**各页自写 `Center(child: Text('…'))`（已由 UI-6 守住）。
- **行高口径**（`Rows`，`tokens.dart`）：
  - 标签行 / 档位行 / **搜索入口所在行** = `Rows.tabRow`（30 = `Tab` 28 + 2px 指示条）；
    `Tab` 本体高度**必须**写 `Rows.tab`（禁止 `Tab(height: 34)` 这种裸数字，已由 UI-8 守住）；
  - `Tab` 本体 = `Rows.tab`（28）；
  - 可折叠区标题 = `Rows.collapseHeader`（36）；
  - 列表行本身的高度是「这一行自己的几何」（30 / 32 / 36 等），就地写并注释即可 —— 别去凑 token。
- **小标签 / 徽章**：
  - 中性或语义色小标签 → `Zm5Tag(text, color: …)`（圆角 `Radii.chip` = 4、10.5px、内边距 6×1、底色 14%）；
  - 状态徽章 → `StatusBadge`（同尺寸口径 + 一条同色描边，用在「现在是什么状态」）；
  - 带图标的状态片（如日常页的「可执行 / 不可执行」）自己排版，但口径是**药丸**
    （`Radii.pill`）+ 11px 字 + `zc.*` 淡底（12~14%）。
  - 状态片 / 关卡状态列**固定单行**（`maxLines: 1` + 省略号），长原因进 `Tooltip`。
    **禁止**让状态文字换行把整行撑高（用户 2026-10-19：一行原因把任务行顶成三四行）。
  - **方案步骤的配置摘要 chip**（`DailyStepRow` 那一颗）：全默认写 `默认`；数字 / 开关只写改过的，
    选项始终写模式名；高级项不展开，只标 `高级`；**最多 3 个短 token**，超出用 `+N`。
    有参数时**点 chip = 打开参数配置**（与行尾齿轮同动作），单行省略，不撑高 36dp 的行。
- **刷图项关卡表的名字列按内容实测**：宽度 = 这一项最长关卡名的实测宽 + 12，
  夹在 148~300dp（用内嵌字体量）；弹窗宽跟着变，再长的名字才用省略号 + 悬停看全名。
  不要再写死一个数值 —— 总会有刚好更长的那一关被截断（用户 2026-11-12「九宫玄塔」）。
- **次数参数一律叫「次数」**：打图 / 活动任务不再有「刷图次数」「挑战轮数」等叫法
  （用户 2026-11-12 统一文案）。
- 列表密度：`ListTile(dense: true)` + `visualDensity: VisualDensity.compact`（主题已给默认值）。
  副标题一律 `context.zc.muted`。

---

## 8. 设计令牌（不许写死）

- **尺寸 / 间距**：`Gaps.xs|sm|md|lg|xl`（4/8/12/16/24）、`Radii.card|field|dialog|pill|chip`、`Rows.*`。
  `EdgeInsets` / `SizedBox` 的裸数字**优先换 token**；明显是「这个控件自己的几何」
  （图标 16、行高 30、面板宽 170）就地写，**别硬凑**成 token。
- **字号**：走 `Zm5Text.body|bodySm|caption|captionSm|micro`（13 / 12.5 / 12 / 11.5 / 11，`tokens.dart`）。
  只收这 5 个高频值；一次性 / 低频的字面量（10.5 / 13.5 / 14 / 15…）就地写，**别硬凑**
  （已由 UI-10 守住这 5 档）。
- **颜色**：
  - 语义色 → `context.zc.ok|fail|warn|info|danger|muted`（明暗两套，`tokens.dart` 里维护）；
  - 背景 / 边框 / 文字 → `Theme.of(context).colorScheme.*` / `dividerColor` / `appBarTheme`；
  - 极值色（固定深色底上的白字、浮层阴影）→ `Zm5Ink.onDark` / `Zm5Ink.shadow`；
  - **禁止 `Colors.<具名色>`**（白名单只有 `Colors.transparent`）**与 `Color(0x…)` 数字写法**
    （白名单只有 `tokens.dart` / `theme.dart` 两个定义处；两者都由 UI-3 守住）。
    为什么：具名色不跟随明暗主题 —— 深色底上用 `Colors.black54` 直接看不见；数字写法形同绕过色板，
    等于把「颜色只有一处来源」的约束留个侧门。
- 新加语义色：先加进 `Zm5Colors`（明暗各一套），不要在调用处 `withValues` 造色号。

---

## 9. 窄屏 / 宽屏

- **断点按宽度分档，绝不按竖屏 / 横屏**（Material 3 窗口尺寸档）。纯函数在
  `ui/window_size.dart`（用例 `app/test/ui/window_size_test.dart`）：

  ```dart
  windowSizeClassOf(w)  // compact<600 / medium 600~840 / expanded 840~1200 / large≥1200
  useNavRail(w)         // compact+medium → 底部导航；expanded+large → 左侧 rail
  useTwoPane(w)         // ≥840 → 列表+详情并排
  ```

  Flutter 官方明确劝阻按方向分档（`MediaQuery.orientationOf` / `OrientationBuilder`
  切布局）：方向不反映 App 实得的窗口空间。按宽度分档的附带好处是横竖屏旋转自动各得其所。
- **窄屏放不下时，官方给的是两种规范，不是一种**：

  | 规范 | 窄屏行为 | 组件 | 用在哪 |
  |---|---|---|---|
  | list-detail | 详情推入导航，一次只显示一个 | `AdaptiveSplit` | 账号页、批量页 |
  | supporting pane | 支撑面板重排到内容下方，不丢弃 | `AdaptiveStack` | 日常页（左栏与右栏要同时可见，做成主从反而难用） |

  两个组件都是**受控组件**（页面传 `showDetail` / `onBack`，复用各页原有选中态），不引入 InheritedWidget。
- **411 × 914 dp（手机竖屏，1080×2400 @ 420dpi）下不许溢出**，判据与用例见 `app/test/ui/narrow_layout_test.dart`
  （`tester.takeException()` 不许有 `RenderFlex overflowed`）。
- 宽屏用两栏（`AdaptiveSplit` / `AdaptiveStack`），窄屏用「一次一个 + 返回顶栏」或上下堆叠。
- 拿不准就**横向可滚动**（如日志工具条 `log_view.dart`）而不是删控件 —— 功能不许因为屏幕窄而消失。
- 多级 Tab（日常页右栏）在手机上支持**内容区左右滑**：按「一级分组 × 二级」摊平后的顺序
  前后走一格（副本里 普通 → 精英 → … → 其他 → 下一个分组）。阈值：位移 ≥48dp 或速度 ≥250dp/s；
  只包内容区，不与内部横向滚动条 / 竖向列表抢手势。
- 安卓细节（edge-to-edge 下列表 `padding` 会重复补、存档表 `<600dp` 改卡片、弹窗单列等）
  已落地，记录归档在 [`archive/ANDROID-UI.md`](archive/ANDROID-UI.md)。

---

## 10. 可测性：Key 命名约定

交互控件要有稳定的 `Key`，测试才能钉住形态（不靠坐标、不靠文案）。
约定：`ValueKey<String>('<区域>-<控件>[-<子件>]')`，kebab-case：

| 形态 | 例子 |
|---|---|
| 搜索 | `daily-search` / `daily-search-toggle` / `daily-search-clear`；`bag-search*`；`dungeon-search*` |
| 所在行（高度钉死的那一行） | `daily-tab-head`、`dungeon-table-head` |
| 折叠区 | `advanced-toggle` / `advanced-body`、`settings-advanced-toggle` |
| 行内动作 | `bag-sync-warehouse` / `bag-sync-bag`、`account-second-pwd-<id>` |
| 搜索结果项 / 表项 | `daily-hit-<taskType>`、`bag-item-<key>`、`bag-menu-<action>` |
| 档位翻页 | `dungeon-tier-left` / `dungeon-tier-right` |

搜索入口的三个 key 由 `SearchEntry` 按 `keyPrefix` 自动生成 —— 调用方只需给前缀。

---

## 11. 规则 ↔ 可执行约束对照表

`app/test/arch/ui_style_test.dart`（扫 `lib/ui/**` 源码文本，不依赖 analyzer），
**文档条目 ↔ 测试一一对应**：

| 文档条目 | 测试 | 守的是什么 |
|---|---|---|
| §1.1 瞬态反馈只用顶部轻提示 | **UI-1** | `ui/` 下不得出现 `showSnackBar` / `SnackBar(` |
| §1.2 轻提示只有一处出处 | **UI-2** | `toast.dart` 之外不得 `OverlayEntry(` |
| §8 颜色走令牌 | **UI-3** | `ui/` 下禁止 `Colors.<具名色>`（白名单 `Colors.transparent`）与 `Color(0x…)`（白名单 `tokens.dart` / `theme.dart`） |
| §2 搜索入口只有一个实现 | **UI-4** | `hintText: '搜索…'` 只准出现在 `search_entry.dart` |
| §4 行内图标按钮统一 | **UI-5** | `ui/` 下除 `zm5_icon_button.dart` 外不得出现裸 `IconButton(` |
| §7 空状态只有一个实现 | **UI-6** | `ui/` 下不得出现直接包 `Text` 的 `Center`（`empty_state.dart` 除外） |
| §3 折叠区标题只有一个实现 | **UI-7** | `'收起' : '展开'` 这段三元只准出现在 `section_header.dart` |
| §7 标签行高统一 | **UI-8** | 禁止 `Tab(height: <数字>)` —— 必须走 `Rows.tab` |
| §12 紧凑密度 | **UI-9** | `ui/` 下不得硬编码 `width: ≥430`（过宽弹窗 / 控件；避让文件除外） |
| §8 字号走令牌 | **UI-10** | `ui/` 下禁止 `fontSize:` 硬编码 11 / 11.5 / 12 / 12.5 / 13（白名单 `tokens.dart`） |
| §13 详情弹层表格只有一个实现 | **UI-11** | `ui/` 下除 `task_detail_popup.dart` 外不得引用 `DetailTable` 自行渲染表格（§0.1 / §0.2） |
| §5.1 按钮只有一个实现 | **UI-12** | `ui/` 下禁止裸 `FilledButton` / `TextButton` / `OutlinedButton`（白名单 `zm5_button.dart` + 品质档小色块） |
| §14 开关只有一个实现 | **UI-13** | `ui/` 下禁止裸 `Switch` / `SwitchListTile`（白名单 `zm5_switch.dart`） |
| §15 下拉框只有一个实现 | **UI-14** | `ui/` 下禁止原生 `DropdownButton` 系列（白名单 `zm5_dropdown.dart`） |
| §17 多选框只有一个实现 | **UI-15** | `ui/` 下禁止裸 `Checkbox(`（白名单 `zm5_checkbox.dart`） |

行为级（不只形态）的补充：`app/test/ui/widgets/search_entry_test.dart` 钉住搜索入口的
「展开不顶高、叉号常驻、点叉清空并收起、失焦无词收起」。

**加新控件时的清单**：① 先在这里（本文）加一条规矩；② 在 `ui_style_test.dart` 加一条对应的断言；
③ 再写实现。文档没写、测试没守的「风格」不算约束。

---

## 12. 紧凑密度

桌面整屏 1200+ dp，确认 / 选择类弹窗、输入框**别拉到半屏宽** —— 左右一大片空白
像没做完；label 和它的输入框之间也别留突兀的大缝。密度常数一律走 token，不就地拍脑袋。

| 规矩 | 取值 / 为什么 |
|---|---|
| 对话框内容（`AlertDialog` 的 `content`）宽度上限 = `Density.dialogContentMaxWidth`（420 dp） | 500+ 的确认框在 1200 宽屏上左右全是空白；**复杂编辑面**（刷图编辑器整块工作台）不受此限，它是工作台不是弹窗 |
| 输入框密度来自主题，**不要逐个覆写放松** | `theme.dart` 已给 `inputDecorationTheme.isDense: true` + 7px 纵向 `contentPadding`，全局 `visualDensity: -2/-2`。表单字段照主题即可，别再加 `contentPadding` 把框顶高 |
| label 与输入框 / 字段之间走统一间距 | 字段纵向间距用 `Gaps`（8/12）；别在 label 和它的框之间塞 `SizedBox(height: 24+)` 这种突兀大缝 |
| 密度 / 宽度数值一律走 token | 弹窗宽、密度常数收在 `tokens.dart`（`Density` / `Gaps` / `Rows`），不就地写魔数 |
| **滚动容器必须显式写 `padding`** | 安卓 edge-to-edge 下，`ListView` / `GridView` 不写 `padding` 会**自动**补一遍 `MediaQuery.padding`（状态栏 + 手势条），表现为表头下面一大块空白。页面与弹窗里的列表一律显式 `EdgeInsets.zero`（或确实需要的留白），不要留 `null` |
| 手机（<600dp）任务表单**单列** | 固定两列时每格只有 ~165dp，label 会被压成一两个字、输入框挤在一起。`TaskParamForm` 按 `MediaQuery` 宽度切单列；道具消耗改两行（道具 / 使用关卡 / 删除 + 四个数字） |

> **可执行守住的只有「硬编码过宽宽度」这一条（UI-9）**：`ui/` 下不得硬编码
> `width: ≥430`。「label 与输入框间距」「大面积空白」要看截图才能判，**不写成文本扫描断言**
> （避免误报红灯）——评审 / 手测按本节口径过一遍即可。

---

## 13. 详情弹层表格

**唯一实现**：日常任务 ⓘ 详情弹层里的表格**只**在
`app/lib/ui/widgets/daily/task_detail_popup.dart` 渲染（数据模型 `DetailTable` 在
`tasks/daily_task.dart`，经 `tasks/task.dart` 导出）；别处**禁止**复制第二份表格渲染
（§0.1 / §0.2）。由 `ui_style_test.dart` 的 **UI-11** 守：`ui/` 下除该文件外不得引用
`DetailTable` 自行渲染 —— 表格形态因此只有一处、不会漂移。

| 形态 | 必须 |
|---|---|
| 列 | 等宽（`Expanded`），列数 = 表头列数与最长数据行的较大者；短行缺的格留空补位 |
| 网格 | **无竖线、无网格**；仅表头下一条 `Theme.dividerColor` 细线 |
| 表头 | `columns` 为空 = 无表头；非空时 12px（`Zm5Text.caption`）、`w600`、`zc.muted` |
| 单元格 | 11.5px（`Zm5Text.captionSm`）；行标签 = 每行第一格，不另设字段 |
| 上色 | 按 `tones`（与 `rows` 同形、可选）逐格取 `DetailTone`，缺省 `plain` |
| 宽度 | 「列数 × 每列最小宽度」计入 `_detailWidth` 实测，夹到 [`_kDetailMinWidth`, `Density.dialogContentMaxWidth`] 且不超过屏宽；7 列宽表在 411dp 窄屏不溢出 |
| 超高 | 继续走弹层现有的 `SingleChildScrollView` / `_kDetailScrollMaxHeight`，**不另起滚动容器** |

> 为什么宽度也要跟着表格算：弹层是「按内容实测自适应」的，表格列数多时若仍只按
> `rows` 量宽，宽屏上弹层会被压到下限、把列挤扁；列数纳入实测后，宽屏撑到令牌上限、
> 窄屏按屏宽收窄，配合 `Expanded` 等宽保证不溢出。

---

## 14. 开关

**唯一实现**：`app/lib/ui/widgets/zm5_switch.dart`。

- `Zm5Switch`：内部仍是 Flutter `Switch`（点击 / 键盘 / 语义 / 测试不变），
  用 `FittedBox` 缩到 **42×26**；轨道半透明（开 = 种子色 85%、关 = 前景色 10%）、
  细描边、开时白色拇指 —— 不用原生 52×32 的大轨道。
- `Zm5SwitchTile`：替代 `SwitchListTile`，`ListTile(dense: true)` + `Zm5Switch`，
  整行可点；`title` / `subtitle` / `contentPadding` 由调用方给。
- `Zm5SlimToggle`：**字在框里**的细边框小方块（高 24、圆角 `Radii.chip` = 4、
  选中 = 强调色边框 + 淡底），用于两类地方：
  - **独立动作 / 表格列**（扫荡 / 隐藏关 / 换满 / 后台…）：没有 label 行，开关自己说清；
  - **`TaskParam.toggleOnly`** 的布尔参数（挑战噩梦 / 速通 / 不强化饰品 / 高换低…）：
    **只画这一枚**，左边不再重复一列同名 label。
  - 文字一律 `Center(widthFactor: 1, heightFactor: 1)` 垂直居中、框宽贴着字
    （用户 2026-11-12：之前在框里偏上、且被拉成整条宽按钮）。
- **开关只有两种形态（一个意思只说一遍）**：表单里**带 label 的行** → 标准 `Zm5Switch`
  （放行尾）；开关自身文案已经说清 → `Zm5SlimToggle`。不要把长 label 和
  `shortLabel` 里的开关并排 —— 那是同一句话写两遍（用户 2026-11-12）。
- Key 一律传给 `switchKey:`（挂在内部 `Switch` 上，测试按 Key 取 `Switch` 才能拿到值）；
  外层 `Zm5Switch` 不再挂同一个 Key。
- 例外：刷图表格里的「精英 / 扫荡 / 隐藏关」是**带文字的细边框小方块**（`Zm5SlimToggle`），
  42 宽的开关塞不进那几列，保留为表格专用的标签开关。

由 **UI-13** 守：`ui/` 下除 `zm5_switch.dart` 外不得出现裸 `Switch` / `SwitchListTile`。

---

## 15. 下拉框

**唯一实现**：`app/lib/ui/widgets/zm5_dropdown.dart`。

- 普通下拉 → `Zm5Select<T>`（`PopupMenuButton` 自绘：菜单行高 34、圆角、可选勾、禁用项）；
- 表单 / 带 label → `Zm5SelectFormField<T>`（`InputDecorator` + `Zm5Select`，
  `expand: true` 吃满可用宽度）；
- 选项分组用 `Zm5Option(..., group: '组名')`（同一组只画一次小标题），
  不要往菜单里塞假 value 的禁用项；
- 选项禁用把原因拼进 label（`enabled: false`），不要只给一个灰项；
- **菜单宽度量文案时必须用内嵌字体**：`zm5MenuWidth` 要传
  `fontFamily: kAppFontFamily, fontFamilyFallback: kCjkFontFallback`。少了这两个参数会按
  更窄的默认字体量，短名字看着够、长名字（如九宫玄塔）一到底就被省略号截掉
  （用户 2026-11-12「通到底显示不全」）；
- 原生 `DropdownButton` / `DropdownButtonFormField` / `DropdownMenuItem` 一律不用
  （本版 Flutter 强制菜单行高 ≥48，和紧凑行不搭）。

由 **UI-14** 守：`ui/` 下除 `zm5_dropdown.dart` 外不得出现原生下拉框。

---

## 16. 字体

**唯一实现**：内嵌 `app/assets/fonts/NotoSansSC-VF.ttf`（Noto Sans SC / 思源黑体，
可变字重 100~900，OFL 许可见同目录 `OFL.txt`），族名 `Zm5Sans`。

- `ThemeData.fontFamily = kAppFontFamily`，所有平台**不再使用系统中文**：
  Windows / Android / macOS 的字形与字重完全一致，也不会再出现系统逐字回退
  导致「材料处理」的「处」比其它字粗。
- 组件主题（AppBar / Tab / Dialog / 菜单 / Tooltip…）里的 `TextStyle` 会**替换**
  默认文字样式，必须用 `_font(...)` 包一层（挂 `kAppFontFamily` + 回退链 +
  `fontWeight` 兜底 400）；新增组件文字样式照此办理。
- 自定义 `ButtonStyle.textStyle` 必须从 `textTheme.labelLarge` 派生，不要 new 裸
  `TextStyle`（会丢字体与回退链）。
- 回退链 `kCjkFontFallback` 只用于内嵌字体缺字（生僻字 / emoji），不决定主字形。
- **字重口径**：正文 / 普通按钮 `w400`，主按钮 / 标题 / 区块标题 `w500`；
  不要再用 `w600`（用户 2026-11-09：整体偏粗，降一档）。

由 `app/test/ui/theme_font_test.dart` 守：字体文件存在、主题与 `Zm5Button`
都使用 `kAppFontFamily`，且普通按钮为 `w400`。

---

## 17. 多选框

**唯一实现**：`app/lib/ui/widgets/zm5_checkbox.dart`。

- `Zm5Checkbox`：内部仍是 Flutter `Checkbox`（点击 / 键盘 / 语义 / 测试不变），
  统一 `visualDensity: compact` + `shrinkWrap` 点击区、**圆角 4**（`Radii.chip`）、
  细描边（`dividerColor`）、选中 = 种子色 85% 填充 + 白勾 —— 不再各调用点自己写
  `visualDensity` / `materialTapTargetSize`。
- `Zm5CheckRow`：**整行可点**的勾选行（左框右字，行高 28，与 `Zm5Switch` 行同密度），
  用于宝石类型 / 精英接取清单这类「一列勾选」；`enabled: false` = 整行置灰不可点。
- Key 一律传给 `checkboxKey:`（挂在内部 `Checkbox` 上；测试按 Key 取 `Checkbox`
  才能拿到值 / `onChanged`）。
- 三态（`tristate: true`）照原生语义：`null` = 部分选中（批量方案勾选在用）。

由 **UI-15** 守：`ui/` 下除 `zm5_checkbox.dart` 外不得出现裸 `Checkbox(`。
