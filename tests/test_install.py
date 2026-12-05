"""Installer-Tests: Update/Neuinstallation dürfen Mandats- und Memory-Daten nie löschen.

Läuft offline: FEE_SOURCE_DIR zeigt auf diesen Checkout statt auf GitHub.
Start: python3 -m unittest discover tests
"""
import os
import subprocess
import tempfile
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
INSTALL = REPO / "install.sh"


class InstallerTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.home = Path(self.tmp.name)
        (self.home / ".vibe").mkdir()
        # nur System-PATH: keine echten claude/codex/hermes-CLIs anfassen
        self.env = {"HOME": str(self.home), "PATH": "/usr/bin:/bin",
                    "FEE_SOURCE_DIR": str(REPO), "TMPDIR": str(self.home / "tmp")}
        (self.home / "tmp").mkdir()
        self.dest = self.home / ".vibe" / "skills" / "fee"

    def tearDown(self):
        self.tmp.cleanup()

    def run_installer(self, *args, ok=True):
        r = subprocess.run(["sh", str(INSTALL), "--agent", "vibe", *args], env=self.env,
                           capture_output=True, text=True, timeout=60)
        if ok:
            self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        return r

    def _user_data(self):
        mem = self.dest / "memory"
        (mem / "mmandate" / "2026-01-01_M-001_Test").mkdir(parents=True)
        (mem / "mmandate" / "2026-01-01_M-001_Test" / "MANDAT.md").write_text("Mandant: Test\n")
        (mem / "fee-memory.md").write_text("eigene Notiz\n")
        (mem / "mmandate" / "_registry.md").write_text("| M-001 | aktiv |\n")

    def _assert_user_data(self):
        mem = self.dest / "memory"
        self.assertEqual((mem / "mmandate" / "2026-01-01_M-001_Test" / "MANDAT.md").read_text(),
                         "Mandant: Test\n")
        self.assertEqual((mem / "fee-memory.md").read_text(), "eigene Notiz\n")
        self.assertEqual((mem / "mmandate" / "_registry.md").read_text(), "| M-001 | aktiv |\n")

    def test_install_without_deps_exits_zero(self):
        r = self.run_installer()
        self.assertTrue((self.dest / "mcp" / "fee_mcp.py").is_file())
        self.assertIn("F.E.E. installiert", r.stdout)

    def test_update_keeps_memory_and_mandates(self):
        self.run_installer()
        self._user_data()
        self.run_installer("--update")
        self._assert_user_data()
        # Code wird trotzdem erneuert
        self.assertTrue((self.dest / "mcp" / "fee_mcp.py").is_file())

    def test_update_adds_new_templates_without_overwriting(self):
        self.run_installer()
        self._user_data()
        (self.dest / "memory" / "mmandate" / "vorlage-fristen.md").unlink()
        self.run_installer("--update")
        self.assertTrue((self.dest / "memory" / "mmandate" / "vorlage-fristen.md").is_file())
        self._assert_user_data()

    def test_reinstall_keeps_memory(self):
        self.run_installer()
        self._user_data()
        self.run_installer()
        self._assert_user_data()

    def test_uninstall_backs_up_memory(self):
        self.run_installer()
        self._user_data()
        r = self.run_installer("--uninstall")
        self.assertFalse(self.dest.exists())
        backups = list((self.home / "FEE-Backup").glob("*/mmandate/2026-01-01_M-001_Test/MANDAT.md"))
        self.assertEqual(len(backups), 1, r.stdout)
        self.assertIn("FEE-Backup", r.stdout)

    def test_no_temp_dir_left_behind(self):
        self.run_installer()
        self.assertEqual(list((self.home / "tmp").iterdir()), [])


class RepoHygieneTest(unittest.TestCase):
    def test_mandate_folders_are_git_ignored(self):
        r = subprocess.run(["git", "check-ignore", "-q",
                            "memory/mmandate/2026-01-01_M-001_Test/MANDAT.md"], cwd=REPO)
        self.assertEqual(r.returncode, 0, "Mandatsordner würden committet")
        r = subprocess.run(["git", "check-ignore", "-q", "memory/mmandate/vorlage-mandat.md"],
                           cwd=REPO)
        self.assertEqual(r.returncode, 1, "Vorlagen müssen versioniert bleiben")

    def test_compose_binds_localhost_by_default(self):
        self.assertIn("${FEE_BIND:-127.0.0.1}", (REPO / "docker-compose.yml").read_text())


if __name__ == "__main__":
    unittest.main()
