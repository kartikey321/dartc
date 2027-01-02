// Takes the engine's image decoder through its steps, saying each.
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

void main() => runApp(
  const MaterialApp(debugShowCheckedModeBanner: false, home: Decoding()),
);

class Decoding extends StatefulWidget {
  const Decoding({super.key});

  @override
  State<Decoding> createState() => _DecodingState();
}

class _DecodingState extends State<Decoding> {
  ui.Image? image;

  Future<void> decode() async {
    try {
      final client = HttpClient();
      final request = await client.getUrl(
        Uri.parse('http://127.0.0.1:8765/picture.png'),
      );
      final bytes = BytesBuilder();
      await for (final part in await request.close()) {
        bytes.add(part);
      }
      client.close();
      final data = bytes.takeBytes();
      print('step: ${data.length} bytes');
      final buffer = await ui.ImmutableBuffer.fromUint8List(data);
      print('step: buffer of ${buffer.length}');
      final descriptor = await ui.ImageDescriptor.encoded(buffer);
      print('step: described ${descriptor.width}x${descriptor.height}');
      final codec = await descriptor.instantiateCodec();
      print('step: codec of ${codec.frameCount} frame');
      final frame = await codec.getNextFrame();
      print('step: frame ${frame.image.width}x${frame.image.height}');
      setState(() => image = frame.image);
    } catch (error, trace) {
      print('step failed: $error\n$trace');
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Stack(
      children: [
        Positioned(
          left: 100,
          top: 96,
          width: 200,
          height: 40,
          child: ElevatedButton(onPressed: decode, child: const Text('Decode')),
        ),
        if (image != null)
          Positioned(left: 80, top: 200, child: RawImage(image: image)),
      ],
    ),
  );
}
