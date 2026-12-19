#!/usr/bin/env python3
"""What is sent to ATAK: read back from the network the way ATAK receives it, and checked as its importers read it."""
import http.client
import json
import socket
import struct
import sys
import tempfile
import threading
import time
import unittest
import xml.etree.ElementTree as ET
from datetime import datetime, timedelta, timezone
from pathlib import Path
from unittest import mock
import cot
import web
from monitor import Store

NOW = datetime.now(timezone.utc)
ARRAY = {"shape": "circle", "size": 0.1}


def value(event, tag):
    return event.find(f"detail/{tag}").get("value")


class Cot(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.root = Path(self.tmp.name)
        for p in (mock.patch("cot.EVERYONE", ("239.2.3.1", 16969)), mock.patch("cot.DIRECT", 14242),
                  mock.patch("web.Server.feed", lambda s: None)):        # the test ticks itself, away from real ATAKs
            p.start()
            self.addCleanup(p.stop)
        self.server = web.Server(("127.0.0.1", 0), self.root, radio="kraken", array=ARRAY)
        self.feed, self.session = self.server.atak, self.server.session
        threading.Thread(target=self.server.serve_forever, daemon=True).start()

    def tearDown(self):
        self.server.close()
        self.server.shutdown()
        self.server.server_close()
        self.tmp.cleanup()

    def post(self, path, body):
        c = http.client.HTTPConnection("127.0.0.1", self.server.server_port, timeout=10)
        c.request("POST", path, json.dumps(body), {"Content-Type": "application/json"})
        r = c.getresponse()
        return r.status, json.loads(r.read())

    def add(self, node="!00000001", name="Ridge", hours=0, position=True, **at):
        store = Store(self.root, 100)
        contents = {"name": name, "position": {"lat": 40.0, "lon": -75.5, "precision_bits": 32, **at}} if position else {"name": name}
        store.db.execute("INSERT INTO detections(time, freq_hz, sf, bw, snr_db, node, heard, protocol, contents) VALUES(?,?,?,?,?,?,?,?,?)",
                         ((NOW - timedelta(hours=hours)).isoformat(), 906875000, 11, 250000, 9.6, node, node, "Meshtastic", json.dumps(contents)))
        store.db.commit()
        store.db.close()

    def follow(self, t=None, quality=9.0, **more):
        """As if a bearing had just been taken by a KrakenSDR facing 350 degrees, 30 degrees to its right."""
        self.server.following = self.feed.following = lambda: True
        self.session.begin(906.875, 250, 11, 40)
        self.session.doa.append({"t": t or time.time(), "bearing": 30.0, "quality": quality, "heading": 350.0, **more})

    def tick(self):
        self.feed.slow_at = -60
        return {e.get("uid"): e for e in map(ET.fromstring, self.feed.tick())}

    def test_nothing_until_switched_on(self):
        self.add()
        self.assertEqual(self.tick(), {})
        self.assertEqual(self.post("/api/atak", {"on": "yes"})[0], 400)
        self.assertEqual(self.post("/api/atak", {"on": True})[0], 200)
        self.assertEqual(len(self.feed.shown), 1)
        self.feed.close()
        again = cot.Feed(self.root, self.session, lambda: False)
        self.assertEqual((again.on, again.id), (True, self.feed.id))              # kept for the next start

    def test_nodes(self):
        self.add()
        self.add("!00000002", "Tom & <Jerry>\x07 \U0001F600", precision_bits=13)
        self.add("!00000003", "Yesterday", hours=5)
        self.add("!00000004", "No position", position=False)
        self.add("!00000005", "Nowhere", lat=0, lon=0)
        self.feed.on = True
        got = self.tick()
        self.assertEqual(set(got), {"silentvane-node-!00000001", "silentvane-node-!00000002"})
        a, b = got["silentvane-node-!00000001"], got["silentvane-node-!00000002"]
        self.assertEqual((a.get("type"), float(a.find("point").get("lat")), float(a.find("point").get("lon"))), ("a-u-G", 40.0, -75.5))
        self.assertEqual(b.find("detail/contact").get("callsign"), "Tom & <Jerry> \U0001F600")
        self.assertAlmostEqual(float(b.find("point").get("ce")), 2918, delta=5)
        self.assertIn("within about 2.9 km", b.find("detail/remarks").text)
        self.assertNotIn("within", a.find("detail/remarks").text)
        for k in ("time", "start", "stale"):
            self.assertRegex(a.get(k), r"^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d\.\d{3}Z$")
        self.assertGreater(a.get("stale"), a.get("start"))

    def test_line_of_bearing(self):
        self.feed.on, uid = True, f"silentvane-{self.feed.id}-lob"
        self.follow()
        self.assertEqual(self.tick(), {})                                        # where from is not known
        self.assertEqual(self.post("/api/phone", {"lat": 40.1, "lon": -75.2, "heading": 350})[1], {"atak": True})
        e = self.tick()[uid]
        self.assertEqual((e.get("type"), value(e, "bearing"), value(e, "range")), ("u-rb-a", "20.0", "5000.0"))
        self.assertEqual((e.find("point").get("lat"), e.find("point").get("lon")), ("40.1000000", "-75.2000000"))
        self.assertEqual(self.tick(), {})                                        # nothing new: not sent again yet
        self.follow(bearing=90.0)
        self.assertEqual(value(self.tick()[uid], "bearing"), "80.0")
        self.follow(t=time.time() - 700)                                         # too old: taken off, three times
        for _ in range(3):
            got = self.tick()[uid + "-gone"]
            self.assertEqual((got.get("type"), got.find("detail/link").get("uid"), got.find("detail/link").get("type")), ("t-x-d-d", uid, "u-rb-a"))
            self.assertIsNotNone(got.find("detail/__forcedelete"))
        self.assertEqual(self.tick(), {})
        self.follow(quality=1.0)                                                 # unclear: not shown
        self.assertEqual(self.tick(), {})

    def test_line_without_a_compass(self):
        self.feed.on, uid = True, f"silentvane-{self.feed.id}-lob"
        self.session.manual = (40.1, -75.2)
        self.server.following = self.feed.following = lambda: True
        self.session.begin(906.875, 250, 11, 40)
        report = {"t": time.time(), "level": 0, "peak": 0, "clipped": False, "gain": 40, "packets": [], "doa": None,
                  "bearings": [{"t": time.time(), "bearing": 30.0, "quality": 9.0}]}
        self.session.event(report)
        e = self.tick()[uid]
        self.assertEqual((value(e, "bearing"), value(e, "color")), ("30.0", str(cot.YELLOW)))
        self.assertIn("if facing 000°", e.find("detail/contact").get("callsign"))
        self.assertEqual(self.post("/api/df/facing", {"heading": 450})[0], 200)
        e = self.tick()[uid]
        self.assertEqual(value(e, "bearing"), "120.0")
        self.assertIn("face 090° true", e.find("detail/remarks").text)
        self.assertEqual(self.session.state()["facing"], 90)
        self.session.manual = (41.0, -75.0)                                      # walked on: the line stays where it was taken
        self.assertEqual(self.tick(), {})
        self.session.turned(350)                                                 # with a compass: red, and no "if"
        self.session.event({**report, "bearings": [{"t": time.time(), "bearing": 30.0, "quality": 9.0}]})
        e = self.tick()[uid]
        self.assertEqual((value(e, "bearing"), value(e, "color"), e.find("point").get("lat")), ("20.0", str(cot.RED), "41.0000000"))
        self.assertNotIn("if facing", e.find("detail/contact").get("callsign"))

    def test_whose_position(self):
        here = lambda lat, **more: (self.post("/api/phone", {"lat": lat, "lon": -75.0, **more})[0], self.session.position())[1]
        self.assertEqual(here(40.1), (40.1, -75.0))
        self.session.manual = (41.0, -75.0)
        self.assertEqual(here(40.2), (41.0, -75.0))                              # set by hand, and a phone somewhere near
        self.assertEqual(here(40.3, heading=10), (40.3, -75.0))                  # the phone on the array, after walking on
        self.assertEqual(here(40.4), (40.3, -75.0))                              # somebody else's phone
        self.session.phone = (time.monotonic() - 60, *self.session.phone[1:])
        self.assertEqual(self.session.position(), (41.0, -75.0))                 # it stopped reporting
        self.assertEqual(self.post("/api/phone", {"lat": 95, "lon": 0})[0], 400)

    def test_saved_bearings_cross(self):
        self.feed.on = True
        self.follow()
        for lat, lon, bearing in ((40.0, -75.0, 45.0), (40.0, -74.98, 315.0)):
            self.session.write("INSERT INTO bearings(t,spot,target,lat,lon,bearing,spread) VALUES(?,?,?,?,?,?,?)",
                               (time.time(), 1, self.session.key, lat, lon, bearing, 5))
        got = self.tick()
        fix, area = (got[f"silentvane-{self.feed.id}-{k}"] for k in ("fix", "area"))
        self.assertAlmostEqual(float(fix.find("point").get("lon")), -74.99, places=3)
        self.assertAlmostEqual(float(fix.find("point").get("lat")), 40 + 0.01 * 0.766, places=3)
        ring = area.find("detail/shape/ellipse")
        self.assertEqual(ring.get("major"), ring.get("minor"))
        self.assertAlmostEqual(float(ring.get("major")), float(fix.find("point").get("ce")), delta=1)
        self.assertEqual(sum("-bearing-" in u for u in got), 2)
        sent = []
        with mock.patch.object(self.feed, "send", sent.extend):
            self.feed.close()
        self.assertEqual(sorted(ET.fromstring(m).find("detail/link").get("uid") for m in sent), sorted(got))
        self.assertEqual(self.tick(), {})                                        # a late tick brings nothing back

    def test_over_the_network(self):
        everyone = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        everyone.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        everyone.bind(("239.2.3.1", 16969))
        for a in cot.own_addresses():
            everyone.setsockopt(socket.IPPROTO_IP, socket.IP_ADD_MEMBERSHIP, struct.pack("4s4s", socket.inet_aton("239.2.3.1"), socket.inet_aton(a)))
        direct = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        direct.bind(("127.0.0.2", 14242))
        for s in (everyone, direct):
            s.settimeout(3)
            self.addCleanup(s.close)
        self.add()
        self.feed.met("127.0.0.2")
        self.feed.on = True
        sent = self.feed.tick()
        for s in (everyone, direct):
            self.assertEqual(s.recv(65535), sent[0])
        self.assertLess(len(sent[0]), 1400)                                      # fits in one packet
        self.assertIsNone(self.feed.failed)


if __name__ == "__main__":
    unittest.main()
