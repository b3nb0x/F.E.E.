"""Restliche Befunde aus dem Repo-Audit: Dateirechte, halbe Mandate, Verbindungsgrenze,
Pseudonym-Hinweis, CI."""
import importlib.util
import os
import stat
import tempfile
import threading
import unittest
from pathlib import Path
from unittest import mock

REPO = Path(__file__).resolve().parent.parent
_spec = importlib.util.spec_from_file_location("fee_mcp", REPO / "mcp" / "fee_mcp.py")
fee_mcp = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(fee_mcp)


class MandatAnlegen(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        p = mock.patch.dict(os.environ, {"FEE_MANDATE_DIR": self.tmp.name})
        p.start()
        self.addCleanup(p.stop)

    def test_ordner_und_dateien_nur_fuer_den_eigentuemer(self):
        ordner = fee_mcp.mandat_anlegen("M-Test")
        self.assertEqual(stat.S_IMODE(ordner.stat().st_mode), 0o700)
        for unter in ("eingang", "dokumente", "notizen"):
            self.assertEqual(stat.S_IMODE((ordner / unter).stat().st_mode), 0o700)
        for datei in ("MANDAT.md", "fristen.md"):
            self.assertEqual(stat.S_IMODE((ordner / datei).stat().st_mode), 0o600)

    def test_fehlende_vorlage_hinterlaesst_kein_halbes_mandat(self):
        leer = tempfile.TemporaryDirectory()
        self.addCleanup(leer.cleanup)
        with mock.patch.object(fee_mcp, "ROOT", Path(leer.name)):
            with self.assertRaises(Exception):
                fee_mcp.mandat_anlegen("Kaputt")
        self.assertEqual(list(Path(self.tmp.name).iterdir()), [])
        # die Nummer ist nicht verbraucht
        self.assertIn("_M-001_", fee_mcp.mandat_anlegen("Danach").name)


class HttpGrenze(unittest.TestCase):
    def test_zu_viele_gleichzeitige_verbindungen_werden_abgewiesen(self):
        cls = fee_mcp.BegrenzterServer
        server = cls.__new__(cls)
        server._plaetze = threading.BoundedSemaphore(2)
        self.assertTrue(server.verify_request(None, None))
        self.assertTrue(server.verify_request(None, None))
        self.assertFalse(server.verify_request(None, None))   # dritte gleichzeitig: abgewiesen
        server._plaetze.release()
        self.assertTrue(server.verify_request(None, None))


class Datenschutz(unittest.TestCase):
    def test_werkzeug_empfiehlt_pseudonym_statt_klarname(self):
        text = (REPO / "mcp" / "fee_mcp.py").read_text(encoding="utf-8")
        self.assertNotIn("z. B. 'Herr Mustermann'", text)
        self.assertIn("Pseudonym", text)


class Ci(unittest.TestCase):
    def test_workflow_fuehrt_tests_und_shellcheck_aus(self):
        wf = (REPO / ".github" / "workflows" / "tests.yml").read_text(encoding="utf-8")
        self.assertIn("unittest discover tests", wf)
        self.assertIn("shellcheck", wf)
        self.assertIn("persist-credentials: false", wf)


if __name__ == "__main__":
    unittest.main()
