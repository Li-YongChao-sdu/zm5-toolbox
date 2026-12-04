# zm5-protocol

> **用途**：协议编解码的黄金样本生成 / 回放 + Python↔Dart 逐层对拍。codec.dart / packet_buffer.dart 改动、协议帧格式变化、或要核对 Dart 与 Python 参考实现是否一致时用。
> **状态**：现行（流程正文）。流程正文唯一出处 = 本文件；各 agent 工具的 skill 目录只留指针（`.opencode/skills/zm5-protocol/SKILL.md` 指向本文件）。

**Python = 校验工具（基准），Dart = 生产路径**（DEV.md §12）。
对拍只在本地做，**不发任何正式服业务包**。

## A. 黄金字节（首选，已自动化）

生成器 `tools/golden/gen_golden.py`（用 `tools/refimpl/pomelo.py` 编码）→ 产物
`app/test/fixtures/golden.json`（11 个 case：request / notify / 压缩路由 / response / push / deflate + 6 种 packet）。

1. 生成（任意 cwd，脚本按 `__file__` 定位仓库根）：
   ```
   python tools/golden/gen_golden.py
   ```
2. 回放（cwd = `app\`，先在仓库根 `. .\scripts\env.ps1`）：
   ```
   flutter test test/protocol/
   ```

## B. 逐层对拍（黄金样本不够时）

| 层 | Python 参考 | Dart 实现 |
|---|---|---|
| 帧编码 | `tools/refimpl/pomelo.py` `pack` / `varint` / `encode_message` | `app/lib/protocol/codec.dart` |
| 增量组包 | `PomeloConnection.request` 的收包循环 | `app/lib/protocol/packet_buffer.dart` |
| 握手/连接 | `PomeloConnection.handshake` | `app/lib/protocol/connection.dart` |
| 路由表 | `tools/routes/routes_prod.json` | 同一份（已合并成一份） |

- 逐字段比对真实响应：`tools/out/last_entry.json` / `last_auth.json` ↔ Dart `Snapshot.fromAuth` / `fromEntry`。
- 路由表对拍：`tools/routes/routes_dump.txt` / `api_list.txt` ↔ `tools/routes/routes_prod.json`。
- 在线对拍（最后手段，需用户同意）：`app/tool/spike_sni.dart --live` 只握手，
  与 `tools/refimpl/` 逐字段比（`code` / `sys.heartbeat` / `sys.dict`）。

## 判据

**不一致时改 Dart**，不改 Python（Python 是基准）。例外：确认 Python 本身写错了，改完必须在 `docs/DEV.md` 记一笔。
只有 Dart 编码不同 → 对照 `tools/refimpl/pomelo.py` 的 `pack` / `varint` / `encode_message`；
压缩差异 → 检查 `tryDeflate`（raw deflate，阈值 1024）与 `package:archive`。

**已知差异（不是 bug）**：Python 收包阻塞（不能并发）/Dart Stream+Completer；Python 丢弃服务端推送/Dart 独立 `pushes` 流；
Python 请求时顺带答心跳/Dart 独立处理；Python `retries=6,gap=75`/Dart 无重试（P1）；握手 `sys.dict` 两边实测都为空。

## 帧格式

见 [`docs/DEV.md`](../DEV.md) §8.1（本 skill 不复述）。
