"""Launch a packaged GUI in an isolated profile and test its embedded WebUI."""
from base64 import b64encode
import hashlib
import json
import secrets
import socket
import subprocess
import sys
import tempfile
import time
from pathlib import Path
from urllib.parse import urlencode
from urllib.request import build_opener, ProxyHandler

with socket.socket() as sock:
	sock.bind(("127.0.0.1", 0))
	port = sock.getsockname()[1]

client = build_opener(ProxyHandler({}))


def request(endpoint, **values):
	data = urlencode(values).encode() if values else None
	with client.open(f"http://127.0.0.1:{port}/api/v2/app/{endpoint}", data, timeout=4) as response:
		return response.read()


with tempfile.TemporaryDirectory() as tmp:
	ext = "conf" if sys.platform.startswith("linux") else "ini"
	config = Path(tmp) / "qBittorrent/config" / ("qBittorrent." + ext)
	config.parent.mkdir(parents=True)
	# GUI builds require a stored password even with loopback authentication disabled.
	salt = secrets.token_bytes(16)
	digest = hashlib.pbkdf2_hmac("sha512", secrets.token_bytes(32), salt, 100000)
	password = b64encode(salt).decode() + ":" + b64encode(digest).decode()
	config.write_text(rf"""[WebUI]
Password_PBKDF2="@ByteArray({password})"
Enabled=true
Address=127.0.0.1
LocalHostAuth=false
CSRFProtection=false
[Network]
PortForwardingEnabled=false
[BitTorrent]
Session\DHTEnabled=false
Session\PeXEnabled=false
Session\LSDEnabled=false
Session\InterfaceAddress=127.0.0.1
""")
	proc = subprocess.Popen([Path(sys.argv[1]).resolve(), "--confirm-legal-notice", "--no-splash",
		f"--profile={tmp}", f"--webui-port={port}"])
	try:
		for attempt in range(60):
			if proc.poll() is not None:
				raise RuntimeError(f"GUI exited early: {proc.returncode}")
			try:
				prefs = json.loads(request("preferences"))
				break
			except OSError:
				if attempt == 59:
					raise
				time.sleep(1)
		with client.open(f"http://127.0.0.1:{port}/", timeout=4) as page:
			if b"<title>qBittorrent-ShieldEdition WebUI</title>" not in page.read():
				raise RuntimeError("Unexpected WebUI branding")
		key = "shield_ignore_private_torrents"
		target = not prefs[key]
		with client.open(f"http://127.0.0.1:{port}/api/v2/shield/autoStunStatus", timeout=4) as response:
			status = json.load(response)
		if not status["supported"] or status["enabled"]:
			raise RuntimeError("Expected a patched libtorrent and AutoSTUN disabled by default")
		strategy = "shield_autostun_strategy"
		request("setPreferences", json=json.dumps({key: target, strategy: "utp"}))
		saved = json.loads(request("preferences"))
		if saved[key] is not target or saved[strategy] != "utp":
			raise RuntimeError("Shield preference did not persist")
		print("GUI and Shield WebUI OK", request("version"))
		request("shutdown", unused="1")
		if proc.wait(timeout=20) != 0:
			raise RuntimeError(f"GUI crashed during shutdown: {proc.returncode}")
	finally:
		if proc.poll() is None:
			proc.kill()
			proc.wait()
