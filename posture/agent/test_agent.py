"""Run with: python3 -m unittest -v   (needs only Python and openssl)"""
import os, subprocess, sys, tempfile, threading, time, unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "collector"))
import agent
import collector
import devices
from test_collector import GOOD, make_ca, make_cert

SECURITY = "Inst openssl [3.0.13-0ubuntu3.5] (3.0.13-0ubuntu3.6 Ubuntu:24.04/noble-updates, Ubuntu:24.04/noble-security [amd64])\n"
DEBIAN = "Inst openssl [3.0.15-1] (3.0.17-1 Debian-Security:12/stable-security [amd64])\n"
ORDINARY = "Inst gnupg2 [2.4.4-2ubuntu17.6] (2.4.4-2ubuntu17.7 Ubuntu:24.04/noble-updates [all])\n"


def command(output="", code=0):
    return mock.patch.object(agent.subprocess, "run",
                             return_value=subprocess.CompletedProcess([], code, stdout=output, stderr=""))


class ServiceTest(unittest.TestCase):
    def test_running(self):
        with command("active\n"):
            self.assertTrue(agent.service_running("firewalld"))

    def test_stopped_or_not_installed(self):
        for text in ("inactive\n", "failed\n", "activating\n", ""):
            with self.subTest(text), command(text, 3):
                self.assertFalse(agent.service_running("firewalld"))


class DiskTest(unittest.TestCase):
    """A small copy of /sys/dev/block: each disk knows its type and the disks under it."""

    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.sys = Path(tmp.name)

    def disk(self, name, uuid=None, under=()):
        d = self.sys / name
        (d / "slaves").mkdir(parents=True)
        if uuid:
            (d / "dm").mkdir()
            (d / "dm/uuid").write_text(uuid + "\n")
        for other in under:
            (d / "slaves" / other).symlink_to(self.sys / other)
        return d

    def test_plain_partition(self):
        self.assertFalse(agent.on_luks(self.disk("nvme0n1p3")))

    def test_lvm_without_encryption(self):       # Shino's laptop
        self.disk("nvme0n1p3")
        self.assertFalse(agent.on_luks(self.disk("dm-0", "LVM-abc", ["nvme0n1p3"])))

    def test_luks_file(self):                    # campus.img
        self.disk("loop0")
        self.assertTrue(agent.on_luks(self.disk("dm-1", "CRYPT-LUKS2-abc-campus", ["loop0"])))

    def test_lvm_on_luks(self):                  # full disk encryption of the Ubuntu installer
        self.disk("sda3")
        self.disk("dm-0", "CRYPT-LUKS2-abc-sda3_crypt", ["sda3"])
        self.assertTrue(agent.on_luks(self.disk("dm-1", "LVM-abc", ["dm-0"])))

    def test_one_plain_disk_is_enough_to_refuse(self):
        self.disk("sda3")
        self.disk("sdb1")
        self.disk("dm-0", "CRYPT-LUKS2-abc-x", ["sda3"])
        self.assertFalse(agent.on_luks(self.disk("dm-1", "LVM-abc", ["dm-0", "sdb1"])))

    def test_encryption_with_a_key_nobody_keeps_is_not_luks(self):
        self.assertFalse(agent.on_luks(self.disk("dm-3", "CRYPT-PLAIN-swap")))

    def test_unknown_disk(self):
        self.assertFalse(agent.on_luks(self.sys / "missing"))


class UpdatesTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.lists = Path(tmp.name)
        for patch in (mock.patch.object(agent, "APT_REFRESHED", [str(self.lists), "/missing"]),):
            patch.start()
            self.addCleanup(patch.stop)

    def test_nothing_to_install(self):
        with command("Reading package lists...\n"):
            self.assertTrue(agent.security_updates_done())

    def test_ordinary_updates_do_not_count(self):
        with command(ORDINARY):
            self.assertTrue(agent.security_updates_done())

    def test_security_update_waiting(self):
        for line in (SECURITY, DEBIAN):
            with self.subTest(line), command(ORDINARY + line):
                self.assertFalse(agent.security_updates_done())

    def test_apt_fails(self):
        with command("", 100):
            self.assertFalse(agent.security_updates_done())

    def test_old_package_lists_prove_nothing(self):
        old = time.time() - 8 * 86400
        os.utime(self.lists, (old, old))
        with command(""):
            self.assertFalse(agent.security_updates_done())


