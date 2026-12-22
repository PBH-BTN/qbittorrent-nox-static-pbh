#!/usr/bin/env python3
"""Exercise a patched nox binary inside a disposable Linux container with IPv4."""
import libtorrent as lt
import hashlib
import http.server
import importlib.util
import socket
import socketserver
import struct
import subprocess
import sys
import tempfile
import threading
import time
import urllib.error
import urllib.parse
import select
from pathlib import Path

spec = importlib.util.spec_from_file_location("runtime", Path(__file__).with_name("runtime-antileech.py"))
runtime = importlib.util.module_from_spec(spec)
spec.loader.exec_module(runtime)
ip = socket.gethostbyname(socket.gethostname())
assert not ip.startswith("127."), "Run in a container with a non-loopback interface"
sources = {"tcp": [], "udp": [], "http": [], "tracker": [], "dht": []}
ports = {"tcp": 32101, "udp": 32102}


def binding(request, protocol, address):
	assert len(request) == 20 and request[:8] == bytes.fromhex("000100002112a442")
	sources[protocol].append(address[1])
	return (b"\x01\x01\x00\x0c" + request[4:]
			+ struct.pack("!HHHHI", 32, 8, 1, ports[protocol] ^ 0x2112, 0xcb00710a ^ 0x2112a442))


class TCP(socketserver.StreamRequestHandler):
	def handle(self):
		response = binding(self.rfile.read(20), "tcp", self.client_address)
		self.wfile.write(response[:12])
		time.sleep(0.05)
		self.wfile.write(response[12:])


class UDP(socketserver.BaseRequestHandler):
	def handle(self):
		request, sock = self.request
		if request.startswith(b"d"):
			query = runtime.bdecode(request)
			if query.get(b"y") != b"q":
				return
			if query[b"q"] == b"announce_peer":
				sources["dht"].append((query[b"a"].get(b"implied_port", 0), query[b"a"][b"port"], self.client_address[1]))
			reply = {b"id": b"local-runtime-node00", b"nodes": b"", b"token": b"local"}
			sock.sendto(runtime.bencode({b"t": query[b"t"], b"y": b"r", b"r": reply}), self.client_address)
			return
		response = binding(request, "udp", self.client_address)
		sock.sendto(response[:8] + bytes(12) + response[20:], self.client_address)
		sock.sendto(response, self.client_address)


class SAM(socketserver.StreamRequestHandler):
	announces = []

	def handle(self):
		while line := self.rfile.readline():
			if line.startswith(b"HELLO "):
				self.wfile.write(b"HELLO REPLY RESULT=OK VERSION=3.1\n")
			elif line.startswith(b"SESSION CREATE"):
				self.wfile.write(b"SESSION STATUS RESULT=OK DESTINATION=LOCAL\n")
			elif line.startswith(b"NAMING LOOKUP"):
				self.wfile.write(b"NAMING REPLY RESULT=OK VALUE=" + b"A" * 516 + b"\n")
			elif line.startswith(b"STREAM "):
				self.wfile.write(b"STREAM STATUS RESULT=OK\n")
			elif line.startswith(b"GET "):
				self.announces.append(urllib.parse.parse_qs(urllib.parse.urlsplit(line.split()[1].decode()).query))
				self.wfile.write(b"HTTP/1.1 200 OK\r\nConnection: close\r\nContent-Length: 11\r\n\r\nd5:peers0:e")
				return


class HTTP(http.server.BaseHTTPRequestHandler):
	protocol_version = "HTTP/1.1"

	def do_HEAD(self):
		assert self.path == "/" and self.headers["Connection"].lower() == "keep-alive"
		sources["http"].append((self.client_address[1], id(self)))
		self.send_response(200)
		self.send_header("Content-Length", "0")
		self.end_headers()

	def do_GET(self):
		query = urllib.parse.parse_qs(urllib.parse.urlsplit(self.path).query)
		sources["tracker"].append(int(query["port"][0]))
		data = runtime.bencode({b"interval": 120, b"peers": b""})
		self.send_response(200)
		self.send_header("Content-Length", str(len(data)))
		self.end_headers()
		self.wfile.write(data)

	def log_message(self, *_):
		pass


