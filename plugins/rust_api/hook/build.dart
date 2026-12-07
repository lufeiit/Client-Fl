import 'dart:io';

import 'package:code_assets/code_assets.dart';
import 'package:flutter_rust_bridge_hooks/flutter_rust_bridge_hooks.dart';
import 'package:setup_hooks/setup_hooks.dart';

void main(List<String> args) async {
  await build(args, (input, output) async {
    if (input.userDefines['build_assets'] == false) {
      stdout.writeln('Skipping the Rust build: user-define build_assets=false');
      return;
    }
    await FlutterRustBridgeNativeAssetsBuilder(
      cratePath: _cratePath,
      extraCargoEnvironmentVariables: {
        ..._bindgenEnvironment(input),
        ..._clangResourceEnvironment(input),
        ..._trimmedPathEnvironment(input),
      },
    ).run(input: input, output: output);
  });
}

const _cratePath = 'rust';

Map<String, String> _trimmedPathEnvironment(BuildInput input) {
  if (!input.config.buildCodeAssets) return const {};
  return trimmedPathEnvironment(
    checkoutDir: Directory.fromUri(input.packageRoot.resolve('../..')).path,
    toolchainDir: Directory.fromUri(input.packageRoot.resolve(_cratePath)).path,
    targetTriple: rustTargetTriple(input.config.code),
  );
}

/// Windows NDK ships clang as .cmd wrappers; when the C compiler is resolved
/// through one of them clang loses its own resource directory and fails with
/// `'stdbool.h' file not found` while compiling rquickjs on Android. Point the
/// target-specific C flags at the NDK's bundled clang resource directory.
Map<String, String> _clangResourceEnvironment(BuildInput input) {
  if (!Platform.isWindows || input.config.code.targetOS != OS.android) {
    return const {};
  }
  final compiler = input.config.code.cCompiler?.compiler;
  if (compiler == null) {
    return const {};
  }
  final llvmRoot = File.fromUri(compiler).parent.parent;
  final clangRoot = Directory(
    '${llvmRoot.path}${Platform.pathSeparator}lib${Platform.pathSeparator}clang',
  );
  if (!clangRoot.existsSync()) {
    return const {};
  }
  final versions = clangRoot
      .listSync()
      .whereType<Directory>()
      .map((directory) => directory.path)
      .toList()
    ..sort();
  if (versions.isEmpty) {
    return const {};
  }
  // bindgen 的 clang 参数解析会吃掉反斜杠、且不认 `--` 前缀，统一用正斜杠
  // 加单短横线。
  String slashes(String value) => value.replaceAll('\\', '/');
  final resource = '-resource-dir=${slashes(versions.last)}';
  final sysroot = '${slashes(llvmRoot.path)}/sysroot';
  final rustTriple = rustTargetTriple(input.config.code);
  final androidTarget = switch (rustTriple) {
    'armv7-linux-androideabi' => 'arm-linux-androideabi',
    _ => rustTriple,
  };
  final key = rustTriple.replaceAll('-', '_');
  // 这里的 bindgen 参数会覆盖 Flutter 注入的同名变量，所以 sysroot 与目标
  // include 必须一起补齐，否则只剩 resource-dir、连 stdio.h 都找不到。
  final bindgenArgs =
      '--sysroot=$sysroot -I$sysroot/usr/include/$androidTarget $resource';
  return {
    for (final name in const ['CFLAGS', 'CXXFLAGS'])
      if (Platform.environment['${name}_$key'] case final base?)
        '${name}_$key': '$base $resource'
      else
        '${name}_$key': resource,
    'BINDGEN_EXTRA_CLANG_ARGS_$key': bindgenArgs,
  };
}

// rquickjs runs bindgen on Android, which must load the NDK's libclang; Linux
// NDKs before r26 keep it under lib64, later ones and every macOS NDK under lib.
Map<String, String> _bindgenEnvironment(BuildInput input) {
  if (!input.config.buildCodeAssets ||
      input.config.code.targetOS != OS.android) {
    return const {};
  }
  final compiler = input.config.code.cCompiler?.compiler;
  if (compiler == null) {
    return const {};
  }
  final llvmRoot = File.fromUri(compiler).parent.parent;
  for (final name in const ['lib', 'lib64']) {
    final directory = Directory(
      '${llvmRoot.path}${Platform.pathSeparator}$name',
    );
    if (directory.existsSync() && directory.listSync().any(_isLibclang)) {
      return {'LIBCLANG_PATH': directory.path};
    }
  }
  throw StateError(
    'No libclang under ${llvmRoot.path} (lib or lib64); the NDK Flutter '
    'passed cannot run bindgen for rquickjs',
  );
}

bool _isLibclang(FileSystemEntity entity) {
  return entity.path.split(Platform.pathSeparator).last.startsWith('libclang.');
}
