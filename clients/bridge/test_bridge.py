"""Run with python3 -m unittest discover -s clients/bridge."""

import json
import os
import secrets
import socket
import ssl
import subprocess
import tempfile
import threading
import unittest
from pathlib import Path
from unittest.mock import patch

from scripts import bridge


class BridgeTests(unittest.TestCase):
    def test_paths(self):
        for name in ["/etc/passwd", "/tmp/mac-drop-invalid", "/tmp/../etc"]:
            with self.assertRaises(ValueError):
                bridge.temporary(name)
        with self.assertRaises(ValueError):
            bridge.download(__file__)

    def test_tls_auth(self):
        with tempfile.TemporaryDirectory() as tmp:
            key = str(Path(tmp) / "key")
            cert = str(Path(tmp) / "cert")
            subprocess.run(
                [
                    "openssl",
                    "req",
                    "-x509",
                    "-newkey",
                    "rsa:2048",
                    "-nodes",
                    "-days",
                    "1",
                    "-subj",
                    "/CN=localhost",
                    "-addext",
                    "subjectAltName=DNS:localhost",
                    "-keyout",
                    key,
                    "-out",
                    cert,
                ],
                check=True,
                stderr=subprocess.DEVNULL,
            )
            context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
            context.load_cert_chain(cert, key)
            client = ssl.create_default_context(cafile=cert)
            password = secrets.token_hex(16)
            with (
                patch.dict(os.environ, PASSWORD=password, CUSTOM_USER="test"),
                bridge.Server(("127.0.0.1", 0), bridge.Bridge) as server,
            ):
                server.context = context
                worker = threading.Thread(target=server.serve_forever, daemon=True)
                worker.start()
                try:
                    for value, expected in [("", b"NO\n"), (password, b"OK\n")]:
                        with (
                            socket.create_connection(
                                server.server_address, timeout=3
                            ) as raw,
                            client.wrap_socket(
                                raw, server_hostname="localhost"
                            ) as conn,
                        ):
                            conn.sendall(json.dumps(["test", value]).encode() + b"\n")
                            self.assertEqual(conn.makefile("rb").readline(8), expected)
                            if expected == b"OK\n":
                                conn.sendall(b'["unknown"]\n')
                                self.assertEqual(conn.recv(1), b"")
                finally:
                    server.shutdown()
                    worker.join()


if __name__ == "__main__":
    unittest.main()
