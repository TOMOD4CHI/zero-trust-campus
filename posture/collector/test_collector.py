"""Run with: python3 -m unittest -v   (needs only Python and openssl)"""
import http.client, json, os, socket, ssl, subprocess, tempfile, threading, time, unittest
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path

import collector
import devices

GOOD = {"firewall_enabled": True, "disk_encrypted": True, "security_agent_running": True, "updates_ok": True}


def openssl(*args):
    subprocess.run(["openssl", *args], check=True, capture_output=True)


def make_ca(d, name):
    openssl("req", "-x509", "-newkey", "ec", "-pkeyopt", "ec_paramgen_curve:P-256", "-nodes", "-days", "2",
            "-keyout", f"{d}/{name}.key", "-out", f"{d}/{name}.crt", "-subj", f"/CN={name}",
            "-addext", "keyUsage=critical,keyCertSign,cRLSign")


def make_cert(d, name, ca, san):
    openssl("req", "-new", "-newkey", "ec", "-pkeyopt", "ec_paramgen_curve:P-256", "-nodes",
            "-keyout", f"{d}/{name}.key", "-out", f"{d}/{name}.csr", "-subj", f"/CN={name}",
            "-addext", f"subjectAltName={san}")
    Path(d, f"{name}.ext").write_text("authorityKeyIdentifier=keyid\n")  # Python 3.13 insists on it
    openssl("x509", "-req", "-in", f"{d}/{name}.csr", "-CA", f"{d}/{ca}.crt", "-CAkey", f"{d}/{ca}.key",
            "-copy_extensions", "copy", "-days", "2", "-out", f"{d}/{name}.crt",
            "-extfile", f"{d}/{name}.ext")


class FakeOPA(BaseHTTPRequestHandler):
    data = None

    def do_PUT(self):
        FakeOPA.data = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        self.send_response(204)
        self.end_headers()

    def log_message(self, *a):
        pass


class CollectorTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.tmp = tempfile.TemporaryDirectory()
        d = cls.d = cls.tmp.name
        make_ca(d, "ca")
        make_ca(d, "foreign")
        make_cert(d, "server", "ca", "DNS:posture.campus.internal")
        make_cert(d, "admin", "ca", "URI:urn:campus:device:ADMIN-PC-01")
        make_cert(d, "student", "ca", "URI:urn:campus:device:STU-PC-01")
        make_cert(d, "unknown", "ca", "URI:urn:campus:device:NEW-PC-99")
        make_cert(d, "fake", "foreign", "URI:urn:campus:device:ADMIN-PC-01")
        make_cert(d, "two", "ca", "URI:urn:campus:device:ADMIN-PC-01,URI:urn:campus:device:STU-PC-01")

    @classmethod
    def tearDownClass(cls):
        cls.tmp.cleanup()

    def setUp(self):
        self.registry = Path(self.d) / f"{self.id()}.json"
        devices.register(self.registry, "ADMIN-PC-01", "admin01")
        devices.register(self.registry, "STU-PC-01", "stu01")
        self.logs = []
        self.state = collector.State(self.registry)
        self.server = collector.make_server(("127.0.0.1", 0), self.state, f"{self.d}/server.crt",
                                            f"{self.d}/server.key", f"{self.d}/ca.crt",
                                            lambda **e: self.logs.append(e))
        threading.Thread(target=self.server.serve_forever, daemon=True).start()
        self.port = self.server.server_address[1]

    def tearDown(self):
        self.server.shutdown()
        self.server.server_close()

    def send(self, cert, body=GOOD, method="POST", path="/report"):
        ctx = ssl.create_default_context(cafile=f"{self.d}/ca.crt")
        ctx.check_hostname = False
        if cert:
            ctx.load_cert_chain(f"{self.d}/{cert}.crt", f"{self.d}/{cert}.key")
        c = http.client.HTTPSConnection("127.0.0.1", self.port, context=ctx, timeout=5)
        try:
            if method == "GET":
                body = b""
            c.request(method, path, body if isinstance(body, bytes) else json.dumps(body))
            return c.getresponse().status
        finally:
            c.close()

    def record(self, device):
        return self.state.document()[device]

    # --- who may report
    def test_good_report_is_recorded(self):
        self.assertEqual(self.send("admin"), 204)
        r = self.record("ADMIN-PC-01")
        self.assertEqual({k: r[k] for k in GOOD}, GOOD)
        self.assertEqual((r["owner"], r["revoked"], r["flagged"], r["ip"]), ("admin01", False, False, "127.0.0.1"))
        self.assertLess(abs(time.time() - collector.parse_time(r["last_seen"])), 5)

    def test_no_certificate_is_refused(self):
        with self.assertRaises((ssl.SSLError, ConnectionError, http.client.RemoteDisconnected)):
            self.send(None)

    def test_certificate_from_foreign_ca_is_refused(self):
        with self.assertRaises((ssl.SSLError, ConnectionError, http.client.RemoteDisconnected)):
            self.send("fake")
        self.assertEqual(self.record("ADMIN-PC-01")["last_seen"], collector.NEVER)

    def test_unregistered_device_is_refused(self):
        self.assertEqual(self.send("unknown"), 403)
        self.assertNotIn("NEW-PC-99", self.state.document())

    def test_server_certificate_is_not_a_device(self):
        self.assertEqual(self.send("server"), 403)

    def test_certificate_with_two_device_ids_is_refused(self):
        self.assertEqual(self.send("two"), 403)

    def test_revoked_device_is_refused(self):
        devices.change(self.registry, "ADMIN-PC-01", revoked=True)
        self.assertEqual(self.send("admin"), 403)
        self.assertTrue(self.record("ADMIN-PC-01")["revoked"])

    # --- what a report may say
    def test_device_cannot_report_for_another(self):
        self.assertEqual(self.send("student", {**GOOD, "device_id": "ADMIN-PC-01"}), 400)
        self.assertEqual(self.send("student"), 204)
        self.assertEqual(self.record("ADMIN-PC-01")["last_seen"], collector.NEVER)

    def test_device_cannot_set_its_owner_or_date(self):
        for extra in ({"owner": "admin01"}, {"last_seen": "2099-01-01T00:00:00Z"}, {"revoked": False}):
            self.assertEqual(self.send("student", {**GOOD, **extra}), 400)

    def test_bad_reports_are_refused(self):
        bad = [b"", b"not json", b"[]", b"\xff\xfe", {}, {**GOOD, "firewall_enabled": "true"},
               {**GOOD, "firewall_enabled": 1}, {**GOOD, "updates_ok": None}, b"[" * 3000, b" " * 5000]
        for body in bad:
            self.assertIn(self.send("admin", body), (400, 413), body)
        self.assertEqual(self.record("ADMIN-PC-01")["last_seen"], collector.NEVER)

    def test_only_post_report_exists(self):
        self.assertEqual(self.send("admin", path="/register"), 404)
        self.assertIn(self.send("admin", method="GET"), (404, 501))

    def test_unhealthy_report_replaces_healthy_one(self):
        self.send("admin")
        self.send("admin", {**GOOD, "firewall_enabled": False})
        self.assertFalse(self.record("ADMIN-PC-01")["firewall_enabled"])

    def test_silent_client_does_not_block_others(self):
        with socket.create_connection(("127.0.0.1", self.port)):
            time.sleep(0.2)
            self.assertEqual(self.send("admin"), 204)

    # --- registry and OPA
    def test_device_that_never_reported_is_known_but_unhealthy(self):
        r = self.record("ADMIN-PC-01")
        self.assertFalse(any(r[k] for k in GOOD))
        self.assertEqual(r["last_seen"], collector.NEVER)

    def test_unreadable_registry_keeps_last_good_state(self):
        devices.change(self.registry, "ADMIN-PC-01", revoked=True)
        self.assertTrue(self.record("ADMIN-PC-01")["revoked"])
        self.registry.write_text("{broken")
        self.assertTrue(self.record("ADMIN-PC-01")["revoked"])

    def test_registering_again_cannot_clear_a_revocation(self):
        devices.change(self.registry, "ADMIN-PC-01", revoked=True)
        with self.assertRaises(ValueError):
            devices.register(self.registry, "ADMIN-PC-01", "stu01")
        self.assertTrue(self.record("ADMIN-PC-01")["revoked"])

    def test_push_sends_whole_document_to_opa(self):
        opa = HTTPServer(("127.0.0.1", 0), FakeOPA)
        threading.Thread(target=opa.serve_forever, daemon=True).start()
        self.send("admin")
        collector.push(f"http://127.0.0.1:{opa.server_address[1]}", self.state.document())
        opa.shutdown()
        opa.server_close()
        self.assertEqual(FakeOPA.data, self.state.document())
        self.assertEqual(set(FakeOPA.data), {"ADMIN-PC-01", "STU-PC-01"})

    def test_refusals_are_logged_with_a_reason(self):
        self.send("unknown")
        self.assertEqual((self.logs[-1]["device"], self.logs[-1]["result"], self.logs[-1]["reason"]),
                         ("NEW-PC-99", "refused", "not registered"))


if __name__ == "__main__":
    unittest.main()
