# 机制 · 社交

> 自 `GAME-REF.md` §6 迁出（2026-10-16）。

**师徒学艺**（`modules/teacherStudent`）：档位 = **客户端按师值确定性挑**
（`myTeacherLikingAll` = 各师傅 `liking` 之和；`TeacherLearn` 表按 id 升序取第一个 `likingAll >= 师值` 的行）；
body = `getBuffer {type: 0, id}`（0=免费/1=点券）；**客户端无随机**（`probability` 只被战斗/AI 用），
随机的是**服务端发的 buff**；仅当 `helpVo.remainLearnFreeNum > 0 && myTeacherGiveLesson` 才可点。
其中 `helpVo` = **`Teacher` 配置表行 1**，`remainLearnFreeNum = Teacher.learnNum_free −
everyDaySetting.personFreeLearnNum`（`TeacherVo.as:63`）—— 上限在配置、已用在存档，**进档即得，不现拉**；
`myTeacherLikingAll` 要**完整** `getApprenticeshipData`（进档的 `getApprenticeshipSimpleData` 只有 `my`/`master` 计数，给不了师值）。

## 4399 论坛群组签到（网页活动，不在游戏客户端里）

「上古天帝篇」群组（`tagid=83193`）的每日签到。走 4399 网页登录态（Cookie），
表单为 `application/x-www-form-urlencoded`：

| 动作 | 请求 | body |
|---|---|---|
| **查状态** | `POST https://my.4399.com/forums/grade-signIn` | `sign=0&tagid=83193&_AJAX_=1` |
| 签到 | `POST https://my.4399.com/forums/grade-signIn` | `sign=1&tagid=83193&_AJAX_=1` |
| 加入群组（未加入才需要） | `POST https://my.4399.com/forums/operate-joinMtag` | `tagid=83193&_AJAX_=1` |

- **官方读法就是 POST `sign=0`**：官方 `sign.js`（`s1.img4399.com/resource/?file=…sign.js`
  合并包）的 `window.forumsSign(tagid, doSign)`
  走 `ajax.post('/forums/grade-signIn', {sign: doSign ? 1 : 0, tagid, _AJAX_: 1})` ——
  打开签到日历是 `forumsSign(tagid, false)`，即 `sign=0`。
- **`GET grade-signIn?tagid=...&_AJAX_=1` 不能用来读状态**：实测（2026-10-20 晚，三个账号，
  其中一个 5 分钟前刚签到）GET 一律回 `code=100` + **全零状态**（`totalDays=0`、
  `continueDay=0`、日历今天格恒 `t_unsign`），跟真实签没签无关；同一时刻换 POST `sign=0`
  立刻读到真实值（`totalDays=6`、`continueDay=2`、今天格 `t_signed`）。
  加时间戳绕缓存也没用 —— 不是缓存问题，是这条 GET 本来就不返回真实状态。
- **`sign=0` 的 POST 不会签到**：连续读两次，`totalDays / continueDay / 今天格` 都不变
  （2026-10-20 晚实测）。只有 `sign=1` 才写服务端状态。
- **判重看日历，不看 `isSigned`**：`result.isSigned` 在已签后**仍然是 `false`**；
  要看 `result.calendarHtml` 今天那格的 class —— `t_today t_signed` = 已签，
  `t_today t_unsign` = 未签。
- **未加入群组时服务端静默忽略签到**：`sign=1` 仍回 `code=100`，但 `totalDays/continueDay=0`、
  今天格仍 `t_unsign`；必须 `operate-joinMtag` 成功后再签一次。
- **网页端「签完刷新还显示签到按钮、再刷一次才变」**：签到状态是服务端直接渲染进
  群组页 HTML 的（页面响应 `Cache-Control: no-cache, private, max-age=0`），该现象属 4399 页面
  自己的短缓存 / 状态落库延迟（未进一步定案），与本助手的读状态接口无关；
  助手不要靠「多刷几次」去等它。

本项目用法：任务玩法在 `app/lib/tasks/forum_signin.dart`；进日常页 / 账号页的只读刷新在
`app/lib/services/forum_signin_service.dart`（行为差异登记见 [DEVIATIONS.md](../DEVIATIONS.md) #9）。
