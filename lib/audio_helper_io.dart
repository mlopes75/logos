import 'dart:io';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

Future<Source> prepararFonteAudio(
    Uint8List Function(void _) gerarBytesIsolate,
    ) async {
  final dir = await getTemporaryDirectory();
  final file = File('${dir.path}/logos_drone_136_v1.wav');

  if (!await file.exists()) {
    final bytes = await compute(gerarBytesIsolate, null);
    await file.writeAsBytes(bytes, flush: true);
  }

  return DeviceFileSource(file.path);
}
