/// 极简 ONNX Runtime C API 绑定（纯 Dart FFI，不依赖 Flutter）。
///
/// 为什么自己写而不用 Flutter 插件：
/// * 登录验证码识别要能在 `dart run tool/probe_*.dart` 里跑（接口级测试，
///   STYLE.md §6「不开 exe 手测」），Flutter 插件的 method channel 在纯 Dart
///   进程里不可用；
/// * 只需要 CPU 推理的几个函数，绑定面很小。
///
/// 只实现 `platform/ocr/ddddocr.dart` 用到的函数；`OrtApi` 是一个函数指针数组，
/// 下标按官方 `onnxruntime_c_api.h` 的声明顺序（1.0 起只追加、不重排）。
library;

import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:path/path.dart' as p;

/// ONNX Runtime 推理异常。
class OrtException implements Exception {
  const OrtException(this.message);
  final String message;

  @override
  String toString() => 'OrtException: $message';
}

/// 一次推理的输出（形状 + 连续 float32 数据）。
class OrtTensor {
  const OrtTensor(this.shape, this.data);

  final List<int> shape;
  final Float32List data;
}

/// 已加载的 ORT 运行库 + 一个 session。
///
/// 生命周期：`OrtRuntime.open()` → `createSession(bytes)` → `OrtSession.run()`
/// → `OrtSession.dispose()`。整个进程只加载一次运行库。
class OrtRuntime {
  OrtRuntime._(this._api, this.apiVersion);

  final Pointer<Void> _api;
  final int apiVersion;

  static OrtRuntime? _instance;

  /// 加载运行库（同一个进程只加载一次）。
  ///
  /// [dllPath] 为空时按 [defaultDllPath] 找；找不到抛 [OrtException]。
  static OrtRuntime open({String? dllPath}) {
    final cached = _instance;
    if (cached != null) return cached;
    final path = dllPath ?? defaultDllPath();
    if (path == null) {
      throw const OrtException('找不到 onnxruntime.dll（可用 ZM5_ORT_DLL 指定）');
    }
    final lib = DynamicLibrary.open(path);
    final getApiBase = lib.lookupFunction<Pointer<Void> Function(),
        Pointer<Void> Function()>('OrtGetApiBase');
    final base = getApiBase();
    if (base == nullptr) throw const OrtException('OrtGetApiBase 返回空');
    final baseTable = base.cast<Pointer<Pointer<Void>>>();
    final getApiPtr = baseTable[0];
    final getApi = getApiPtr
        .cast<NativeFunction<Pointer<Void> Function(Uint32)>>()
        .asFunction<Pointer<Void> Function(int)>();
    // 12 足够覆盖下面用到的全部函数；高版本运行库向下兼容。
    const version = 12;
    final api = getApi(version);
    if (api == nullptr) throw const OrtException('OrtApi v$version 不可用');
    return _instance = OrtRuntime._(api, version);
  }

  /// 默认 DLL 位置：环境变量 → exe 同级 → 当前目录 → 构建产物目录。
  static String? defaultDllPath() {
    const name = 'onnxruntime.dll';
    final env = Platform.environment['ZM5_ORT_DLL'];
    if (env != null && env.isNotEmpty && File(env).existsSync()) return env;
    final candidates = <String>[
      p.join(File(Platform.resolvedExecutable).parent.path, name),
      p.join(Directory.current.path, name),
      p.join(Directory.current.path, 'windows', name),
      p.join(Directory.current.path, 'build', 'windows', 'x64', 'runner',
          'Release', name),
      p.join(Directory.current.path, '..', 'dist', 'windows', name),
    ];
    for (final c in candidates) {
      if (File(c).existsSync()) return c;
    }
    return null;
  }

  Pointer<NativeFunction<T>> _fn<T extends Function>(int index) {
    final table = _api.cast<Pointer<Pointer<Void>>>();
    return table[index].cast<NativeFunction<T>>();
  }

  // ---------------------------------------------------------------- 错误处理

  late final _getErrorMessage = _fn<Pointer<Utf8> Function(Pointer<Void>)>(2)
      .asFunction<Pointer<Utf8> Function(Pointer<Void>)>();
  late final _releaseStatus = _fn<Void Function(Pointer<Void>)>(93)
      .asFunction<void Function(Pointer<Void>)>();

  void _check(Pointer<Void> status) {
    if (status == nullptr) return;
    String msg;
    try {
      final ptr = _getErrorMessage(status);
      msg = ptr == nullptr ? 'ORT 未知错误' : ptr.toDartString();
    } on Object {
      msg = 'ORT 未知错误';
    }
    _releaseStatus(status);
    throw OrtException(msg);
  }

  // ---------------------------------------------------------------- 会话创建

