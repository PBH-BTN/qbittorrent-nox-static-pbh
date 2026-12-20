#!/usr/bin/env python3
"""Isolated localhost Shield API/wire smoke test; requires Docker and built LT2."""
import base64
import argparse
import hashlib
import http.server
import json
import os
from pathlib import Path
import socket
import struct
import subprocess
import threading
import time
import urllib.error
import urllib.parse
import urllib.request


ROOT = Path(__file__).resolve().parents[1]


def bencode(value):
    if isinstance(value, int):
        return b"i" + str(value).encode() + b"e"
    if isinstance(value, bytes):
        return str(len(value)).encode() + b":" + value
    if isinstance(value, dict):
        return b"d" + b"".join(bencode(k) + bencode(v)
                              for k, v in sorted(value.items())) + b"e"
    return b"l" + b"".join(map(bencode, value)) + b"e"


def bdecode(data):
    def parse(pos):
        if data[pos:pos + 1] == b"i":
            end = data.index(b"e", pos)
            return int(data[pos + 1:end]), end + 1
        if data[pos:pos + 1] in (b"d", b"l"):
            dictionary = data[pos:pos + 1] == b"d"
            values, pos = [], pos + 1
            while data[pos:pos + 1] != b"e":
                value, pos = parse(pos)
                values.append(value)
            return (dict(zip(values[::2], values[1::2])) if dictionary
                    else values), pos + 1
        end = data.index(b":", pos)
        size = int(data[pos:end])
        return data[end + 1:end + 1 + size], end + 1 + size
    return parse(0)[0]


def port():
    with socket.socket() as sock:
        sock.bind(("127.0.0.1", 0))
        return sock.getsockname()[1]


def check(condition, description):
    if not condition:
        raise AssertionError(description)
    print("PASS", description, flush=True)


class Peer:
    def __init__(self, owner, torrent, pid=b"-TS0001-abcdefghijkl", version=b"runtime-test",
                 extensions=True):
        self.torrent = torrent
        self.sock = socket.create_connection(("127.0.0.1", owner.btport), 3)
        self.sock.settimeout(0.2)
        self.buffer = b""
        self.frames = []
        self.closed = False
        self.handshake = None
        reserved = bytearray(8)
        reserved[5] = 0x10 if extensions else 0
        self.sent_handshake = (b"\x13BitTorrent protocol" + reserved
                               + bytes.fromhex(owner.hashes[torrent]) + pid)
        self.sock.sendall(self.sent_handshake)
        if version is not None:
            self.send(b"\x14\x00" + bencode({b"m": {}, b"v": version}))
        self.pump(0.8)

    def send(self, message):
        self.sock.sendall(struct.pack("!I", len(message)) + message)

    def pump(self, duration):
        end = time.monotonic() + duration
        while time.monotonic() < end and not self.closed:
            try:
                data = self.sock.recv(65536)
                if not data:
                    self.closed = True
                    break
                self.buffer += data
            except socket.timeout:
                continue
            except ConnectionResetError:
                self.closed = True
                break
            if self.handshake is None and len(self.buffer) >= 68:
                self.handshake, self.buffer = self.buffer[:68], self.buffer[68:]
            while self.handshake is not None and len(self.buffer) >= 4:
                length = struct.unpack("!I", self.buffer[:4])[0]
                if len(self.buffer) < length + 4:
                    break
                self.frames.append(self.buffer[4:4 + length])
                self.buffer = self.buffer[4 + length:]

    def close(self):
        self.sock.close()


