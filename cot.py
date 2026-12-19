"""Shows what SilentVane knows in ATAK, and in WinTAK and iTAK, on the same network. Needs no plugin there.

It sends Cursor on Target messages, the format these share, to the two places ATAK listens by default:
everyone on the network (239.2.3.1, port 6969), and port 4242 of each phone or computer that has the page
open or is on this computer's own Wi-Fi, since Wi-Fi often loses what is sent to everyone.

  nodes heard that report a position        markers, with what they said of themselves
  the line of bearing, and saved bearings   lines from where they were taken; their length means nothing
  where the saved bearings cross            a marker and a circle it is probably in

The messages follow the examples in ATAK's published source (takcot).
"""
import json
import re
import secrets
import socket
import subprocess
import threading
import time
import xml.etree.ElementTree as ET
from datetime import datetime, timedelta, timezone
import nodes

EVERYONE, DIRECT = ("239.2.3.1", 6969), 4242
AGAIN_S = 15            # everything is repeated this often, for those who join later
NODE_H = 2              # nodes heard within this many hours
LOB_S = 600             # a line of bearing this old is taken off the map; many nodes are heard every few minutes
LINE_M = 5000
UNKNOWN = "9999999.0"
NAME = ("contact", {})  # where the name and remarks go among the details: ATAK's schemas fix the order
RED, ORANGE, YELLOW, SHADE = -65536, -23296, -256, 0x40FF0000


def zulu(when):
    return when.strftime("%Y-%m-%dT%H:%M:%S.") + f"{when.microsecond // 1000:03d}Z"


def clock(iso):
    """A time of ours as people using ATAK write it: 201533Z."""
    return (iso if isinstance(iso, datetime) else datetime.fromisoformat(iso)).astimezone(timezone.utc).strftime("%H%M%SZ")


def message(uid, kind, at, name="", remarks="", details=(), error_m=None, stale_s=300, how="m-g", now=None):
    """One event. details: (tag, {attributes}), finished elements, or NAME; without NAME, the name comes last."""
    now = now or datetime.now(timezone.utc)
    e = ET.Element("event", version="2.0", uid=uid, type=kind, time=zulu(now), start=zulu(now),
                   stale=zulu(now + timedelta(seconds=stale_s)), how=how)
    ET.SubElement(e, "point", lat=f"{at[0]:.7f}", lon=f"{at[1]:.7f}", hae=UNKNOWN,
                  ce=f"{error_m:.1f}" if error_m else UNKNOWN, le=UNKNOWN)
    d = ET.SubElement(e, "detail")
    for item in details if not name or NAME in details else [*details, NAME]:
        if item is NAME:
            ET.SubElement(d, "contact", callsign=plain(name))
            ET.SubElement(d, "remarks").text = plain(remarks)
        else:
            d.append(ET.Element(item[0], {k: str(v) for k, v in item[1].items()}) if isinstance(item, tuple) else item)
    return ET.tostring(e, encoding="utf-8", xml_declaration=True)


def plain(text):
    """Names come from strangers' radios: leave out what XML cannot carry."""
    return re.sub(r"[^\t\n\x20-\ud7ff\ue000-\ufffd\U00010000-\U0010ffff]", "", str(text))


def removal(uid, kind):
    return message(uid + "-gone", "t-x-d-d", (0, 0), details=[
        ("link", {"uid": uid, "relation": "p-p", "type": kind}), ("__forcedelete", {})], stale_s=60)


def line(at, bearing, colour, weight=3.0, length=LINE_M):
    """ATAK's range and bearing line; the bearing is from true north."""
    return dict(kind="u-rb-a", at=at, details=[
        ("range", {"value": f"{length:.1f}"}), ("bearing", {"value": f"{bearing % 360:.1f}"}), ("inclination", {"value": "0.0"}),
        ("rangeUnits", {"value": 1}), ("bearingUnits", {"value": 0}), ("northRef", {"value": 0}),
        ("strokeColor", {"value": colour}), ("strokeWeight", {"value": weight}), NAME,
        ("labels_on", {"value": "true"}), ("color", {"value": colour})])


def spot(at, colour):
    return dict(kind="b-m-p-s-m", at=at, details=[
        ("status", {"readiness": "true"}), NAME, ("color", {"argb": colour}), ("precisionlocation", {"altsrc": "???"}),
        ("usericon", {"iconsetpath": f"COT_MAPPING_SPOTMAP/b-m-p-s-m/{colour}"})])


