import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:sqflite/sqflite.dart';

import 'platform_bridge_stub.dart'
    if (dart.library.io) 'platform_bridge_io.dart'
    if (dart.library.js_interop) 'platform_bridge_web.dart'
    as impl;
import 'platform_saved_file.dart';

export 'platform_saved_file.dart';

/// Jembatan abstraksi lintas platform agar satu kode sumber berjalan identik
/// di Android APK (native IO + SQLite) dan Browser Web (SQLite WASM + IndexedDB + Unduhan Blob).
class PlatformBridge {
  PlatformBridge._();

  static void initializeDatabasePlatform() => impl.initDatabasePlatform();

  static Future<String> resolveDefaultDatabasePath(
    DatabaseFactory factory,
    String dbName,
  ) => impl.resolveDefaultDatabasePath(factory, dbName);

  static Future<PlatformSavedFile> saveBytesFile({
    required String fileName,
    required Uint8List bytes,
    required String mimeType,
    String? subfolder,
    Object? customDirectory,
    bool triggerWebDownload = true,
  }) => impl.saveBytesFile(
    fileName: fileName,
    bytes: bytes,
    mimeType: mimeType,
    subfolder: subfolder,
    customDirectory: customDirectory,
    triggerWebDownload: triggerWebDownload,
  );

  static Future<List<PlatformSavedFile>> listSavedBackupFiles({
    Object? customDirectory,
  }) => impl.listSavedBackupFiles(customDirectory: customDirectory);

  static Future<void> shareSavedFile({
    required PlatformSavedFile file,
    required String mimeType,
    required String text,
  }) => impl.shareSavedFile(file: file, mimeType: mimeType, text: text);

  static Future<Uint8List?> readOptionalLocalFileBytes(String? path) =>
      impl.readOptionalLocalFileBytes(path);

  static Widget? buildOptionalLocalImage(String? path, {required double size}) =>
      impl.buildOptionalLocalImage(path, size: size);
}