  late final _createEnv = _fn<
      Pointer<Void> Function(Int32, Pointer<Utf8>, Pointer<Pointer<Void>>)>(3)
      .asFunction<
          Pointer<Void> Function(
              int, Pointer<Utf8>, Pointer<Pointer<Void>>)>();
  late final _createSessionOptions = _fn<Pointer<Void> Function(
      Pointer<Pointer<Void>>)>(10)
      .asFunction<Pointer<Void> Function(Pointer<Pointer<Void>>)>();
  late final _setGraphOptimization = _fn<
      Pointer<Void> Function(Pointer<Void>, Int32)>(23)
      .asFunction<Pointer<Void> Function(Pointer<Void>, int)>();
  late final _setIntraOpThreads = _fn<
      Pointer<Void> Function(Pointer<Void>, Int32)>(24)
      .asFunction<Pointer<Void> Function(Pointer<Void>, int)>();
  late final _createSessionFromArray = _fn<Pointer<Void> Function(
      Pointer<Void>,
      Pointer<Uint8>,
      IntPtr,
      Pointer<Void>,
      Pointer<Pointer<Void>>)>(8)
      .asFunction<
          Pointer<Void> Function(Pointer<Void>, Pointer<Uint8>, int, Pointer<Void>,
              Pointer<Pointer<Void>>)>();
  late final _getAllocator = _fn<Pointer<Void> Function(
      Pointer<Pointer<Void>>)>(78)
      .asFunction<Pointer<Void> Function(Pointer<Pointer<Void>>)>();
  late final _sessionGetInputCount = _fn<
      Pointer<Void> Function(Pointer<Void>, Pointer<IntPtr>)>(30)
      .asFunction<Pointer<Void> Function(Pointer<Void>, Pointer<IntPtr>)>();
  late final _sessionGetOutputCount = _fn<
      Pointer<Void> Function(Pointer<Void>, Pointer<IntPtr>)>(31)
      .asFunction<Pointer<Void> Function(Pointer<Void>, Pointer<IntPtr>)>();
  late final _sessionGetInputName = _fn<Pointer<Void> Function(
      Pointer<Void>, IntPtr, Pointer<Void>, Pointer<Pointer<Utf8>>)>(36)
      .asFunction<
          Pointer<Void> Function(Pointer<Void>, int, Pointer<Void>,
              Pointer<Pointer<Utf8>>)>();
  late final _sessionGetOutputName = _fn<Pointer<Void> Function(
      Pointer<Void>, IntPtr, Pointer<Void>, Pointer<Pointer<Utf8>>)>(37)
      .asFunction<
          Pointer<Void> Function(Pointer<Void>, int, Pointer<Void>,
              Pointer<Pointer<Utf8>>)>();
  late final _allocatorFree = _fn<
      Void Function(Pointer<Void>, Pointer<Void>)>(76)
      .asFunction<void Function(Pointer<Void>, Pointer<Void>)>();
  late final _releaseSession = _fn<Void Function(Pointer<Void>)>(95)
      .asFunction<void Function(Pointer<Void>)>();
  late final _releaseSessionOptions = _fn<Void Function(Pointer<Void>)>(100)
      .asFunction<void Function(Pointer<Void>)>();
  late final _releaseEnv = _fn<Void Function(Pointer<Void>)>(92)
      .asFunction<void Function(Pointer<Void>)>();

  /// 用内存里的模型创建一个 session。
  OrtSession createSession(Uint8List modelBytes) {
    final logId = 'zm5-captcha'.toNativeUtf8();
    final envOut = calloc<Pointer<Void>>();
    Pointer<Void> env = nullptr;
    Pointer<Void> options = nullptr;
    Pointer<Uint8> modelPtr = nullptr;
    Pointer<Void> session = nullptr;
    try {
      _check(_createEnv(3, logId, envOut)); // ORT_LOGGING_LEVEL_ERROR
      env = envOut.value;
      final optionsOut = calloc<Pointer<Void>>();
      try {
        _check(_createSessionOptions(optionsOut));
        options = optionsOut.value;
      } finally {
        calloc.free(optionsOut);
      }
      _check(_setGraphOptimization(options, 99)); // ORT_ENABLE_ALL
      _check(_setIntraOpThreads(options, 1));

      modelPtr = calloc<Uint8>(modelBytes.length);
      modelPtr.asTypedList(modelBytes.length).setAll(0, modelBytes);
      final sessionOut = calloc<Pointer<Void>>();
      try {
        _check(_createSessionFromArray(
            env, modelPtr, modelBytes.length, options, sessionOut));
        session = sessionOut.value;
      } finally {
        calloc.free(sessionOut);
      }

      final allocatorOut = calloc<Pointer<Void>>();
      Pointer<Void> allocator;
      try {
        _check(_getAllocator(allocatorOut));
        allocator = allocatorOut.value;
      } finally {
        calloc.free(allocatorOut);
      }
      final inputs = _readNames(session, allocator, input: true);
      final outputs = _readNames(session, allocator, input: false);
      if (inputs.isEmpty || outputs.isEmpty) {
        throw const OrtException('模型没有输入/输出');
      }
      return OrtSession._(
        runtime: this,
        session: session,
        env: env,
        sessionOptions: options,
        modelPtr: modelPtr,
        inputNames: inputs,
        outputNames: outputs,
      );
    } on Object {
      if (session != nullptr) _releaseSession(session);
      if (options != nullptr) _releaseSessionOptions(options);
      if (env != nullptr) _releaseEnv(env);
      if (modelPtr != nullptr) calloc.free(modelPtr);
      rethrow;
    } finally {
      malloc.free(logId);
      calloc.free(envOut);
    }
  }