def circle(uid, at, radius):
    shape = ET.Element("shape")
    ET.SubElement(shape, "ellipse", major=f"{radius:.1f}", minor=f"{radius:.1f}", angle="360")
    style = ET.SubElement(ET.SubElement(shape, "link", uid=uid + ".Style", type="b-x-KmlStyle", relation="p-c"), "Style")
    for part, colour in (("LineStyle", RED & 0xFFFFFFFF), ("PolyStyle", SHADE)):
        ET.SubElement(ET.SubElement(style, part), "color").text = f"{colour:08x}"
    ET.SubElement(style[0], "width").text = "2.0"
    return dict(kind="u-d-c-c", at=at, details=[
        shape, ("strokeColor", {"value": RED}), ("strokeWeight", {"value": "2.0"}), ("fillColor", {"value": SHADE}), NAME,
        ("labels_on", {"value": "false"})])


def rounded_m(bits):
    """How far off a Meshtastic position can be that its sender rounded to this many bits."""
    return None if not bits else max(20.0, 2 ** (31 - bits) * 1e-7 * 111_320)


def node_marker(n):
    at, heard = n["position"], "Heard once" if n["packets"] == 1 else f"Heard {n['packets']} times"
    off = rounded_m(at.get("precision_bits"))
    say = [f"{n['protocol'] or 'LoRa'} node {n['node']}.", f"{heard}, last {clock(n['last'])}.",
           f"Its position is from {clock(n['position_time'])}" +
           (f", and it rounds it: within about {off / 1000:.1f} km." if off and off > 100 else ".")]
    if n.get("best_snr") is not None:
        say.append(f"Best SNR heard directly {n['best_snr']:.0f} dB.")
    if n.get("battery"):
        say.append(f"Battery {min(100, n['battery'])}%.")
    return dict(kind="a-u-G", at=(at["lat"], at["lon"]), name=n.get("name") or n.get("short_name") or n["node"],
                remarks=" ".join(say), error_m=off, stale_s=900, how="h-g-i-g-o",
                details=[("status", {"readiness": "true"}), NAME, ("precisionlocation", {"altsrc": "???"})])


