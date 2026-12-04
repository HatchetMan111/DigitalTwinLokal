#!/usr/bin/env python3
"""Statischer Server für DigitalTwinLokal – mit SharedArrayBuffer-Headern.

Godot-4-Web-Builds brauchen Cross-Origin-Opener-Policy und
Cross-Origin-Embedder-Policy, sonst startet die WASM-Engine nicht
(SharedArrayBuffer ist sonst gesperrt). Der Standard-http.server setzt
diese Header nicht – deshalb dieser kleine Server.

Zusätzlich: korrekte MIME-Types für .wasm/.pck, gzip für Textdateien,
Cache-Busting via ?v= wird ignoriert (kein Cache für .wasm/.pck).

Aufruf:
  python3 serve.py --dir /srv/digitaltwin --port 8000
"""
import argparse
import functools
import http.server
import mimetypes
import os
import socketserver
import sys

# Godot-spezifische Typen ergänzen
mimetypes.add_type("application/wasm", ".wasm")
mimetypes.add_type("application/octet-stream", ".pck")
mimetypes.add_type("application/javascript", ".js")
mimetypes.add_type("image/svg+xml", ".svg")
mimetypes.add_type("application/json", ".json")


class Handler(http.server.SimpleHTTPRequestHandler):
    """SimpleHTTPRequestHandler + COOP/COEP + sinnvolle Cache-Regeln."""

    def end_headers(self):
        # Pflicht für Godot-Web (SharedArrayBuffer)
        self.send_header("Cross-Origin-Opener-Policy", "same-origin")
        self.send_header("Cross-Origin-Embedder-Policy", "require-corp")
        self.send_header("Cross-Origin-Resource-Policy", "same-origin")
        # Godot-Assets dürfen aggressiv gecacht werden, HTML nicht
        path = self.path.split("?")[0].lower()
        # Godot-Builds ändern sich ohne Hash im Dateinamen – deshalb immer
        # revalidieren (no-cache), sonst zeigt der Browser alte Builds.
        if path.endswith((".html", ".htm", ".pck", ".wasm", ".js")) or path.endswith("/"):
            self.send_header("Cache-Control", "no-cache, must-revalidate")
        else:
            self.send_header("Cache-Control", "public, max-age=3600")
        super().end_headers()

    def log_message(self, fmt, *args):
        # Ruhiger loggen – nur Fehler
        if args and str(args[1]).startswith(("4", "5")):
            sys.stderr.write("%s - %s\n" % (self.address_string(), fmt % args))


class ThreadedServer(socketserver.ThreadingMixIn, socketserver.TCPServer):
    allow_reuse_address = True
    daemon_threads = True


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--dir", default=".", help="Wurzelverzeichnis")
    ap.add_argument("--port", type=int, default=8000)
    ap.add_argument("--bind", default="0.0.0.0")
    args = ap.parse_args()

    root = os.path.abspath(args.dir)
    if not os.path.isdir(root):
        sys.exit("Verzeichnis fehlt: " + root)

    handler = functools.partial(Handler, directory=root)
    with ThreadedServer((args.bind, args.port), handler) as httpd:
        print("Serving %s auf http://%s:%d/ (COOP/COEP aktiv)"
              % (root, args.bind, args.port), flush=True)
        try:
            httpd.serve_forever()
        except KeyboardInterrupt:
            pass


if __name__ == "__main__":
    main()
