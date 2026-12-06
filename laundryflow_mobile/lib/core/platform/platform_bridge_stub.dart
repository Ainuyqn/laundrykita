import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:sqflite/sqflite.dart';

import 'platform_saved_file.dart';

void initDatabasePlatform() {}

Future<String> resolveDefaultDatabasePath(
  DatabaseFactory factory,
  String dbName,
) async => dbName;

Future<PlatformSavedFile> saveBytesFile({
  required String fileName,
  required Uint8List bytes,
  required String mimeType,
  String? subfolder,
  Object? customDirectory,
  bool triggerWebDownload = true,
}) {
  throw UnsupportedError('Platform tidak didukung');
}

Future<List<PlatformSavedFile>> listSavedBackupFiles({
  Object? customDirectory,
}) async => const [];

Future<void> shareSavedFile({
  required PlatformSavedFile file,
  required String mimeType,
  required String text,
}) async {}

Future<Uint8List?> readOptionalLocalFileBytes(String? path) async => null;

Widget? buildOptionalLocalImage(String? path, {required double size}) => null;