class Runtime:
    def __init__(self, binary, library_path=None):
        self.webport, self.btport = port(), port()
        self.name = f"shield-runtime-{os.getpid()}"
        self.work = ROOT / ".work/runtime-test" / str(os.getpid())
        self.work.mkdir(parents=True)
        self.hashes = {}
        self.peers = []
        self.binary = binary
        self.library_path = library_path
        self.base = f"http://127.0.0.1:{self.webport}/api/v2/"
        self.offline = set()
        offline = self.offline
        class LocalHTTP(http.server.BaseHTTPRequestHandler):
            def do_GET(self):
                if self.path in offline:
                    self.send_error(503)
                    return
                body = (b"127.0.0.1/32\n" if self.path == "/blocklist"
                        else b"192.0.2.1/32\n" if self.path == "/other"
                        else bencode({b"interval": 3600, b"peers": b""}))
                self.send_response(200)
                self.end_headers()
                self.wfile.write(body)

            def log_message(self, *_):
                pass
        self.http = http.server.ThreadingHTTPServer(("127.0.0.1", 0), LocalHTTP)
        threading.Thread(target=self.http.serve_forever, daemon=True).start()

    def api(self, endpoint, fields=None, raw=None, content_type=None):
        data = raw if raw is not None else (
            urllib.parse.urlencode(fields).encode() if fields is not None else None)
        request = urllib.request.Request(self.base + endpoint, data=data)
        if content_type:
            request.add_header("Content-Type", content_type)
        with urllib.request.urlopen(request, timeout=5) as response:
            body = response.read()
            return json.loads(body) if body[:1] in (b"{", b"[") else body

    def prefs(self, **values):
        return self.api("app/setPreferences", {"json": json.dumps(values)})

    def getprefs(self):
        return self.api("app/preferences")

    def count(self):
        return self.getprefs()["shield_rejected_peers"]

    def peer(self, torrent="public", **kwargs):
        peer = Peer(self, torrent, **kwargs)
        self.peers.append(peer)
        return peer

    def start(self):
        config = self.work / "profile/qBittorrent/config/qBittorrent.conf"
        config.parent.mkdir(parents=True)
        config.write_text(
            "[BitTorrent]\nSession\\DHTEnabled=false\nSession\\PeXEnabled=false\n"
            "Session\\LSDEnabled=false\nSession\\InterfaceAddress=127.0.0.1\n"
            "[Network]\nPortForwardingEnabled=false\n"
            "[Preferences]\nWebUI\\LocalHostAuth=false\n"
            "Connection\\ResolvePeerCountries=false\n"
            "Connection\\ResolvePeerHostNames=false\n"
            "WebUI\\Address=127.0.0.1\nWebUI\\HostHeaderValidation=false\n"
            "WebUI\\CSRFProtection=false\n")
        internal = "/work/runtime-test/" + self.work.name
        command = ["docker", "run", "--rm", "-d", "--name", self.name, "--network", "host",
                   "-v", str(ROOT / ".work") + ":/work"]
        if self.library_path:
            command += ["-e", "LD_LIBRARY_PATH=" + self.library_path]
        command += [
            "shield-core-deps:local", self.binary, "--confirm-legal-notice",
            "--profile=" + internal + "/profile", "--webui-port=" + str(self.webport),
            "--torrenting-port=" + str(self.btport)]
        print("COMMAND", " ".join(command), flush=True)
        subprocess.run(command, check=True)
        for _ in range(80):
            try:
                self.getprefs()
                break
            except (OSError, urllib.error.HTTPError):
                time.sleep(0.25)
        else:
            raise AssertionError("isolated WebUI startup")
        self.prefs(dht=False, pex=False, lsd=False, random_port=False,
                   resolve_peer_countries=False, resolve_peer_host_names=False, upnp=False,
                   shield_peer_id_rules=[], shield_client_name_rules=[],
                   shield_ip_subscriptions=[], shield_shadow_banned_ips=[],
                   shield_shadow_ban_enabled=False, shield_ban_unknown_peers=False)
        for name in ("public", "private"):
            payload = (name.encode() + b"-shield-runtime") * 2048
            (self.work / (name + ".bin")).write_bytes(payload)
            info = {b"name": (name + ".bin").encode(), b"length": len(payload),
                    b"piece length": 16384,
                    b"pieces": b"".join(hashlib.sha1(payload[i:i + 16384]).digest()
                                        for i in range(0, len(payload), 16384))}
            if name == "private":
                info[b"private"] = 1
            self.hashes[name] = hashlib.sha1(bencode(info)).hexdigest()
            torrent = bencode({b"info": info, b"announce":
                               f"http://127.0.0.1:{self.http.server_port}/announce".encode()})
            (self.work / (name + ".torrent")).write_bytes(torrent)
            boundary = "shield-runtime-boundary"
            body = (
                f"--{boundary}\r\nContent-Disposition: form-data; name=\"savepath\"\r\n\r\n"
                f"{internal}\r\n--{boundary}\r\nContent-Disposition: form-data; "
                f"name=\"torrents\"; filename=\"{name}.torrent\"\r\n"
                "Content-Type: application/x-bittorrent\r\n\r\n").encode()
            body += torrent + f"\r\n--{boundary}--\r\n".encode()
            self.api("torrents/add", raw=body,
                     content_type="multipart/form-data; boundary=" + boundary)
        for _ in range(80):
            torrents = self.api("torrents/info")
            if len(torrents) == 2 and all(
                    t["progress"] == 1 and t["state"] in ("stalledUP", "uploading")
                    for t in torrents) and all(
                        any(tracker["status"] == 2 for tracker in
                            self.api("torrents/trackers?hash=" + torrent["hash"])
                            if tracker["url"].startswith("http://127.0.0.1:"))
                        for torrent in torrents):
                break
            time.sleep(0.25)
        check(len(torrents) == 2 and all(t["progress"] == 1 for t in torrents),
              "public/private torrents have complete local payload and only localhost tracker")
        print("TORRENT STATES", [(t["name"], t["state"]) for t in torrents], flush=True)

    def test(self):
        comment = "中文 <script>alert('仅文本')</script> & 注释"
        rule = {"matchType": "startswith", "pattern": "-BLOCK-",
                "enabled": True, "comment": comment}
        self.prefs(shield_ignore_private_torrents=True, shield_peer_id_rules=[rule],
                   shield_ip_update_interval=120)
        prefs = self.getprefs()
        check(prefs["shield_peer_id_rules"] == [rule], "rule/comment exact safe JSON roundtrip")
        for key in ("rejected_peers", "ip_ranges", "updating", "last_update", "last_error"):
            check(key in prefs["shield_statistics"], "statistics field " + key)
        check(prefs["shield_rejected_peers"] == prefs["shield_statistics"]["rejected_peers"],
              "top-level rejected counter matches statistics")
        try:
            self.prefs(shield_peer_id_rules=[{**rule, "matchType": "regex", "pattern": "["}],
                       shield_ignore_private_torrents=False)
        except urllib.error.HTTPError as error:
            check(error.code == 400, "invalid regex HTTP 400")
        else:
            raise AssertionError("invalid regex accepted")
        prefs = self.getprefs()
        check(prefs["shield_peer_id_rules"] == [rule] and
              prefs["shield_ignore_private_torrents"], "invalid regex atomic no overwrite")

        before = self.count()
        blocked = self.peer(pid=b"-BLOCK-abcdefghijklm")
        blocked.pump(1)
        check(blocked.closed, "public peer-ID rule disconnects on real wire")
        check(self.count() == before + 1, "peer-ID rejection counted once")
        time.sleep(0.5)
        check(self.count() == before + 1, "closed peer does not increment again")
        exempt = self.peer("private", pid=b"-BLOCK-abcdefghijklm")
        check(not exempt.closed, "private torrent ignores matching peer-ID rule")
        check(exempt.handshake[48:51] == b"-qB", "private wire peer ID retains upstream -qB")
        fingerprints = [bdecode(f[2:]).get(b"v") for f in exempt.frames if f[:2] == b"\x14\x00"]
        check(any(b"(PTMode)" in v for v in fingerprints if v),
              "private BEP10 v contains (PTMode)")
        print("PRIVATE FINGERPRINT", fingerprints, flush=True)
        exempt.close()
        self.prefs(shield_ignore_private_torrents=False)
        private_blocked = self.peer("private", pid=b"-BLOCK-abcdefghijklm")
        private_blocked.pump(1)
        check(private_blocked.closed, "private rule enforced with exemption disabled")
        self.prefs(shield_peer_id_rules=[], shield_ignore_private_torrents=True,
                   shield_client_name_rules=[{**rule, "pattern": "wire-bad"}])
        before = self.count()
        bad_client = self.peer(version=b"wire-bad/1.0")
        bad_client.pump(1)
        check(bad_client.closed and self.count() == before + 1,
              "BEP10 client-name rule disconnects and counts once")
        self.prefs(shield_client_name_rules=[])
        pid = b"\x00\xff\x80" + bytes(range(17))
        version = b"raw\x00v\xff\x80"
        raw_peer = self.peer(pid=pid, version=version)
        check(not raw_peer.closed, "binary peer ID and v remain connected")
        raw = None
        for _ in range(30):
            peers = self.api("sync/torrentPeers?hash=" + self.hashes["public"])["peers"]
            for item in peers.values():
                if base64.b64decode(item["ext_raw_peer_id_client"]) == pid:
                    raw = item
            if raw and base64.b64decode(raw["ext_raw_peer_name_client"]) == version:
                break
            time.sleep(0.2)
        check(raw is not None and base64.b64decode(raw["ext_raw_peer_name_client"]) == version,
              "sync raw pid/v Base64 preserves NUL and high bytes")
        native = raw["ext_peer_info"]
        check(type(native["flags"]) is int, "ext_peer_info flags is JSON integer")
        check(all(k in native for k in ("pid", "source", "rtt", "pieces", "total_upload",
                                       "download_queue_length", "connection_type")),
              "ext_peer_info native LT fields present")
        check(base64.b64decode(native["pid"]) == pid, "native pid Base64 preserves all 20 bytes")
        check(raw_peer.handshake[48:51] == b"-qB", "public wire peer ID retains upstream -qB")
        public_versions = [bdecode(f[2:]).get(b"v") for f in raw_peer.frames
                           if f[:2] == b"\x14\x00"]
        check(any(v.startswith(b"qBittorrent-ShieldEdition/") and b"(PTMode)" not in v
                  for v in public_versions if v), "public BEP10 Shield fingerprint has no PTMode")
        print("PUBLIC FINGERPRINT", public_versions, flush=True)
        raw_peer.close()
        zero_baseline = self.peer(pid=b"\x00" * 20)
        zero_baseline.pump(1)
        zero_rejected_upstream = zero_baseline.closed
        zero_baseline.close()
        print("ZERO PID BASELINE", "closed", zero_rejected_upstream,
              "wire_hex", zero_baseline.sent_handshake.hex(), flush=True)
        self.prefs(shield_ban_unknown_peers=True)
        before = self.count()
        normal = self.peer(pid=b"-qB5310-abcdefghijkl", version=None)
        normal.pump(1)
        check(not normal.closed, "known normal handshake without v not rejected prematurely")
        normal.send(b"\x14\x00" + bencode({b"m": {}, b"v": b"delayed-normal/1"}))
        normal.pump(1)
        check(not normal.closed and self.count() == before,
              "normal delayed valid v remains connected without rejection count")
        normal.close()
        before = self.count()
        zero = self.peer(pid=b"\x00" * 20)
        zero.pump(1)
        print("ZERO PID DEBUG", "closed", zero.closed, "before", before, "after", self.count(),
              "handshake", zero.handshake, flush=True)
        check(zero.closed, "zero PID rejected when unknown filter enabled")
        if zero_rejected_upstream:
            check(self.count() == before,
                  "upstream rejects zero PID even with Shield disabled; not counted as Shield rejection")
        else:
            check(self.count() == before + 1, "Shield zero PID rejection counted once")
        zero.close()
        before = self.count()
        empty = self.peer(version=b"")
        empty.pump(1)
        check(empty.closed and self.count() == before + 1,
              "empty BEP10 v rejected once when unknown filter enabled")
        before = self.count()
        legacy = self.peer(version=None, extensions=False)
        legacy.pump(1)
        check(legacy.closed and self.count() == before + 1,
              "non-BEP10 peer rejected once when unknown filter enabled")
        self.prefs(shield_ban_unknown_peers=False)
        self.shadow_test()
        self.subscription_test()
        print("LIMITATION unknown-peer 30s missing-v timeout and outgoing shadow write_request "
              "(local downloading side) are not covered", flush=True)

    def unchoked_peer(self, torrent):
        peer = self.peer(torrent)
        peer.send(b"\x02")
        end = time.monotonic() + 22
        while time.monotonic() < end and b"\x01" not in peer.frames and not peer.closed:
            peer.pump(0.5)
        check(b"\x01" in peer.frames and not peer.closed, torrent + " peer unchoked for real request test")
        return peer

    def request_block(self, peer, offset):
        peer.frames.clear()
        peer.send(b"\x06" + struct.pack("!III", 0, offset, 4096))
        peer.pump(2)
        return any(frame[:1] == b"\x07" and len(frame) == 4105 for frame in peer.frames)

    def shadow_test(self):
        public = self.unchoked_peer("public")
        private = self.unchoked_peer("private")
        check(self.request_block(public, 0), "control public upload sends requested block")
        before = self.count()
        self.prefs(shield_shadow_banned_ips=["127.0.0.1"], shield_shadow_ban_enabled=True)
        check(not self.request_block(public, 4096) and not public.closed,
              "shadow public upload request swallowed without disconnect")
        check(self.request_block(private, 0) and not private.closed,
              "private torrent exempt from shadow upload suppression")
        check(self.count() == before, "shadow suppression does not increment rejection counter")
        public.close()
        private.close()
        self.prefs(shield_shadow_ban_enabled=False, shield_shadow_banned_ips=[])

    def subscription_test(self):
        url = f"http://127.0.0.1:{self.http.server_port}/blocklist"
        self.prefs(shield_ip_subscriptions=[url], shield_ip_update_interval=60)
        for _ in range(50):
            prefs = self.getprefs()
            if prefs["shield_statistics"]["ip_ranges"] > 0 and not prefs["shield_statistics"]["updating"]:
                break
            time.sleep(0.2)
        check(prefs["shield_ip_subscriptions"] == [url] and prefs["shield_ip_update_interval"] == 60,
              "IP subscription array and interval roundtrip")
        check(prefs["shield_statistics"]["ip_ranges"] > 0,
              "localhost HTTP subscription populates ranges")
        before = self.count()
        public = self.peer()
        public.pump(1)
        check(public.closed and self.count() == before + 1,
              "subscription localhost IP rejects public wire peer once")
        private = self.peer("private")
        check(not private.closed and self.count() == before + 1,
              "subscription localhost IP does not reject exempt private peer")
        private.close()
        def expect_ranges(urls, count):
            self.prefs(shield_ip_subscriptions=urls, shield_ip_update_interval=0)
            for _ in range(80):
                stats = self.getprefs()["shield_statistics"]
                if not stats["updating"]:
                    break
                time.sleep(0.15)
            check(not stats["updating"] and stats["ip_ranges"] == count and stats["last_error"],
                  f"partial subscription refresh keeps {count} ranges for {len(urls)} sources")

        other = url.replace("/blocklist", "/other")
        self.offline.update(("/blocklist", "/other", "/blocklist-offline"))
        expect_ranges([url, other], 1)
        self.offline.remove("/other")
        expect_ranges([url, other, url + "-offline"], 2)
        expect_ranges([url], 1)
        self.prefs(shield_ip_subscriptions=[])
        for _ in range(50):
            if self.getprefs()["shield_statistics"]["ip_ranges"] == 0:
                break
            time.sleep(0.2)
        check(self.getprefs()["shield_statistics"]["ip_ranges"] == 0,
              "removing subscription drops cached IP ranges")
        restored = self.peer()
        check(not restored.closed, "removed subscription no longer rejects public peer")
        restored.close()

    def cleanup(self):
        try:
            self.collect_diagnostics()
        finally:
            try:
                result = subprocess.run(["docker", "stop", "--time", "5", self.name],
                                        capture_output=True)
                print("CLEANUP docker stop exit", result.returncode, flush=True)
            finally:
                self.http.shutdown()
                self.http.server_close()

    def collect_diagnostics(self):
        (self.work / "wire.json").write_text(json.dumps([
            {"torrent": peer.torrent, "sent_handshake_hex": peer.sent_handshake.hex(),
             "received_handshake_hex": peer.handshake.hex() if peer.handshake else None,
             "closed": peer.closed, "frames_hex": [frame.hex() for frame in peer.frames]}
            for peer in self.peers], indent=2))
        for peer in self.peers:
            peer.close()
        try:
            for endpoint, filename in (("app/preferences", "preferences.json"),
                                       ("torrents/info", "torrents.json"),
                                       ("log/main", "main-log.json")):
                (self.work / filename).write_text(json.dumps(self.api(endpoint), indent=2))
        except OSError:
            pass
        logs = subprocess.run(["docker", "logs", self.name], capture_output=True)
        (self.work / "qbittorrent.log").write_bytes(logs.stdout + logs.stderr)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--binary", default="/work/build-lt2/qbittorrent-nox",
                        help="container path to the existing executable")
    parser.add_argument("--library-path", help="optional container LD_LIBRARY_PATH")
    args = parser.parse_args()
    runtime = Runtime(args.binary, args.library_path)
    try:
        runtime.start()
        runtime.test()
        print("RESULT PASS", flush=True)
    finally:
        runtime.cleanup()
