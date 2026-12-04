# 验证码识别模型与运行库许可

## ddddocr 模型

- 文件：`ddddocr.onnx`（即 ddddocr 的 `common_old.onnx`）
- 来源：https://github.com/sml2h3/ddddocr
- 许可：MIT（见同目录 `LICENSE.ddddocr`）
- 用途：离线识别 4399 登录验证码（ASCII 字母数字）；不上传任何图片。

## ONNX Runtime

- 文件：`app/windows/onnxruntime.dll`、`onnxruntime_providers_shared.dll`
- 来源：https://github.com/microsoft/onnxruntime（PyPI `onnxruntime` 1.31.1 自带的 CPU 运行库）
- 许可：MIT
- 用途：在本地执行上面的 ONNX 模型；只走 CPU，不联网。

字符表 `charset_alnum.json` 由 ddddocr 的字符集筛出 ASCII 字母数字（62 类）生成。
