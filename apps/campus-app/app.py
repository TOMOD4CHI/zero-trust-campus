"""Petite application du campus : dit son nom et qui est connecte."""
import html, os
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

NAME = os.environ.get("APP_NAME", "app")

class App(BaseHTTPRequestHandler):
    def do_GET(self):
        user = html.escape(self.headers.get("x-campus-user", "inconnu"))
        path = html.escape(self.path.split("?")[0])
        body = (f'<!DOCTYPE html><html lang="fr"><meta charset="utf-8"><title>{NAME}</title>'
                f'<body style="font-family:sans-serif;margin:3em"><h1>Application : {NAME}</h1>'
                f'<p>Utilisateur : <b>{user}</b></p><p>Page : {path}</p>'
                f'<p><a href="/signout">Se déconnecter</a></p></body></html>').encode()
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

ThreadingHTTPServer(("0.0.0.0", int(os.environ.get("PORT", "8000"))), App).serve_forever()