class Feed:
    """Sends while it is on. Remembers that, and which items are its own, from one start to the next."""

    def __init__(self, data, session, following, demo=False):
        self.path, self.database = data / "atak.json", data / "detections.db"
        self.session, self.following, self.demo = session, following, demo
        try:
            kept = json.loads(self.path.read_text())
            self.on, self.id = bool(kept["on"]), str(kept["id"])
        except (OSError, ValueError, KeyError, TypeError):
            self.on, self.id = False, secrets.token_hex(3)
        self.shown, self.going = {}, {}             # uid: (its content, when sent); uid: [kind, times left]
        self.people, self.slow, self.slow_at = {}, {}, -60
        self.lock, self.failed = threading.Lock(), None

    def switch(self, on):
        with self.lock:
            self.on = bool(on)
            self.path.write_text(json.dumps({"on": self.on, "id": self.id}))
        self.tick()

    def met(self, address):
        """Someone has the page open: send to them directly too."""
        if address not in ("127.0.0.1", "::1"):
            self.people[address.removeprefix("::ffff:")] = time.monotonic()

    def items(self):
        """{uid: the message's content} of everything there is to show now."""
        now = time.monotonic()
        if now - self.slow_at >= 5:                 # these read the database
            self.slow, self.slow_at = self.settled(), now
        lob = self.lob()
        return {**self.slow, **({f"silentvane-{self.id}-lob": lob} if lob else {})}

    def label(self):
        t = self.session.target
        return f"{t['freq']:g} MHz" if t else ""

    def settled(self):
        out, since = {}, (datetime.now(timezone.utc) - timedelta(hours=NODE_H)).isoformat()
        for n in nodes.table(self.database):
            p = n.get("position")
            if p and n["last"] >= since and abs(p["lat"]) <= 90 and abs(p["lon"]) <= 180 and (p["lat"] or p["lon"]):
                out[f"silentvane-node-{n['node']}"] = node_marker(n)        # the same for every SilentVane near
        if self.session.target:
            bearings, fix = self.session.saved()
            for b in bearings:
                if b["lat"] is not None:
                    when = datetime.fromtimestamp(b["t"], timezone.utc)
                    out[f"silentvane-{self.id}-bearing-{b['id']}"] = {
                        **line((b["lat"], b["lon"]), b["bearing"], ORANGE, 2.0), "name": f"{b['bearing']:03.0f}° {self.label()}",
                        "remarks": f"Bearing saved {clock(when)}, give or take {b['spread']:.0f}°. The distance is not known."}
            if "lat" in fix:
                at, name = (fix["lat"], fix["lon"]), f"TX {self.label()}"
                say = f"Where {len(bearings)} bearings cross: probably within {fix['radius_m']} m."
                out[f"silentvane-{self.id}-fix"] = {**spot(at, RED), "name": name, "remarks": say, "error_m": fix["radius_m"]}
                area = f"silentvane-{self.id}-area"
                out[area] = {**circle(area, at, max(10, fix["radius_m"])), "name": name + " area", "remarks": say}
        return out

    def lob(self):
        """The line of bearing now, from where it was taken. Red with a compass; without one, yellow and labelled
        with the direction it assumes the antennas face, as set on the page (north if not)."""
        s, colour, given = self.session, RED, ""
        at = s.position() if self.following() else None
        if not at:
            return None
        if s.array:
            b = s.lob()
            if not b or time.time() - b["t"] > LOB_S:
                return None
            at, facing, who = b.get("at") or at, b.get("heading"), b.get("node")
            say = f"Heard {clock(datetime.fromtimestamp(b['t'], timezone.utc))}" + (f" from {who}." if who else ".")
            if facing is None:
                facing, colour = s.facing or 0, YELLOW
                given = f", if facing {facing:03.0f}°"
                say += f" No compass: right only if the antennas face {facing:03.0f}° true."
            true = (b["bearing"] + facing) % 360
        else:
            fit = s.estimate()
            if "bearing" not in fit:
                return None
            true, say = fit["bearing"], f"Measured by turning the antenna, give or take {fit['spread']:.0f}°."
        return {**line(at, true, colour), "name": f"LOB {true:03.0f}° {self.label()}{given}", "remarks": say + " The distance is not known.",
                "stale_s": LOB_S}

    def tick(self):
        """Send what is new or due again, and take off what is gone. Returns the messages sent."""
        with self.lock:
            now, out = time.monotonic(), []
            want = self.items() if self.on else {}
            for uid, (_, _, kind) in list(self.shown.items()):
                if uid not in want:
                    self.going[uid] = [kind, 3]     # three times, as one may get lost
                    del self.shown[uid]
            for uid, item in want.items():
                content = repr({k: ET.tostring(v) if isinstance(v, ET.Element) else v for k, v in item.items() if k != "details"}) + \
                    repr([ET.tostring(d) if isinstance(d, ET.Element) else d for d in item["details"]])
                self.going.pop(uid, None)
                before = self.shown.get(uid)
                if not before or before[0] != content or now - before[1] >= AGAIN_S:
                    if self.demo:
                        item = {**item, "name": "DEMO " + item["name"]}
                    out.append(message(uid, **item))
                    self.shown[uid] = (content, now, item["kind"])
            for uid, left in list(self.going.items()):
                out.append(removal(uid, left[0]))
                left[1] -= 1
                if not left[1]:
                    del self.going[uid]
            self.send(out)
            return out

    def close(self):
        """Leaving: lines would stay on the maps, as ATAK lets only markers expire."""
        with self.lock:
            self.send([removal(uid, kind) for uid, (_, _, kind) in self.shown.items() if not uid.startswith("silentvane-node-")])
            self.shown.clear()
            self.on = False                         # only here, not in the file: a last tick must not bring them back

    # --- the network ---

    def send(self, messages):
        if not messages:
            return
        self.failed = None
        for address in own_addresses():
            with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as s:
                try:
                    s.setsockopt(socket.IPPROTO_IP, socket.IP_MULTICAST_IF, socket.inet_aton(address))
                    s.setsockopt(socket.IPPROTO_IP, socket.IP_MULTICAST_TTL, 1)        # no further than this network
                    for m in messages:
                        s.sendto(m, EVERYONE)
                except OSError as e:
                    self.failed = str(e)
        recent = {a for a, t in list(self.people.items()) if time.monotonic() - t < 600}
        with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as s:
            for person in recent | on_own_wifi():
                for m in messages:
                    try:
                        s.sendto(m, (person, DIRECT))
                    except OSError:
                        break


def ask_ip(*args):
    try:
        return json.loads(subprocess.run(["ip", "-j", "-4", *args], capture_output=True, text=True, timeout=5).stdout or "[]")
    except (OSError, ValueError, subprocess.TimeoutExpired):
        return []


def own_addresses():
    """This computer's addresses on real networks, not those inside it (Docker and the like)."""
    found = [a["local"] for i in ask_ip("addr", "show", "up") if not re.match(r"lo$|docker|br-|veth|virbr", i.get("ifname", "lo"))
             for a in i.get("addr_info", []) if a.get("scope") == "global"]
    return found or ["0.0.0.0"]                     # let the system choose


def on_own_wifi():
    """Who has joined the Wi-Fi that field mode makes."""
    return {n["dst"] for n in ask_ip("neigh") if n.get("dst", "").startswith("10.42.0.") and "FAILED" not in n.get("state", [])}
