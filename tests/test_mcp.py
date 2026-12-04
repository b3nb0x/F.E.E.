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
        self.assertTrue(self.call("mandat_anlegen", anzeigename=123)["isError"])
        self.assertEqual(self.rpc("tools/call", {"name": "fee_inhalt", "arguments": "x"})["error"]["code"], -32603)
        self.assertEqual(self.rpc("ping")["result"], {})  # Server lebt noch
        self.assertEqual(self.rpc("tools/call", {"name": "x"})["error"]["code"], -32602)


class HttpTest(unittest.TestCase):
    TOKEN = "test-token-1234567890"

    def setUp(self):
        import socket
        with socket.socket() as so:
            so.bind(("127.0.0.1", 0))
            self.port = so.getsockname()[1]
        self.tmp = tempfile.TemporaryDirectory()
        env = dict(os.environ, FEE_MANDATE_DIR=self.tmp.name, FEE_TOKEN=self.TOKEN)
        self.proc = subprocess.Popen([sys.executable, str(SERVER), "--http", f"127.0.0.1:{self.port}"],
                                     env=env, stderr=subprocess.DEVNULL)
        import time
        for _ in range(50):
            try:
                self.get("/health")
                return
            except OSError:
                time.sleep(0.1)

    def tearDown(self):
        self.proc.terminate()
        self.proc.wait(5)
        self.tmp.cleanup()

    def get(self, pfad):
        import urllib.request
        return urllib.request.urlopen(f"http://127.0.0.1:{self.port}{pfad}", timeout=5)

    def post(self, daten, token=TOKEN, **kopf):
        import urllib.error
        import urllib.request
        req = urllib.request.Request(f"http://127.0.0.1:{self.port}/mcp", data=json.dumps(daten).encode(),
                                     headers={"Content-Type": "application/json",
                                              "Authorization": f"Bearer {token}", **kopf})
        try:
            with urllib.request.urlopen(req, timeout=5) as r:
                return r.status, r.read()
        except urllib.error.HTTPError as e:
            return e.code, e.read()

    def test_http(self):
        self.assertEqual(json.load(self.get("/health"))["status"], "ok")
        init = {"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {"protocolVersion": "2025-06-18"}}
        self.assertEqual(self.post(init, token="falsch")[0], 401)
        self.assertEqual(self.post(init, Origin="http://boese.example")[0], 403)
        code, body = self.post(init)
        self.assertEqual((code, json.loads(body)["result"]["serverInfo"]["name"]), (200, "fee"))
        self.assertEqual(self.post({"jsonrpc": "2.0", "method": "notifications/initialized"})[0], 202)
        code, body = self.post({"jsonrpc": "2.0", "id": 2, "method": "tools/call",
                                "params": {"name": "mandat_anlegen", "arguments": {"anzeigename": "Test"}}})
        self.assertIn("_M-001_Test", json.loads(body)["result"]["content"][0]["text"])

    def test_ohne_token_kein_start(self):
        env = dict(os.environ, FEE_TOKEN="")
        r = subprocess.run([sys.executable, str(SERVER), "--http", "127.0.0.1:0"], env=env,
                           capture_output=True, text=True, timeout=10)
        self.assertNotEqual(r.returncode, 0)


if __name__ == "__main__":
    unittest.main()