def serve(cls, handler):
	server = cls((ip, 0), handler)
	server.daemon_threads = True
	threading.Thread(target=server.serve_forever, daemon=True).start()
	return f"{ip}:{server.server_address[1]}"


def wait(test, label, timeout=25):
	until = time.monotonic() + timeout
	while time.monotonic() < until:
		try:
			if test():
				print("PASS", label, flush=True)
				return
		except (OSError, KeyError, StopIteration, IndexError):
			pass
		time.sleep(0.25)
	raise AssertionError((label, sources))


class Client(runtime.Runtime):
	def __init__(self, work):
		self.webport, self.btport = runtime.port(), runtime.port()
		self.base = f"http://127.0.0.1:{self.webport}/api/v2/"
		self.work = work
		self.peers = []
		self.hashes = {}

	def status(self):
		return self.api("shield/autoStunStatus")["listeners"]

	def row(self):
		return next(iter(self.status().values()))

	def add_seed(self, tracker, name="seed"):
		payload = b"shield-test-data" * 1024
		(self.work / (name + ".bin")).write_bytes(payload)
		info = {b"name": (name + ".bin").encode(), b"length": len(payload), b"piece length": len(payload),
				b"pieces": hashlib.sha1(payload).digest()}
		if name == "seed":
			info[b"private"] = 1
			self.info = info
		self.hashes[name] = hashlib.sha1(runtime.bencode(info)).hexdigest()
		torrent = runtime.bencode({b"info": info, b"announce": f"http://{tracker}/announce".encode()})
		body = (f'--stun\r\nContent-Disposition: form-data; name="savepath"\r\n\r\n{self.work}\r\n'
				'--stun\r\nContent-Disposition: form-data; name="torrents"; filename="seed.torrent"\r\n'
				'Content-Type: application/x-bittorrent\r\n\r\n').encode() + torrent + b"\r\n--stun--\r\n"
		self.api("torrents/add", raw=body, content_type="multipart/form-data; boundary=stun")

	def download_utp(self):
		# Forward only the simulated public UDP endpoint. The leecher has no TCP
		# or tracker path to the seed, so a completed piece requires uTP ingress.
		with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as relay:
			relay.bind((ip, ports["udp"]))
			settings = {"listen_interfaces": ip + ":0", "enable_dht": False,
						"enable_lsd": False, "enable_natpmp": False, "enable_upnp": False,
						"enable_outgoing_tcp": False, "enable_incoming_tcp": False}
			session = lt.session(settings)
			params = lt.add_torrent_params()
			params.ti = lt.torrent_info({b"info": self.info})
			params.save_path = str(self.work / "download")
			handle = session.add_torrent(params)
			wait(lambda: not handle.status().paused, "uTP leecher ready")
			time.sleep(1)
			handle.connect_peer(relay.getsockname())
			seed = (ip, self.btport)
			leecher = None
			end = time.monotonic() + 25
			while time.monotonic() < end:
				if handle.status().is_seeding:
					break
				if not select.select([relay], [], [], 0.2)[0]:
					continue
				packet, address = relay.recvfrom(65535)
				if address == seed:
					relay.sendto(packet, leecher)
				else:
					leecher = address
					relay.sendto(packet, seed)
			assert handle.status().is_seeding, (leecher, handle.status().errc.message())
			handle.flush_cache()
			wait(lambda: (self.work / "download/seed.bin").read_bytes() == (self.work / "seed.bin").read_bytes(),
				 "downloaded bytes verified")
			print("PASS uTP-only inbound transfer through translated UDP port", flush=True)

	def verify_handshake(self, web):
		# On an outgoing connection the remote learns our TCP port via BEP 10,
		# which is also the information used by PEX for a dial-back endpoint.
		self.prefs(bittorrent_protocol=1, encryption=2)
		self.add_seed(web, "public")
		wait(lambda: self.api("torrents/info?hashes=" + self.hashes["public"])[0]["progress"] == 1,
			 "public seed metadata ready")
		with socket.socket() as listener:
			listener.bind((ip, 0))
			listener.listen()
			listener.settimeout(20)
			self.api("torrents/addPeers", {"hashes": self.hashes["public"], "peers": f"{ip}:{listener.getsockname()[1]}"})
			conn, _ = listener.accept()
			with conn, conn.makefile("rb") as stream:
				conn.settimeout(10)
				handshake = stream.read(68)
				assert handshake.startswith(b"\x13BitTorrent protocol")
				conn.sendall(handshake[:48] + b"-TS0001-abcdefghijkl")
				frames = {}
				for _ in range(12):
					length, = struct.unpack("!I", stream.read(4))
					frame = stream.read(length)
					if frame.startswith(b"\x14\x00"):
						frames["tcp"] = runtime.bdecode(frame[2:])[b"p"]
					if frame.startswith(b"\x09"):
						frames["udp"], = struct.unpack("!H", frame[1:])
					if len(frames) == 2:
						break
				assert frames == ports, frames
				print("PASS BEP 10 TCP listen port and DHT UDP PORT message", flush=True)

	def test(self):
		wait(self.getprefs, "WebUI startup")
		assert not self.getprefs()["shield_autostun_enabled"]
		assert self.getprefs()["shield_autostun_tcp_keepalive_servers"] == ["qq.com:80"]
		assert not self.status()
		for bad in ([], ["invalid"], ["example.com:65536"]):
			try:
				self.prefs(shield_autostun_tcp_servers=bad)
				raise AssertionError("accepted invalid STUN server")
			except urllib.error.HTTPError as exc:
				assert exc.code == 400
		tcp = serve(socketserver.ThreadingTCPServer, TCP)
		udp = serve(socketserver.ThreadingUDPServer, UDP)
		web = serve(http.server.ThreadingHTTPServer, HTTP)
		self.prefs(shield_autostun_enabled=True, shield_autostun_tcp_servers=[tcp],
				   shield_autostun_udp_servers=[udp], shield_autostun_tcp_keepalive_servers=[web],
				   shield_autostun_udp_keepalive_servers=[udp], shield_autostun_tcp_keepalive_interval=5,
				   shield_autostun_udp_keepalive_interval=5, shield_autostun_refresh_interval=20,
				   shield_ban_unknown_peers=False, shield_peer_id_rules=[], shield_client_name_rules=[],
				   shield_ip_subscriptions=[], ssrf_mitigation=False)
		wait(lambda: self.row()["tracker_port"] == ports["tcp"]
			 and self.row()["utp_port"] == ports["udp"], "different TCP and uTP mappings without DHT")
		wait(lambda: len(sources["http"]) >= 2 and len(sources["udp"]) >= 2, "HTTP and UDP keepalive")
		assert sources["http"][0] == sources["http"][1]
		assert sources["http"][0][0] == self.btport
		assert set(sources["tcp"] + sources["udp"]) == {self.btport}
		if self.api("app/buildInfo")["libtorrent"].startswith("2."):
			self.prefs(announce_port=32222)
		self.add_seed(web)
		wait(lambda: ports["tcp"] in sources["tracker"], "private tracker receives external TCP port")
		peer = self.unchoked_peer("seed")
		assert self.request_block(peer, 0)
		peer.close()
		print("PASS inbound TCP handshake and block transfer", flush=True)
		self.prefs(shield_autostun_strategy="utp")
		wait(lambda: self.row()["tracker_port"] == ports["udp"], "uTP preference")
		self.prefs(bittorrent_protocol=2)
		wait(lambda: self.row()["tcp"]["state"] == "disabled" and self.row()["utp_port"] == ports["udp"], "uTP only")
		self.download_utp()
		self.prefs(bittorrent_protocol=1)
		wait(lambda: self.row()["udp"]["state"] == "disabled" and self.row()["tracker_port"] == ports["tcp"], "TCP only")
		self.prefs(dht_bootstrap_nodes=udp, dht=True, shield_autostun_strategy="auto")
		wait(lambda: self.row()["udp"]["external_port"] == ports["udp"]
			 and self.row()["dht_port"] == ports["tcp"], "DHT remains active without uTP")
		self.prefs(bittorrent_protocol=0)
		wait(lambda: self.row()["dht_port"] == ports["udp"], "DHT prefers uTP")
		self.api("torrents/add", {"urls": "magnet:?xt=urn:btih:" + "12" * 20, "savepath": self.work})
		wait(lambda: any(flag and source == self.btport for flag, _, source in sources["dht"]),
			 "DHT wire implied_port from mapped UDP socket", 45)
		self.prefs(shield_autostun_strategy="tcp")
		wait(lambda: self.row()["dht_port"] == ports["tcp"], "DHT explicit TCP preference")
		self.api("torrents/add", {"urls": "magnet:?xt=urn:btih:" + "34" * 20, "savepath": self.work})
		wait(lambda: any(not flag and port == ports["tcp"] for flag, port, _ in sources["dht"]),
			 "DHT wire explicit TCP port", 45)
		self.verify_handshake(web)
		self.prefs(bittorrent_protocol=0)
		# SessionImpl configures SAM only when built with libtorrent 2.
		if self.api("app/buildInfo")["libtorrent"].startswith("2."):
			sam = serve(socketserver.ThreadingTCPServer, SAM)
			self.prefs(i2p_address=ip, i2p_port=int(sam.split(":")[1]), i2p_enabled=True, i2p_mixed_mode=False)
			self.api("torrents/add", {"urls": "magnet:?xt=urn:btih:" + "56" * 20
									  + "&tr=http%3A%2F%2Ftest.i2p%2Fannounce", "savepath": self.work})
			wait(lambda: SAM.announces, "I2P tracker reached through SAM")
			assert all(item["port"] == ["1"] and item["ip"][0].endswith(".i2p") for item in SAM.announces)
			print("PASS I2P tracker does not receive mapped ports", flush=True)
			self.prefs(i2p_enabled=False)
		self.prefs(anonymous_mode=True)
		wait(lambda: not self.status(), "anonymous mode")
		self.prefs(anonymous_mode=False, dht=False)
		wait(lambda: bool(self.status()), "resume")
		self.api("shield/autoStunRefresh", {})
		wait(lambda: self.row()["udp"]["external_port"] == ports["udp"], "manual refresh")
		ports["udp"] += 1
		wait(lambda: self.row()["udp"]["state"] == "unstable" and not self.row()["utp_port"],
			 "changed mapping withdrawn")
		wait(lambda: self.row()["utp_port"] == ports["udp"], "new mapping confirmed")
		self.prefs(shield_autostun_enabled=False)
		wait(lambda: not self.status(), "disable")


with tempfile.TemporaryDirectory() as tmp:
	client = Client(Path(tmp))
	config = Path(tmp) / "qBittorrent/config/qBittorrent.conf"
	config.parent.mkdir(parents=True)
	config.write_text(
		"[BitTorrent]\nSession\\DHTEnabled=false\nSession\\PeXEnabled=false\nSession\\LSDEnabled=false\n"
		"[Network]\nPortForwardingEnabled=false\n[Preferences]\nWebUI\\LocalHostAuth=false\n"
		"Connection\\ResolvePeerCountries=false\nWebUI\\Address=127.0.0.1\n"
		"WebUI\\HostHeaderValidation=false\nWebUI\\CSRFProtection=false\n")
	process = subprocess.Popen([sys.argv[1], "--confirm-legal-notice", "--profile=" + tmp,
								f"--webui-port={client.webport}", f"--torrenting-port={client.btport}"],
							   stdout=subprocess.DEVNULL)
	try:
		client.test()
	finally:
		process.terminate()
		process.wait(timeout=15)