  List<String> _readNames(
    Pointer<Void> session,
    Pointer<Void> allocator, {
    required bool input,
  }) {
    final countOut = calloc<IntPtr>();
    try {
      _check(input
          ? _sessionGetInputCount(session, countOut)
          : _sessionGetOutputCount(session, countOut));
      final count = countOut.value;
      final names = <String>[];
      for (var i = 0; i < count; i++) {
        final nameOut = calloc<Pointer<Utf8>>();
        try {
          _check(input
              ? _sessionGetInputName(session, i, allocator, nameOut)
              : _sessionGetOutputName(session, i, allocator, nameOut));
          final ptr = nameOut.value;
          names.add(ptr.toDartString());
          _allocatorFree(allocator, ptr.cast<Void>());
        } finally {
          calloc.free(nameOut);
        }
      }
      return names;
    } finally {
      calloc.free(countOut);
    }
  }

  // ---------------------------------------------------------------- 推理

  late final _createCpuMemoryInfo = _fn<
      Pointer<Void> Function(Int32, Int32, Pointer<Pointer<Void>>)>(69)
      .asFunction<
          Pointer<Void> Function(int, int, Pointer<Pointer<Void>>)>();
  late final _createTensorWithData = _fn<Pointer<Void> Function(
      Pointer<Void>,
      Pointer<Float>,
      IntPtr,
      Pointer<Int64>,
      IntPtr,
      Int32,
      Pointer<Pointer<Void>>)>(49)
      .asFunction<
          Pointer<Void> Function(Pointer<Void>, Pointer<Float>, int,
              Pointer<Int64>, int, int, Pointer<Pointer<Void>>)>();
  late final _run = _fn<Pointer<Void> Function(
      Pointer<Void>,
      Pointer<Void>,
      Pointer<Pointer<Utf8>>,
      Pointer<Pointer<Void>>,
      IntPtr,
      Pointer<Pointer<Utf8>>,
      IntPtr,
      Pointer<Pointer<Void>>)>(9)
      .asFunction<
          Pointer<Void> Function(
              Pointer<Void>,
              Pointer<Void>,
              Pointer<Pointer<Utf8>>,
              Pointer<Pointer<Void>>,
              int,
              Pointer<Pointer<Utf8>>,
              int,
              Pointer<Pointer<Void>>)>();
  late final _getTensorTypeAndShape = _fn<
      Pointer<Void> Function(Pointer<Void>, Pointer<Pointer<Void>>)>(65)
      .asFunction<
          Pointer<Void> Function(Pointer<Void>, Pointer<Pointer<Void>>)>();
  late final _getDimensionsCount = _fn<
      Pointer<Void> Function(Pointer<Void>, Pointer<IntPtr>)>(61)
      .asFunction<Pointer<Void> Function(Pointer<Void>, Pointer<IntPtr>)>();
  late final _getDimensions = _fn<
      Pointer<Void> Function(Pointer<Void>, Pointer<Int64>, IntPtr)>(62)
      .asFunction<
          Pointer<Void> Function(Pointer<Void>, Pointer<Int64>, int)>();
  late final _getTensorMutableData = _fn<
      Pointer<Void> Function(Pointer<Void>, Pointer<Pointer<Void>>)>(51)
      .asFunction<
          Pointer<Void> Function(Pointer<Void>, Pointer<Pointer<Void>>)>();
  late final _releaseValue = _fn<Void Function(Pointer<Void>)>(96)
      .asFunction<void Function(Pointer<Void>)>();
  late final _releaseMemoryInfo = _fn<Void Function(Pointer<Void>)>(94)
      .asFunction<void Function(Pointer<Void>)>();
  late final _releaseTensorInfo = _fn<Void Function(Pointer<Void>)>(99)
      .asFunction<void Function(Pointer<Void>)>();

