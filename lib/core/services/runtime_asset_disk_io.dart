import 'dart:io';
import 'dart:typed_data';
import 'package:path_provider/path_provider.dart';

Future<Directory> _directory() async {
  final root = await getApplicationSupportDirectory();
  final folder = Directory('${root.path}/runtime-assets-v3');
  await folder.create(recursive: true);
  return folder;
}

Future<Uint8List?> readAsset(String hash, int bytes) async {
  try {
    if (!RegExp(r'^[a-f0-9]{64}$').hasMatch(hash)) return null;
    final file = File('${(await _directory()).path}/$hash');
    if (await file.length() != bytes) return null;
    return await file.readAsBytes();
  } catch (_) {
    return null;
  }
}

Future<void> writeAsset(String hash, Uint8List bytes) async {
  try {
    if (!RegExp(r'^[a-f0-9]{64}$').hasMatch(hash)) return;
    final folder = await _directory();
    await File('${folder.path}/$hash').writeAsBytes(bytes, flush: true);
    final files = <(File, FileStat)>[];
    await for (final item in folder.list(followLinks: false)) {
      if (item is File &&
          RegExp(r'^[a-f0-9]{64}$').hasMatch(item.uri.pathSegments.last)) {
        files.add((item, await item.stat()));
      }
    }
    files.sort((a, b) => a.$2.modified.compareTo(b.$2.modified));
    var total = files.fold<int>(0, (n, f) => n + f.$2.size);
    for (final f in files) {
      if (total <= 8388608) break;
      if (f.$1.uri.pathSegments.last == hash) continue;
      await f.$1.delete();
      total -= f.$2.size;
    }
  } catch (_) {/* Optional public-asset cache never blocks the app. */}
}
