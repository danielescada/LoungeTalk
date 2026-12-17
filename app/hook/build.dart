// SPDX-License-Identifier: AGPL-3.0-only
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:code_assets/code_assets.dart';
import 'package:hooks/hooks.dart';
import 'package:native_toolchain_c/native_toolchain_c.dart';

void main(List<String> args) async {
  await build(args, (input, output) async {
    if (!input.config.buildCodeAssets) return;
    final os = input.config.code.targetOS;
    final apple = os == OS.macOS || os == OS.iOS;
    final archive = input.packageRoot.resolve('native/sources.zip');
    output.dependencies.add(archive);
    final dir = input.outputDirectory.resolve('deps/');
    final sources = <String>[];
    for (final entry in ZipDecoder().decodeBytes(
      File.fromUri(archive).readAsBytesSync(),
    )) {
      final uri = dir.resolve(entry.name);
      if (!uri.toString().startsWith(dir.toString())) {
        throw FormatException(entry.name);
      }
      final file = File.fromUri(uri);
      // CBuilder tracks the extracted headers and sources as inputs too.
      // Give each the timestamp of its actual source for incremental builds.
      file
        ..createSync(recursive: true)
        ..writeAsBytesSync(entry.content)
        ..setLastModifiedSync(File.fromUri(archive).lastModifiedSync());
      if (entry.name.endsWith('.c')) sources.add(uri.toFilePath());
    }
    // Only miniaudio's iOS backend needs Objective-C.
    output.dependencies.add(input.packageRoot.resolve('native/audio.c'));
    await CBuilder.library(
      name: 'lounge_audio',
      assetName: 'src/audio/native.dart',
      sources: [...sources, os == OS.iOS ? 'native/ios.m' : 'native/audio.c'],
      includes: [
        for (final p in ['', 'include/', 'silk/', 'silk/float/', 'celt/'])
          dir.resolve(p).toFilePath(),
      ],
      defines: {
        'OPUS_BUILD': '1',
        'HAVE_LRINTF': '1',
        'HAVE_LRINT': '1',
        'USE_ALLOCA': '1',
        if (apple) 'MA_NO_RUNTIME_LINKING': '1',
      },
      flags: [
        if (os != OS.windows) '-fvisibility=hidden',
        // Let the compiler use hardware square roots without a glibc 2.43 dependency.
        if (os == OS.linux) '-fno-math-errno',
      ],
      libraries: [
        if (os == OS.linux || os == OS.android) ...['m', 'dl'],
        if (os == OS.linux) 'pthread',
        if (os == OS.android) 'log',
      ],
      frameworks: [
        if (apple) ...[
          'CoreAudio',
          'CoreFoundation',
          'AudioToolbox',
          'AVFoundation',
          'Foundation',
        ],
        if (os == OS.macOS) 'AudioUnit',
      ],
    ).run(input: input, output: output);
  });
}