  OrtTensor run(
    OrtSession session,
    Float32List input,
    List<int> shape,
  ) {
    final memOut = calloc<Pointer<Void>>();
    final valueOut = calloc<Pointer<Void>>();
    final inputData = calloc<Float>(input.length);
    final dims = calloc<Int64>(shape.length);
    final inputNames = calloc<Pointer<Utf8>>(1);
    final inputs = calloc<Pointer<Void>>(1);
    final outputNames = calloc<Pointer<Utf8>>(1);
    final outputs = calloc<Pointer<Void>>(1);
    Pointer<Utf8> inputNamePtr = nullptr;
    Pointer<Utf8> outputNamePtr = nullptr;
    Pointer<Void> inputValue = nullptr;
    try {
      inputData.asTypedList(input.length).setAll(0, input);
      for (var i = 0; i < shape.length; i++) {
        dims[i] = shape[i];
      }
      _check(_createCpuMemoryInfo(1, 0, memOut)); // ArenaAllocator, Default
      final memInfo = memOut.value;
      try {
        _check(_createTensorWithData(memInfo, inputData, input.length * 4, dims,
            shape.length, 1, valueOut)); // FLOAT
        inputValue = valueOut.value;
      } finally {
        _releaseMemoryInfo(memInfo);
      }

      inputNamePtr = session.inputNames.first.toNativeUtf8();
      outputNamePtr = session.outputNames.first.toNativeUtf8();
      inputNames[0] = inputNamePtr;
      inputs[0] = inputValue;
      outputNames[0] = outputNamePtr;
      _check(_run(session.session, nullptr, inputNames, inputs, 1, outputNames,
          1, outputs));
      final outValue = outputs[0];
      if (outValue == nullptr) throw const OrtException('推理没有输出');
      try {
        final infoOut = calloc<Pointer<Void>>();
        try {
          _check(_getTensorTypeAndShape(outValue, infoOut));
          final info = infoOut.value;
          try {
            final countOut = calloc<IntPtr>();
            try {
              _check(_getDimensionsCount(info, countOut));
              final rank = countOut.value;
              final outDims = calloc<Int64>(rank);
              try {
                _check(_getDimensions(info, outDims, rank));
                final shapeOut = <int>[
                  for (var i = 0; i < rank; i++) outDims[i],
                ];
                final dataOut = calloc<Pointer<Void>>();
                try {
                  _check(_getTensorMutableData(outValue, dataOut));
                  var total = 1;
                  for (final d in shapeOut) {
                    total *= d;
                  }
                  final data =
                      Float32List.fromList(dataOut.value.cast<Float>()
                          .asTypedList(total));
                  return OrtTensor(shapeOut, data);
                } finally {
                  calloc.free(dataOut);
                }
              } finally {
                calloc.free(outDims);
              }
            } finally {
              calloc.free(countOut);
            }
          } finally {
            _releaseTensorInfo(info);
          }
        } finally {
          calloc.free(infoOut);
        }
      } finally {
        _releaseValue(outValue);
      }
    } finally {
      if (inputValue != nullptr) _releaseValue(inputValue);
      if (inputNamePtr != nullptr) malloc.free(inputNamePtr);
      if (outputNamePtr != nullptr) malloc.free(outputNamePtr);
      calloc.free(memOut);
      calloc.free(valueOut);
      calloc.free(inputData);
      calloc.free(dims);
      calloc.free(inputNames);
      calloc.free(inputs);
      calloc.free(outputNames);
      calloc.free(outputs);
    }
  }
}

/// 一个 ORT 会话（模型 + 输入输出名）。
class OrtSession {
  OrtSession._({
    required this.runtime,
    required this.session,
    required this.env,
    required this.sessionOptions,
    required this.modelPtr,
    required this.inputNames,
    required this.outputNames,
  });

  final OrtRuntime runtime;
  final Pointer<Void> session;
  final Pointer<Void> env;
  final Pointer<Void> sessionOptions;
  final Pointer<Uint8> modelPtr;

  final List<String> inputNames;
  final List<String> outputNames;

  /// 推理一次并返回 float32 张量。
  OrtTensor run(Float32List input, List<int> shape) =>
      runtime.run(this, input, shape);

  void dispose() {
    if (session != nullptr) {
      // ignore: invalid_use_of_internal_member
      runtime._releaseSession(session);
    }
    // env / options / model 由 runtime 的 release 函数释放；session 只释放一次。
    runtime._releaseSessionOptions(sessionOptions);
    runtime._releaseEnv(env);
    calloc.free(modelPtr);
  }
}
