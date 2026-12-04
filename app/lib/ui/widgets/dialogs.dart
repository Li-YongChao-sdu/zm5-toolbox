/// 弹窗 / 浮层控件的**对外出口**。
///
/// 实现按职责拆到 `dialogs/` 子目录（各分片见下）；本文件只做 `export`，
/// 因此调用方一律 `import '.../widgets/dialogs.dart'` —— 拆分对调用方**零改动**。
library;

export 'dialogs/anchored_popup.dart';
export 'dialogs/confirm_dialogs.dart';
export 'dialogs/dialog_text.dart';
export 'dialogs/param_dialog.dart';
