"""Petite application du campus : dit son nom et qui est connecte."""
import html, os
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

NAME = os.environ.get("APP_NAME", "app")
TITLE, TEXT = {
    "LMS": ("Cours en ligne", "Supports de cours et devoirs."),
    "Teaching": ("Espace enseignants", "Ressources réservées aux enseignants."),
    "Records": ("Dossiers étudiants", "Chaque étudiant voit seulement son dossier."),
    "Finance": ("Finance", "Réservée au personnel administratif, de 7 h à 20 h."),
    "Netmgmt": ("Gestion du réseau", "Réservée aux administrateurs IT."),
}.get(NAME, (NAME, "Application du campus."))

PAGE = """<!DOCTYPE html>
<html lang="fr">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>{title} - Campus</title>
<style>
* {{ box-sizing: border-box; }}
body {{ margin: 0; background: #fff; color: #333; font: 16px/1.5 system-ui, "Segoe UI", sans-serif; }}
header {{ display: flex; justify-content: space-between; gap: 16px; padding: 16px 24px; background: #f4f4f4; border-bottom: 1px solid #ddd; }}
main {{ max-width: 640px; margin: 56px auto; padding: 0 24px; }}
h1 {{ margin: 0 0 4px; font-size: 32px; font-weight: 600; color: #222; }}
.text {{ margin: 0 0 32px; color: #666; }}
dl {{ margin: 0; border: 1px solid #ddd; border-radius: 8px; }}
dl div {{ display: flex; gap: 16px; padding: 14px 20px; }}
dl div + div {{ border-top: 1px solid #eee; }}
dt {{ width: 120px; flex: none; color: #666; }}
dd {{ margin: 0; font-weight: 600; overflow-wrap: anywhere; }}
a {{ color: #444; }}
a:hover {{ color: #000; }}
</style>
</head>
<body>
<header><strong>Campus</strong><a href="/signout">Se déconnecter</a></header>
<main>
<h1>{title}</h1>
<p class="text">{text}</p>
<dl>
<div><dt>Application</dt><dd>{name}</dd></div>
<div><dt>Utilisateur</dt><dd>{user}</dd></div>
<div><dt>Page</dt><dd>{path}</dd></div>
</dl>
</main>
</body>
</html>
"""


class App(BaseHTTPRequestHandler):
    def do_GET(self):
        # Le nom vient d'Envoy. html.escape empeche d'injecter du code dans la page.
        body = PAGE.format(title=TITLE, text=TEXT, name=html.escape(NAME),
                           user=html.escape(self.headers.get("x-campus-user", "inconnu")),
                           path=html.escape(self.path.split("?")[0])).encode()
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)


ThreadingHTTPServer(("0.0.0.0", int(os.environ.get("PORT", "8000"))), App).serve_forever()
