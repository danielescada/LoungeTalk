// Repack only the portable, floating-point audio sources used by the build.
// Usage: dart tool/vendor.dart /path/to/extracted/dependencies
import 'dart:io';

import 'package:archive/archive.dart';

void main(List<String> args) {
  final root = Directory(args.single).absolute.uri;
  final opus = root.resolve('opus-1.6.1/');
  final paths = <String>{'COPYING', 'AUTHORS'};
  for (final lib in ['opus', 'celt', 'silk']) {
    final makefile = File.fromUri(opus.resolve('${lib}_sources.mk'))
        .readAsStringSync()
        .replaceAll('\\\n', ' ');
    for (final line in makefile.split('\n')) {
      if (RegExp(r'^(OPUS|CELT|SILK)_SOURCES(_FLOAT)? =').hasMatch(line)) {
        paths.addAll(line.split(RegExp(r'\s+')).where((s) => s.endsWith('.c')));
      }
    }
  }
  for (final dir in ['include/', 'src/', 'silk/', 'celt/']) {
    for (final file in Directory.fromUri(
      opus.resolve(dir),
    ).listSync(recursive: true)) {
      if (file.path.endsWith('.h')) {
        paths.add(file.uri.toString().substring(opus.toString().length));
      }
    }
  }
  final archive = Archive();
  void add(String path, Uri uri) {
    archive.addFile(
      ArchiveFile.bytes(path, File.fromUri(uri).readAsBytesSync())
        ..lastModTime = 1704067200,
    );
  }

  for (final path in paths.toList()..sort()) {
    add(path, opus.resolve(path));
  }
  add('miniaudio.h', root.resolve('miniaudio.h'));
  File('native/sources.zip').writeAsBytesSync(ZipEncoder().encode(archive));
}
