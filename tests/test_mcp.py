"""Selbsttest des MCP-Servers über echtes stdio.  Start: python3 -m unittest discover tests"""
import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

SERVER = Path(__file__).resolve().parent.parent / "mcp" / "fee_mcp.py"


class McpTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        env = dict(os.environ, FEE_MANDATE_DIR=self.tmp.name)
        self.proc = subprocess.Popen([sys.executable, str(SERVER)], stdin=subprocess.PIPE,
                                     stdout=subprocess.PIPE, text=True, env=env)
        self.n = 0

    def tearDown(self):
        self.proc.stdin.close()
        self.proc.wait(5)
        self.proc.stdout.close()
        self.tmp.cleanup()

    def rpc(self, method, params=None):
        self.n += 1
        self.proc.stdin.write(json.dumps({"jsonrpc": "2.0", "id": self.n, "method": method,
                                          "params": params or {}}) + "\n")
        self.proc.stdin.flush()
        return json.loads(self.proc.stdout.readline())

    def call(self, tool, **args):
        return self.rpc("tools/call", {"name": tool, "arguments": args})["result"]

    def test_ablauf(self):
        init = self.rpc("initialize", {"protocolVersion": "2025-06-18"})["result"]
        self.assertEqual(init["serverInfo"]["name"], "fee")
        self.proc.stdin.write('{"jsonrpc":"2.0","method":"notifications/initialized"}\n')

        tools = {t["name"] for t in self.rpc("tools/list")["result"]["tools"]}
        self.assertEqual(tools, {"fee_inhalt", "fee_suche", "mandat_liste", "mandat_anlegen", "fristen_uebersicht"})

        self.assertIn("Kern-Instincts", self.call("fee_inhalt", name="regeln")["content"][0]["text"])
        self.assertIn("skills/01-gesetze-recherche", self.call("fee_inhalt")["content"][0]["text"])
        self.assertIn("§ 573c", self.call("fee_suche", begriff="573c")["content"][0]["text"])

        prompts = {p["name"] for p in self.rpc("prompts/list")["result"]["prompts"]}
        self.assertTrue({"fee", "mandant", "fee-mandatsaufnahme"} <= prompts)
        msg = self.rpc("prompts/get", {"name": "fee", "arguments": {"anliegen": "Mietkündigung"}})
        self.assertIn("Mietkündigung", msg["result"]["messages"][0]["content"]["text"])

        res = self.rpc("resources/list")["result"]["resources"]
        self.assertIn("fee://agents/fee-compliance", {r["uri"] for r in res})

        # Mandat anlegen, Pfad-Ausbruch abwehren, Fristen lesen
        out = self.call("mandat_anlegen", anzeigename="Herr Mustermann")["content"][0]["text"]
        self.assertIn("_M-001_Herr_Mustermann", out)
        self.call("mandat_anlegen", anzeigename="../../boese")
        ordner = sorted(Path(self.tmp.name).iterdir())
        self.assertEqual([o.name[11:] for o in ordner], ["M-001_Herr_Mustermann", "M-002_boese"])
        self.assertTrue(self.call("mandat_anlegen", anzeigename="///")["isError"])
        (ordner[0] / "fristen.md").write_text("| 31.12.2099 | Klagefrist | § 4 KSchG | Klage | offen |\n",
                                              encoding="utf-8")
        self.assertIn("31.12.2099", self.call("fristen_uebersicht")["content"][0]["text"])

        self.assertEqual(self.rpc("gibtsnicht")["error"]["code"], -32601)
        self.assertEqual(self.rpc("tools/call", {"name": "x"})["error"]["code"], -32602)


if __name__ == "__main__":
    unittest.main()
