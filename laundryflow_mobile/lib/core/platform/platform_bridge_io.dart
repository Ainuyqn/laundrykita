import 'dart:io';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:sqflite/sqflite.dart';

import 'platform_saved_file.dart';

void initDatabasePlatform() {
  // Pada Android/iOS, plugin native `sqflite` mendaftarkan databaseFactory secara otomatis.
}

Future<String> resolveDefaultDatabasePath(
  DatabaseFactory factory,
  String dbName,
) async {
  return p.join(await factory.getDatabasesPath(), dbName);
}

Future<Directory> _resolveTargetDir({
  String? subfolder,
  Object? customDirectory,
}) async {
  Directory base;
  if (customDirectory is Directory) {
    base = customDirectory;
  } else if (customDirectory is String && customDirectory.isNotEmpty) {
    base = Directory(customDirectory);
  } else {
    base = await getApplicationDocumentsDirectory();
  }

  final target = (subfolder != null && subfolder.isNotEmpty)
      ? Directory(p.join(base.path, subfolder))
      : base;
  if (!await target.exists()) {
    await target.create(recursive: true);
  }
  return target;
}

Future<PlatformSavedFile> saveBytesFile({
  required String fileName,
  required Uint8List bytes,
  required String mimeType,
  String? subfolder,
  Object? customDirectory,
  bool triggerWebDownload = true,
}) async {
  final dir = await _resolveTargetDir(
    subfolder: subfolder,
    customDirectory: customDirectory,
  );
  final file = File(p.join(dir.path, fileName));
  await file.writeAsBytes(bytes, flush: true);
  final stat = await file.stat();

  return PlatformSavedFile(
    fileName: fileName,
    path: file.path,
    sizeBytes: stat.size,
    modifiedAt: stat.modified,
    existsReader: file.exists,
    bytesReader: file.readAsBytes,
  );
}

Future<List<PlatformSavedFile>> listSavedBackupFiles({
  Object? customDirectory,
}) async {
  final dir = await _resolveTargetDir(
    subfolder: 'backups',
    customDirectory: customDirectory,
  );
  final entries = <PlatformSavedFile>[];
  await for (final entity in dir.list()) {
    if (entity is File && entity.path.toLowerCase().endsWith('.json')) {
      final stat = await entity.stat();
      entries.add(
        PlatformSavedFile(
          fileName: p.basename(entity.path),
          path: entity.path,
          sizeBytes: stat.size,
          modifiedAt: stat.modified,
          existsReader: entity.exists,
          bytesReader: entity.readAsBytes,
        ),
      );
    }
  }
  entries.sort((a, b) => b.modifiedAt.compareTo(a.modifiedAt));
  return entries;
}

Future<void> shareSavedFile({
  required PlatformSavedFile file,
  required String mimeType,
  required String text,
}) async {
  await SharePlus.instance.share(
    ShareParams(
      files: [XFile(file.path, mimeType: mimeType)],
      text: text,
    ),
  );
}

Future<Uint8List?> readOptionalLocalFileBytes(String? path) async {
  if (path == null || path.trim().isEmpty) return null;
  final file = File(path);
  if (!await file.exists()) return null;
  return file.readAsBytes();
}

Widget? buildOptionalLocalImage(String? path, {required double size}) {
  if (path == null || path.trim().isEmpty) return null;
  final file = File(path);
  if (!file.existsSync()) return null;
  return Image.file(
    file,
    width: size,
    height: size,
    fit: BoxFit.contain,
  );
}
