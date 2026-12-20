#!/usr/bin/env python3
"""The pages' scripts must parse: one syntax error stops a whole page. Needs Node.js (apt install nodejs)."""
import json
import re
import shutil
import subprocess
import tempfile
import threading
import unittest
from pathlib import Path
from unittest import mock
import web

HERE = Path(__file__).resolve().parent


@unittest.skipUnless(shutil.which("node"), "needs Node.js: sudo apt install nodejs")
class Pages(unittest.TestCase):
    def test_scripts_parse(self):
        for page in ("web.html", "df.html"):
            scripts = re.findall(r"<script>(.*?)</script>", (HERE / page).read_text(), re.S)
            self.assertTrue(scripts, page)
            for i, js in enumerate(scripts):
                with tempfile.NamedTemporaryFile("w", suffix=".js") as f:
                    f.write(js)
                    f.flush()
                    got = subprocess.run(["node", "--check", f.name], capture_output=True, text=True)
                    self.assertEqual(got.returncode, 0, f"{page} script {i + 1}:\n{got.stderr}")

    def test_lends_its_clock(self):
        part = re.search(r"  if \(s\.clock_ok === false.*?\n  }\n", (HERE / "web.html").read_text(), re.S).group()
        js = """let clockSent = false, sent = []; const ids = {}, $ = i => ids[i] ??= { hidden: true, textContent: "" }, loadData = () => {};
            const api = async (p, b) => { sent.push(p); if (Math.abs(b.now - Date.now()) > 500) throw "wrong time"; if (refuse) throw "refused"; };
            function look(ok, off) { const s = { clock_ok: ok, now: Date.now() + off * 1000 };\n""" + part + """}
            let refuse = false; look(true, 900); look(false, 1); look(undefined, 900);
            const none = sent.length; look(false, -900); look(false, -900);
            setTimeout(() => { const quiet = $("clockOff").hidden; clockSent = false; refuse = true; look(false, 900);
              setTimeout(() => { console.log(JSON.stringify([none, sent, quiet, $("clockOff").hidden, $("clockOff").textContent])); process.exit(); }, 50); }, 50);"""
        got = subprocess.run(["node", "-e", js], capture_output=True, text=True)
        none, sent, quiet, hidden, text = json.loads(got.stdout or got.stderr)
        self.assertEqual((none, sent, quiet, hidden), (0, ["/api/clock"] * 2, True, False))
        self.assertIn("off by about 15 min", text)

    def test_shut_down(self):
        """Asks first, then says when it is off; both pages, through the next start and a failure."""
        for page, where, gone in (("web.html", "status", "Offline"), ("df.html", "offNote", "")):
            text = (HERE / page).read_text()
            click = re.search(r'\$\("off"\)\.onclick = .*?\n};\n', text, re.S).group()
            says = re.search(r"const offText = .*?\n", text).group()
            look = re.search(r'catch \{ (?:\$\("status"\)|if \(!off\) fail).*?\n  if \(off\) \{.*?\n  }\n', text, re.S).group()
            show = '$("status").textContent = off ? offText() : offFailed ? "Shutdown failed" : "Idle";' if page == "web.html" else ""
            js = """const ids = {}, $ = i => ids[i] ??= { textContent: "", replaceChildren(e) { this.textContent = e; } }, fail = () => {};
                const item = (c, t) => t; let off = null, offFailed = false, yes = false, up = true, sent = [], now = 1e12; Date.now = () => now;
                const confirm = () => yes, api = async (p, b) => { if (!up) throw "gone"; if (b) sent.push(p); return {}; };\n""" + says + """
                async function look() { let s; try { s = await api("/api/status"); }\n""" + look + show + """}
                const loadStatus = look, poll = look;\n""" + click + """
                const at = async s => { now += s * 1000; await look(); return $("%s").textContent; };
                (async () => {
                  await $("off").onclick(); const refused = sent.length; yes = true;
                  await $("off").onclick(); const said = [await at(3)];
                  up = false; said.push(await at(3), await at(18)); up = true; said.push(await at(60));
                  await $("off").onclick(); let stuck; for (let i = 0; i < 15; i++) stuck = await at(3);
                  up = false; off = null; $("%s").textContent = ""; const lost = await at(3);
                  console.log(JSON.stringify({ refused, sent, said, stuck, lost }));
                })();""" % (where, where)
            got = subprocess.run(["node", "-e", js], capture_output=True, text=True)
            out = json.loads(got.stdout or got.stderr)
            self.assertEqual((out["refused"], out["sent"]), (0, ["/api/shutdown"] * 2))
            self.assertEqual(out["said"], ["Shutting down…", "Shutting down…", "Off", "Idle" if page == "web.html" else ""])
            self.assertEqual((out["stuck"], out["lost"]), ("Shutdown failed", gone))

    def test_keeps_feeding_atak(self):
        """Both pages tell the app whether to go on while ATAK is in front, and with the compass or not."""
        for page in ("web.html", "df.html"):
            line = re.search(r"if \(window\.LoraApp && LoraApp\.background\).*?;", (HERE / page).read_text()).group()
            js = """const told = []; const window = { LoraApp: { background: (...a) => told.push(a) } }, LoraApp = window.LoraApp;
                const kept = {}, localStorage = { getItem: k => kept[k] ?? null };
                for (const [atak, compass] of [[true, null], [true, "1"], [false, "1"]]) { const s = { atak }; kept.compass = compass; """ + line + """ }
                console.log(JSON.stringify(told));"""
            got = subprocess.run(["node", "-e", js], capture_output=True, text=True)
            self.assertEqual(json.loads(got.stdout or got.stderr), [[True, False], [True, True], [False, True]])

    def run_df(self, *args, **server):
        """What Planchette shows before, during and after a pretend hunt."""
        with tempfile.TemporaryDirectory() as root, \
                mock.patch("cot.EVERYONE", ("239.2.3.1", 16969)), mock.patch("cot.DIRECT", 14242):      # no real ATAK
            s = web.Server(("127.0.0.1", 0), Path(root), demo=True, **server)
            threading.Thread(target=s.serve_forever, daemon=True).start()
            try:
                got = subprocess.run(["node", str(HERE / "test_df_page.js"), f"http://127.0.0.1:{s.server_address[1]}", *args],
                                     capture_output=True, text=True, timeout=60)
            finally:
                s.close()
                s.shutdown()
                s.server_close()
        self.assertEqual(got.returncode, 0, got.stderr)
        out = json.loads(got.stdout)
        self.assertEqual([out[k]["error"] for k in ("before", "running", "stopped")], ["", "", ""])
        self.assertEqual([out[k]["go"] for k in ("before", "running", "stopped")], ["DF", "Stop", "DF"])
        return out

    def test_line_of_bearing(self):
        array = {"shape": "circle", "size": 0.1}
        for phone in ((), ("30",)):
            out = self.run_df(*phone, radio="kraken", array=array)
            now = out["running"]
            self.assertEqual(now["cards"], ["lobCard"])          # a compass reports, so no facing to type
            self.assertEqual(now["following"], "906.875 MHz, 250 kHz, SF11")
            self.assertRegex(now["turn"], r"^(\d+° (left|right)|Straight ahead|Behind you)$")
            self.assertRegex(now["note"], r"^LOB \d{3}° relative, \d{3}° true \([NESW]+\), heard \d+ s ago$")
            self.assertEqual("Mount the phone" in now["turnNote"], bool(phone))
            self.assertEqual(out["saved"]["rows"], 2)             # the heading row and the bearing
            self.assertEqual(out["atak"][:2], [[False, ""], [True, ""]])
            self.assertEqual(out["atak"][2][0], True)
            self.assertEqual(out["atak"][2][1], "ATAK: no compass, line assumes 090° true")

    def test_turning_an_antenna(self):
        out = self.run_df(radio="rtlsdr")
        self.assertEqual(out["running"]["cards"], ["pointCard", "spotCard"])


if __name__ == "__main__":
    unittest.main()
