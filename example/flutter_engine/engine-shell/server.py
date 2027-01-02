"""For network_app.dart. On 127.0.0.1, HTTP and a WebSocket on 8765 and HTTPS,
with a certificate of its own making, on 8443. It answers a second after it is
asked, so that the app has gone idle by then.
"""
import base64, hashlib, http.server, pathlib, ssl, struct, subprocess
import threading, time, zlib

HERE = pathlib.Path(__file__).resolve().parent


def picture():
    """A PNG of 240 by 120, so that nothing has to be downloaded."""
    width, height = 240, 120
    rows = b''.join(
        b'\0' + b''.join(bytes((x, 2 * y, 160)) for x in range(width))
        for y in range(height))

    def chunk(kind, data):
        return (struct.pack('>I', len(data)) + kind + data
                + struct.pack('>I', zlib.crc32(kind + data)))

    header = struct.pack('>IIBBBBB', width, height, 8, 2, 0, 0, 0)
    return (b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', header)
            + chunk(b'IDAT', zlib.compress(rows)) + chunk(b'IEND', b''))


class Answer(http.server.BaseHTTPRequestHandler):
    protocol_version = 'HTTP/1.1'

    def do_GET(self):
        print('asked', self.path, flush=True)
        if self.headers.get('upgrade', '').lower() == 'websocket':
            return self.socket_of_the_web()
        time.sleep(1)
        kind, body = 'text/plain; charset=utf-8', b'the server answered'
        if self.path == '/big':  # far more than one read takes
            body = b'x' * (8 << 20)
        elif self.path == '/picture.png':
            kind, body = 'image/png', picture()
        self.send_response(200)
        self.send_header('content-type', kind)
        self.send_header('content-length', str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    # Pushes a message unasked, then answers one message of the client.
    def socket_of_the_web(self):
        key = self.headers['sec-websocket-key']
        accept = base64.b64encode(hashlib.sha1(
            (key + '258EAFA5-E914-47DA-95CA-C5AB0DC85B11').encode()).digest())
        self.send_response(101)
        self.send_header('upgrade', 'websocket')
        self.send_header('connection', 'Upgrade')
        self.send_header('sec-websocket-accept', accept.decode())
        self.end_headers()

        def send(kind, data):  # of less than 126 bytes
            self.wfile.write(bytes((0x80 | kind, len(data))) + data)
            self.wfile.flush()

        def receive():
            first, second = self.rfile.read(2)
            length = second & 127
            mask = self.rfile.read(4)
            data = self.rfile.read(length)
            return first & 15, bytes(b ^ mask[i % 4] for i, b in enumerate(data))

        time.sleep(1)
        send(1, b'pushed by the server')
        _, data = receive()
        time.sleep(1)
        send(1, b'echo of ' + data)
        _, data = receive()  # the notice of the end
        send(8, data)
        self.close_connection = True

    def log_message(self, *args):
        pass


def certificate():
    folder = HERE / 'build/tls'
    cert, key = folder / 'cert.pem', folder / 'key.pem'
    if not cert.exists():
        folder.mkdir(parents=True, exist_ok=True)
        subprocess.run(
            ['openssl', 'req', '-x509', '-newkey', 'rsa:2048', '-nodes',
             '-keyout', str(key), '-out', str(cert), '-days', '30',
             '-subj', '/CN=localhost',
             '-addext', 'subjectAltName=DNS:localhost'],
            check=True, capture_output=True)
    context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    context.load_cert_chain(cert, key)
    return context


secure = http.server.ThreadingHTTPServer(('127.0.0.1', 8443), Answer)
secure.socket = certificate().wrap_socket(secure.socket, server_side=True)
threading.Thread(target=secure.serve_forever, daemon=True).start()
http.server.ThreadingHTTPServer(('127.0.0.1', 8765), Answer).serve_forever()
