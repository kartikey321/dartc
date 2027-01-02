// A button that goes through what an app does with a network, against
// server.py on this Mac. What comes of each is shown and printed. With SPIN set
// in the environment, a spinner turns meanwhile, so that replies come in while
// frames are drawn.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';

void main() => runApp(
  const MaterialApp(debugShowCheckedModeBanner: false, home: Fetching()),
);

class Fetching extends StatefulWidget {
  const Fetching({super.key});

  @override
  State<Fetching> createState() => _FetchingState();
}

class _FetchingState extends State<Fetching> {
  final lines = <String>[];
  var busy = false, withPicture = false;
  final watch = Stopwatch();

  void note(String line) {
    print('${watch.elapsedMilliseconds} ms: $line');
    setState(() => lines.add(line));
  }

  Future<void> attempt(String name, Future<String> Function() action) async {
    try {
      note('$name: ${await action()}');
    } catch (error) {
      note('$name failed: $error');
    }
  }

  Future<void> fetch() async {
    watch.start();
    setState(() => busy = true);
    final client = HttpClient()
      // For the certificate that server.py made, and no other.
      ..badCertificateCallback = (certificate, host, port) => port == 8443;
    Future<String> get(String url) async {
      final response = await (await client.getUrl(Uri.parse(url))).close();
      return '${response.statusCode} ${await utf8.decodeStream(response)}';
    }

    // A number, and then a name, which has to be looked up first.
    await attempt('number', () => get('http://127.0.0.1:8765/'));
    await attempt('name', () => get('http://localhost:8765/'));
    await attempt('large', () async {
      final request = await client.getUrl(
        Uri.parse('http://127.0.0.1:8765/big'),
      );
      var length = 0;
      await for (final part in await request.close()) {
        length += part.length;
      }
      return '$length bytes';
    });
    await attempt('nobody', () => get('http://127.0.0.1:8766/'));
    await attempt('own certificate', () => get('https://localhost:8443/'));
    // The certificate has to pass with whom the system trusts.
    await attempt('public site', () async {
      final request = await client.getUrl(Uri.parse('https://example.com/'));
      final response = await request.close();
      await response.drain<void>();
      return '${response.statusCode}';
    });
    await attempt('web socket', () async {
      final socket = await WebSocket.connect('ws://127.0.0.1:8765/socket');
      final messages = StringBuffer();
      var count = 0;
      await for (final message in socket) {
        messages.write('$message; ');
        if (++count == 1) socket.add('a message of the app');
        if (count == 2) await socket.close();
      }
      return '$messages${socket.closeCode}';
    });
    client.close();
    setState(() {
      busy = false;
      withPicture = true;
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Stack(
      children: [
        // The window's scripted click is at (200, 116).
        Positioned(
          left: 100,
          top: 96,
          width: 200,
          height: 40,
          child: ElevatedButton(onPressed: fetch, child: const Text('Fetch')),
        ),
        if (busy && Platform.environment.containsKey('SPIN'))
          const Positioned(
            left: 330,
            top: 100,
            child: CircularProgressIndicator(),
          ),
        Positioned(
          left: 12,
          top: 150,
          width: 376,
          child: Text(lines.join('\n'), style: const TextStyle(fontSize: 11)),
        ),
        if (withPicture)
          Positioned(
            left: 80,
            top: 440,
            child: Image.network(
              'http://127.0.0.1:8765/picture.png',
              frameBuilder: (context, child, frame, synchronously) {
                if (frame != null) {
                  print('${watch.elapsedMilliseconds} ms: picture decoded');
                }
                return child;
              },
              errorBuilder: (context, error, trace) {
                print('picture failed: $error');
                return const Text('picture failed');
              },
            ),
          ),
      ],
    ),
  );
}
