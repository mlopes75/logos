import 'dart:typed_data';
import 'package:audioplayers/audioplayers.dart';

Future<Source> prepararFonteAudio(
    Uint8List Function(void _) gerarBytes,
    ) async {
  final bytes = gerarBytes(null);
  return BytesSource(bytes);
}