class HealthTest(unittest.TestCase):
    def test_same_fields_as_the_collector(self):
        self.assertEqual(set(agent.checks("/")), set(collector.HEALTH))

    def test_a_check_that_breaks_counts_as_false(self):
        def broken():
            raise OSError("no such command")
        self.assertEqual(agent.run_checks({"a": broken, "b": lambda: True}), {"a": False, "b": True})

    def test_only_a_real_true_counts(self):
        self.assertEqual(agent.run_checks({"a": lambda: "active"}), {"a": False})

    def test_slow_check_is_remembered_then_repeated(self):
        clock, calls = [0], []
        check = agent.remember(lambda: calls.append(1) or True, 600, lambda: clock[0])
        self.assertTrue(check() and check())
        self.assertEqual(len(calls), 1)
        clock[0] = 601
        check()
        self.assertEqual(len(calls), 2)

    def test_a_failed_slow_check_is_not_remembered(self):
        answers = [False, True]
        check = agent.remember(lambda: answers.pop(0), 600, lambda: 0)
        self.assertEqual([check(), check()], [False, True])


class SendTest(unittest.TestCase):
    """The agent against the real collector."""

    @classmethod
    def setUpClass(cls):
        cls.tmp = tempfile.TemporaryDirectory()
        cls.addClassCleanup(cls.tmp.cleanup)
        d = cls.d = cls.tmp.name
        make_ca(d, "ca")
        make_ca(d, "foreign")
        make_cert(d, "server", "ca", "DNS:posture.campus.internal")
        make_cert(d, "wrongname", "ca", "DNS:lms.campus.internal")
        make_cert(d, "impostor", "foreign", "DNS:posture.campus.internal")
        make_cert(d, "admin", "ca", "URI:urn:campus:device:ADMIN-PC-01")
        make_cert(d, "unknown", "ca", "URI:urn:campus:device:NEW-PC-99")
        devices.register(f"{d}/devices.json", "ADMIN-PC-01", "admin01")

    def start(self, server="server"):
        self.state = collector.State(f"{self.d}/devices.json")
        s = collector.make_server(("127.0.0.1", 0), self.state, f"{self.d}/{server}.crt",
                                  f"{self.d}/{server}.key", f"{self.d}/ca.crt", lambda **e: None)
        threading.Thread(target=s.serve_forever, daemon=True).start()
        self.addCleanup(s.server_close)
        self.addCleanup(s.shutdown)
        return s.server_address[1]

    def send(self, port, cert="admin", health=GOOD):
        return agent.send(health, "posture.campus.internal", port, f"{self.d}/{cert}.crt",
                          f"{self.d}/{cert}.key", f"{self.d}/ca.crt", address="127.0.0.1")

    def test_report_is_recorded(self):
        self.assertEqual(self.send(self.start(), health={**GOOD, "firewall_enabled": False}), 204)
        record = self.state.document()["ADMIN-PC-01"]
        self.assertFalse(record["firewall_enabled"])
        self.assertTrue(record["updates_ok"])

    def test_unregistered_device(self):
        self.assertEqual(self.send(self.start(), "unknown"), 403)

    def test_impostor_or_wrong_name_gets_nothing(self):
        for server in ("impostor", "wrongname"):
            with self.subTest(server):
                port = self.start(server)
                with self.assertRaises(agent.ssl.SSLCertVerificationError):
                    self.send(port)
                self.assertEqual(self.state.reports, {})

    def test_collector_down_is_logged_and_the_agent_goes_on(self):
        def refuse(health):
            raise ConnectionRefusedError("down")
        lines = []
        report = agent.Reporter({"a": lambda: True}, refuse, lambda **e: lines.append(e))
        report.once()
        report.once()
        self.assertEqual(len(lines), 1, "the same problem is logged once, not every 30 s")
        report.send = lambda health: 204
        report.once()
        self.assertEqual(lines[-1]["result"], "accepted")


if __name__ == "__main__":
    unittest.main()
