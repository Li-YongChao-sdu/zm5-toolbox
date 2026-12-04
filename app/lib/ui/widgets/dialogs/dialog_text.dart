/// 登录 / 探测失败 → 弹窗用的（标题, 说明）。人话优先；
/// 原始异常（可能含二进制/英文报错）只该出现在日志里，不进 UI。
({String title, String body}) friendlyAuthError(Object e) {
  final raw = '$e';
  final clean = sanitizeForUi(raw);
  String hint(String extra) =>
      '$extra\n\n详情：设置 → 打开数据目录 → logs\\zm5.log';

  if (raw.contains('登录未完成') || raw.contains('登录超时')) {
    return (title: '登录没有完成', body: hint(clean));
  }
  if (raw.contains('请稍后再试')) {
    return (
      title: '4399 登录被限流',
      body: hint('服务端临时拒绝了这次登录。稍等几秒重点一次「登录」，多试几次通常能过。'),
    );
  }
  if (raw.contains('验证码')) {
    return (
      title: '需要验证码',
      body: hint('这个账号登录时 4399 要验证码：程序已经自动试过识别，'
          '这次没通过。请再点一次「登录」；如果还是不行，按弹出的窗口/输入框手动输入。'),
    );
  }
  if (raw.contains('登录入口') || raw.contains('网络波动')) {
    return (
      title: '4399 网络波动',
      body: hint('这次连不上 4399 的登录入口，不是密码或区服问题。'
          '等几秒再点一次「登录」；如果一直这样，检查网络 / 代理 / VPN。'),
    );
  }
  if (raw.contains('密码错误') || raw.contains('账号不存在')) {
    return (title: '账号或密码不对', body: hint(clean));
  }
  if (raw.contains('auth error')) {
    return (
      title: '登录态无效（auth error）',
      body: hint('4399 登录态没建立起来，通常是上一步被限流 / 风控。'),
    );
  }
  if (raw.contains('获取 uid 失败')) {
    return (title: '查不到这个账号', body: hint(clean));
  }
  if (raw.contains('HTTP')) {
    return (title: '4399 服务端返回异常', body: hint(clean));
  }
  if (raw.contains('服务器维护中')) {
    return (
      title: '服务器维护中',
      body: hint('4399 正在维护服务器（官方维护窗口是早上 7:00~7:30）。'
          '等 10 分钟后刷新重试即可，和你的网络、密码无关。'),
    );
  }
  if (raw.contains('区服服务器')) {
    return (
      title: '区服服务器连不上',
      body: hint('这个角色所在的那台区服服务器没开门（服务器侧问题），'
          '不是你的网络或密码，其它账号不受影响。\n'
          '先用官方客户端确认是否同样登不上；能登上说明是临时故障，稍后再试即可。'),
    );
  }
  if (raw.contains('SocketException') ||
      raw.contains('TimeoutException') ||
      raw.contains('HandshakeException') ||
      raw.contains('Connection closed') ||
      raw.contains('Failed host lookup') ||
      raw.contains('Network is unreachable')) {
    return (
      title: '网络不通',
      body: hint('连不上 4399，检查网络 / 代理后重试。\n$clean'),
    );
  }
  return (title: '测试失败', body: hint(clean));
}

/// 弹窗里绝不出现乱码：剥掉控制字符与解码替换符（U+FFFD）。
String sanitizeForUi(String s) => s
    .replaceAll(RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F]'), '')
    .replaceAll('\uFFFD', '·');
