import 'dart:convert';
import 'dart:typed_data';

/// Representasi berkas lintas platform (File lokal di Android/Desktop & Blob/Storage di Web).
class PlatformSavedFile {
  const PlatformSavedFile({
    required this.fileName,
    required this.path,
    required this.sizeBytes,
    required this.modifiedAt,
    required this._existsReader,
    required this._bytesReader,
  });

  final String fileName;
  final String path;
  final int sizeBytes;
  final DateTime modifiedAt;
  final Future<bool> Function() _existsReader;
  final Future<Uint8List> Function() _bytesReader;

  Uri get uri => Uri(path: fileName);

  Future<bool> exists() => _existsReader();

  Future<Uint8List> readAsBytes() => _bytesReader();

  Future<String> readAsString() async => utf8.decode(await _bytesReader());
}
