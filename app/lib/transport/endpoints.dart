/// 正式服端点与 SNI 规则。
///
/// 数据来源：`swf/decompiled` 里 `zm5.as:155`（8 台负载均衡，共享同一份存档）。
/// **这里只放正式服；测试服（42.62.87.236）已按 DEV.md §10 全部移除。**
library;

import 'dart:math';

/// gate 端口。
const int gatePort = 3010;

/// 单台 gate 的建连上限：正常 18~153ms（`probe_gate_entry` 实测），6 秒是
/// 几十倍余量；短一点才能在一台上卡住时尽快换下一台。
const Duration gateAttemptTimeout = Duration(seconds: 6);

/// 一次登录最多换几台 gate（含第一台）。
const int gateFailoverTries = 3;

/// 换 gate 的总预算：超过就收兵，别让一次登录卡到一分钟。
const Duration gateFailoverBudget = Duration(seconds: 15);

/// 两次 gate 建连之间的最小间隔（多账号同时上线时错开，避免 SYN 同时打满）。
const Duration gateAttemptGap = Duration(milliseconds: 350);

/// 8 台正式服 IP，轮询/随机挑选。
const List<String> prodHosts = [
  '82.157.236.253',
  '101.43.232.80',
  '101.42.229.203',
  '101.43.164.20',
  '82.157.236.99',
  '43.143.171.37',
  '82.157.238.37',
  '43.143.246.102',
];

/// 由 IP 推 SNI：`g<第三段>.zm5.3304399.net`。
///
/// 例：`82.157.236.253` → `g236.zm5.3304399.net`。
String sniFor(String host) {
  final parts = host.split('.');
  if (parts.length < 4) {
    throw ArgumentError.value(host, 'host', '不是 IPv4，无法推导 SNI');
  }
  return 'g${parts[2]}.zm5.3304399.net';
}

/// 解析 gate 目标地址（诊断 / 工具用；正常登录走 [gateCandidates]）。
///
/// [override] 非空时优先，否则取 [pool] 第一台 —— **不要再拿它做正常登录**：
/// 官方 `zm5.as:156` 是 8 台随机，固定第一台会在那台上抽风时全部登录失败。
({String host, String sni}) resolveGate({String? override, List<String>? pool}) {
  final list = (pool == null || pool.isEmpty) ? prodHosts : pool;
  final host = (override != null && override.isNotEmpty) ? override : list.first;
  return (host: host, sni: sniFor(host));
}

/// 正常的 gate 候选顺序：**上次成功的优先，其余随机**。
///
/// 对齐官方 `zm5.as:156`（`Math.random()` 从 8 台里选）。[lastGood] 是本进程
/// 上一次登录成功的 gate：优先复用它（少绕路），它挂了再随机换其余几台。
/// [override] 非空时只返回这一台（诊断页显式指定，不换线）。
List<String> gateCandidates({
  String? override,
  String? lastGood,
  List<String>? pool,
  Random? random,
}) {
  if (override != null && override.isNotEmpty) return <String>[override];
  final all = <String>{
    ...(pool == null || pool.isEmpty ? prodHosts : pool),
  }.toList();
  String? preferred;
  if (lastGood != null && all.contains(lastGood)) {
    preferred = lastGood;
    all.remove(lastGood);
  }
  all.shuffle(random ?? Random());
  return <String>[?preferred, ...all];
}
