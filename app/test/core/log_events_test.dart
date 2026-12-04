import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/log_events.dart';
import 'package:zm5/core/logger.dart';

/// 用户可见日志的**统一句式 + 净化**（规则见 `docs/STYLE.md` §9；用户 2026-10-20）。
void main() {
  group('userText：剥内部说法，只留人话', () {
    test('裸路由名（含 `被拒：` 后缀）→ 去掉', () {
      expect(
        userText('GM切磋：scene.copyHandler.canEnterCopy 被拒：活动已经结束'),
        'GM切磋：活动已经结束',
      );
      expect(
        userText('刷图第 1/1 轮失败：scene.copyHandler.finishSingleCopy 被拒：已中止：道具背包空间不足'),
        '刷图第 1/1 轮失败：已中止：道具背包空间不足',
      );
      // `route → err` 形态（失败项的公共写法）。
      expect(userText('scene.x.y → 次数已用完'), '次数已用完');
    });

    test('传输层异常 → 一句人话（不摊 IP / 端口 / errno）', () {
      expect(
        userText('刷图失败：ConnectionClosed: SocketException: 信号灯超时时间已到 '
            '(OS Error: 信号灯超时时间已到, errno = 121), '
            'address = g7-zm5.4399zmxy.com, port = 14338'),
        '刷图失败：网络连接超时',
      );
      expect(
        userText('test 登录失败：SocketException: Connection timed out, '
            'host: 82.157.236.253, port: 3010 (OS Error: Connection timed out, '
            'errno = 10060)'),
        'test 登录失败：网络连接超时',
      );
      expect(
        userText('test2 登录失败：HandshakeException: Handshake error in client (OS Error:'),
        'test2 登录失败：网络连接中断',
      );
    });

    test('正常文案原样返回', () {
      const s = '✅ 妖王招募 · 免费招募 1 次：牛魔王碎片×1（172ms）';
      expect(userText(s), s);
    });
  });

  group('stripTitle：结束行不重复任务名', () {
    test('前缀就是任务名 → 去掉', () {
      expect(stripTitle('刷图', '刷图 1/1 轮'), '1/1 轮');
      expect(stripTitle('挑战魔龙', '挑战魔龙 失败：活动已经结束'), '失败：活动已经结束');
      expect(stripTitle('快速养成·挑战', '快速养成·挑战 1/1 轮'), '1/1 轮');
    });

    test('不是同名前缀 → 不动（别误删）', () {
      expect(stripTitle('福禄寿—寿星', '福禄寿 1/1 轮'), '福禄寿 1/1 轮');
      expect(stripTitle('刷图', '1/1 轮'), '1/1 轮');
    });
  });

  group('层级前缀 layerPrefix（单任务 / 账号方案级 / 总方案级）', () {
    test('三种层级的形状', () {
      expect(layerPrefix(), '', reason: '单任务：不加前缀');
      expect(layerPrefix(step: 3, total: 7), '[3/7] ');
      expect(layerPrefix(account: 'test', step: 3, total: 7), '账号[test] [3/7] ');
      expect(layerPrefix(account: 'test'), '账号[test] ');
      expect(layerPrefix(step: 1, total: 0), '', reason: '总数非法 → 不拼步骤号');
    });
  });

  group('登录 / 启动摘要（一次事件一行）', () {
    test('免密成功：方式/角色/存档/耗时', () {
      expect(
        loginDoneLine(
          label: '测试-白龙号',
          ok: true,
          method: '免密',
          role: '羊肉串aaaaaa',
          slots: 1,
          ms: 1234,
        ),
        '测试-白龙号：登录成功 · 方式=免密 · 角色=羊肉串aaaaaa · 1 个存档 · 1.2s',
      );
    });

    test('验证码成功：原文 + 自动 + 第几张', () {
      expect(
        loginDoneLine(
          label: '3905945250',
          ok: true,
          method: '隐身',
          captchaCode: '776c',
          captchaAttempts: 1,
          role: '羊肉串aaaaaa',
          slots: 1,
          ms: 3400,
        ),
        '3905945250：登录成功 · 方式=隐身 · 验证码=776c（自动，第1张） · '
        '角色=羊肉串aaaaaa · 1 个存档 · 3.4s',
      );
    });

    test('验证码失败：人工 + 未通过', () {
      expect(
        loginDoneLine(
          label: '测试-莎莎号',
          ok: false,
          method: '窗口',
          captchaCode: 'abcd',
          captchaAuto: false,
          captchaAttempts: 2,
          ms: 8000,
          error: '验证码错误',
        ),
        '测试-莎莎号：登录失败 · 方式=窗口 · 验证码=abcd（手动，第2张，未通过） · '
        '验证码错误 · 8.0s',
      );
    });

    test('没遇到验证码就不写验证码字段', () {
      final s = loginDoneLine(
        label: 'x',
        ok: true,
        method: 'HTTP',
        ms: 900,
      );
      expect(s.contains('验证码'), isFalse);
    });

    test('启动摘要：不带配置版本（版本要联网确认，不能拖住启动行）', () {
      expect(
        startupDoneLine(accounts: 4, ms: 568),
        '启动完成 · 4 个账号 · 568ms',
      );
      expect(
        startupDoneLine(accounts: 0, ms: 1500),
        '启动完成 · 0 个账号 · 1.5s',
      );
    });

    test('配置版本：已是最新 / 刚更新 / 检查失败', () {
      expect(configLine(version: 'V47.8'), '配置 V47.8（已是最新）');
      expect(
        configLine(version: 'V47.8', from: 'V47.5'),
        '配置 V47.5 → V47.8（已更新）',
      );
      expect(
        configLine(version: 'V47.5', from: 'V47.5'),
        '配置 V47.5（已是最新）',
        reason: '版本没变不算更新',
      );
      expect(
        configLine(version: 'V47.5', failed: true),
        '配置 V47.5（检查更新失败，用本地表）',
      );
    });
  });

  group('句式模板（**标记后置**：✅❌⏭⚠▶■ 在行尾）', () {
    test('层框 / 跳过 / 结束 / 全局起止 / 告警', () {
      expect(planStartLine('', '日常', 7), '开始日常：7 个任务 ▶');
      expect(planStartLine('账号[test] ', '日常', 7), '账号[test] 开始日常：7 个任务 ▶');
      expect(planDoneLine('', '日常', '成功 7 / 失败 0 · 用时 2m'),
          '日常结束：成功 7 / 失败 0 · 用时 2m ■');
      expect(runStartLine(3), '开始一键日常：3 个账号存档 ▶');
      expect(runDoneLine(3, 2, 1), '一键日常结束：3 个目标，2 个成功、1 个有失败 ■');
      expect(runDoneLine(3, 2, 1, failedLabels: const ['test1']),
          '一键日常结束：3 个目标，2 个成功、1 个有失败（失败：test1） ■');
      expect(taskSkipLine('[3/7] ', '黑市', '已完成'), '[3/7] 黑市 跳过：已完成 ⏭');
      expect(alertLine('背包已满'), '背包已满 ⚠');
    });

    test('任务结束行：前缀在最前、标记在最后、结果里不重复名称', () {
      expect(
        taskDoneLine('[2/7] ', '刷图', '刷图 10/10 轮 · 领 2026 件（98139ms）', ok: true),
        '[2/7] 刷图 · 10/10 轮 · 领 2026 件（98139ms） ✅',
      );
      expect(
        taskDoneLine('', '挑战魔龙', '挑战魔龙 失败：活动已经结束（144ms）', ok: false),
        '挑战魔龙 · 失败：活动已经结束（144ms） ❌',
      );
    });
  });

  group('Logger 落库处统一净化：info/warn 净化、debug 原样', () {
    test('info 行净化，debug 保留原始串（内部排查要它）', () async {
      final log = Logger()..minLevel = LogLevel.debug;
      log.info('task', 'scene.copyHandler.canEnterCopy 被拒：活动已经结束');
      log.debug('gate', 'scene.copyHandler.canEnterCopy → code=200 170ms');
      await pumpEventQueue();
      final lines = log.recent().map((r) => r.message).toList();
      expect(lines.first, '活动已经结束', reason: 'info 是用户可见行 → 剥掉裸路由名');
      expect(lines.last, contains('scene.copyHandler.canEnterCopy'),
          reason: 'debug 是内部排查用的原始事实 → 不净化');
      await log.close();
    });
  });
}
