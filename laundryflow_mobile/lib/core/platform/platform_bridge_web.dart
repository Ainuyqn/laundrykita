import 'dart:convert';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi_web/sqflite_ffi_web.dart';
import 'package:web/web.dart' as web;

import 'platform_saved_file.dart';

const String _webBackupPrefsKey = 'lf_web_saved_backups_v1';

void initDatabasePlatform() {
  // Aktifkan SQLite berbasis WebAssembly + IndexedDB untuk browser Chrome/Edge
  databaseFactory = databaseFactoryFfiWeb;
}

Future<String> resolveDefaultDatabasePath(
  DatabaseFactory factory,
  String dbName,
) async {
  return dbName;
}

void _triggerBrowserDownload({
  required String fileName,
  required Uint8List bytes,
  required String mimeType,
}) {
  final blob = web.Blob(
    [bytes.toJS].toJS,
    web.BlobPropertyBag(type: mimeType),
  );
  final objectUrl = web.URL.createObjectURL(blob);
  final anchor = web.HTMLAnchorElement()
    ..href = objectUrl
    ..download = fileName
    ..style.display = 'none';
  web.document.body?.append(anchor);
  anchor.click();
  anchor.remove();
  web.URL.revokeObjectURL(objectUrl);
}

Future<PlatformSavedFile> saveBytesFile({
  required String fileName,
  required Uint8List bytes,
  required String mimeType,
  String? subfolder,
  Object? customDirectory,
  bool triggerWebDownload = true,
}) async {
  final now = DateTime.now();

  if (subfolder == 'backups') {
    final prefs = await SharedPreferences.getInstance();
    final rawIndex = prefs.getString(_webBackupPrefsKey);
    final indexMap = (rawIndex != null && rawIndex.isNotEmpty)
        ? Map<String, dynamic>.from(jsonDecode(rawIndex) as Map)
        : <String, dynamic>{};

    indexMap[fileName] = {
      'content_b64': base64Encode(bytes),
      'modified_at': now.toUtc().toIso8601String(),
      'size_bytes': bytes.length,
    };
    await prefs.setString(_webBackupPrefsKey, jsonEncode(indexMap));
  }

  if (triggerWebDownload) {
    _triggerBrowserDownload(
      fileName: fileName,
      bytes: bytes,
      mimeType: mimeType,
    );
  }

  return PlatformSavedFile(
    fileName: fileName,
    path: 'web://$fileName',
    sizeBytes: bytes.length,
    modifiedAt: now,
    existsReader: () async => true,
    bytesReader: () async => bytes,
  );
}

Future<List<PlatformSavedFile>> listSavedBackupFiles({
  Object? customDirectory,
}) async {
  final prefs = await SharedPreferences.getInstance();
  final rawIndex = prefs.getString(_webBackupPrefsKey);
  if (rawIndex == null || rawIndex.isEmpty) return const [];

  final decoded = jsonDecode(rawIndex);
  if (decoded is! Map) return const [];

  final entries = <PlatformSavedFile>[];
  for (final entry in decoded.entries) {
    final fileName = '${entry.key}';
    final meta = entry.value;
    if (meta is! Map) continue;
    final b64 = meta['content_b64'] as String? ?? '';
    final bytes = base64Decode(b64);
    final modStr = meta['modified_at'] as String?;
    final modAt = (modStr != null ? DateTime.tryParse(modStr) : null) ??
        DateTime.now();

    entries.add(
      PlatformSavedFile(
        fileName: fileName,
        path: 'web://$fileName',
        sizeBytes: bytes.length,
        modifiedAt: modAt,
        existsReader: () async => true,
        bytesReader: () async => bytes,
      ),
    );
  }

  entries.sort((a, b) => b.modifiedAt.compareTo(a.modifiedAt));
  return entries;
}

Future<void> shareSavedFile({
  required PlatformSavedFile file,
  required String mimeType,
  required String text,
}) async {
  final bytes = await file.readAsBytes();
  _triggerBrowserDownload(
    fileName: file.fileName,
    bytes: bytes,
    mimeType: mimeType,
  );
}

Future<Uint8List?> readOptionalLocalFileBytes(String? path) async => null;

Widget? buildOptionalLocalImage(String? path, {required double size}) => null;
