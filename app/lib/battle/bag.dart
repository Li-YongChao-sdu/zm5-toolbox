/// 兼容转发：背包占用/容量判定已**下沉到 `domain/bag.dart`**。
///
/// 原因：`engine/` 要判「奖励放得下吗」，不该依赖具体玩法层 `battle/`。
/// 新代码请直接 `import '../domain/bag.dart'`；这里只保留转发，避免旧引用一次性全改。
library;

export '../domain/bag.dart';
