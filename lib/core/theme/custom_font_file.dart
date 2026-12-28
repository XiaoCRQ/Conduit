import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

typedef CustomFont = ({String hash, String name});

Future<({String hash, Uint8List bytes})> readCustomFont(String path) async {
  final file = await File(path).open();
  final Uint8List bytes;
  try {
    final length = await file.length();
    if (length < 12 || length > 32 * 1024 * 1024) {
      throw const FormatException('Invalid font size');
    }
    bytes = await file.read(length);
    if (bytes.length != length) throw const FormatException('Short font read');
  } finally {
    await file.close();
  }

  // FontLoader can silently fall back for malformed data. Check the sfnt directory first.
  final data = ByteData.sublistView(bytes);
  final signature = data.getUint32(0);
  final count = data.getUint16(4);
  if ((signature != 0x00010000 && signature != 0x4f54544f) ||
      12 + count * 16 > bytes.length) {
    throw const FormatException('Invalid TTF/OTF header');
  }
  const minimum = {
    'head': 54, 'cmap': 12, 'maxp': 6, 'hhea': 36, 'hmtx': 4, 'name': 6,
  };
  final tables = <String>{};
  for (var i = 0; i < count; i++) {
    final entry = 12 + i * 16;
    final offset = data.getUint32(entry + 8);
    final size = data.getUint32(entry + 12);
    if (offset + size > bytes.length || offset < 12 + count * 16) {
      throw const FormatException('Invalid font table');
    }
    final tag = String.fromCharCodes(bytes, entry, entry + 4);
    if (size < (minimum[tag] ?? 0) ||
        (tag == 'head' && data.getUint32(offset + 12) != 0x5f0f3cf5)) {
      throw const FormatException('Malformed font table');
    }
    if (size > 0) tables.add(tag);
  }
  if (!tables.containsAll(minimum.keys) ||
      !tables.any(const {'glyf', 'CFF ', 'CFF2'}.contains)) {
    throw const FormatException('Missing font tables');
  }
  return (hash: sha256.convert(bytes).toString(), bytes: bytes);
}
