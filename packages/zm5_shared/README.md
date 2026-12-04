# zm5_shared

两侧共用的**事实**，只此一份。

## 收什么

| 模块 | 内容 | 为什么必须共用 |
|---|---|---|
| `pomelo/` | 4 字节包头、varint、msgType、deflate 双向、`encodeMessage`/`decodeMessage`、包缓冲 | 助手发包、抓包解包用的是同一套字节格式，各写一份必然错位 |
| `route_dict/` | `RouteDictionary`：从握手包 `sys.dict` 学「名字 ↔ 编号」 | 压缩路由只有一张表能还原 |
| `game_tables/` | 副本 id → 关卡名、玩法 id 区间 | 两边都按 id 判玩法、按名字落盘 |
| `redact/` | 身份字段名单 + 路径规则（JSON 删除）、凭据正则（日志打码）、IP 掩码 | 「什么算隐私」必须只有一个答案 |

## 不收什么

网络层（助手走 `dart:io`、抓包走 WinDivert + OpenSSL 中继）、存档状态机、UI、
任务框架。硬抽只会把两套架构焊在一起。

## 依赖方向（硬约束）

```
zm5_shared  ←  app/
zm5_shared  ←  tools/route-sniffer/
```

`test/architecture_test.dart` 钉住：`lib/` 不 import Flutter、不 import 任何一方；
`pubspec.yaml` 的 `dependencies` 段为空（只有 `dev_dependencies` 用 `flutter_test`）。

## 改动方式

```powershell
# 只验这个包
cd packages\zm5_shared
flutter pub get --offline
flutter analyze --no-pub
flutter test --no-pub
```

改完必须**两侧都跑一遍**（`app/` 与 `tools/route-sniffer/`）—— 这里改错会同时坏两边，
这正是它值得单独存在的理由。

## 谁在用

- `app/lib/protocol/codec.dart`：委托这里的编解码，对外 API 不变；
- `app/lib/core/logger.dart`：日志打码走 `redactCredentials`；
- `tools/route-sniffer/lib/protocol/`：`pomelo_parser` / `route_dictionary` 委托这里；
- `tools/route-sniffer/lib/recording/redactor.dart`、`lib/data/manhuang_maps.dart`：re-export。
