# Focused Shield runtime test

Run from the repository root:

```console
mkdir -p .work/logs
python3 tests/runtime-antileech.py >.work/logs/runtime-antileech.log 2>&1
```

Requires Docker, the `shield-core-deps:local` image and the existing
`.work/build-lt2/qbittorrent-nox` binary. This test does not build anything.
It creates its own profile, complete public/private torrent payloads and local
HTTP tracker/subscription server. DHT, PEX, LSD, GeoIP downloads, hostname
lookups and port forwarding are disabled. WebUI and torrent listeners bind
to localhost, using independently selected ports. No public tracker is used.

The test creates and stops only its own named Docker container. Temporary
profiles, torrent files and captured container logs stay in
`.work/runtime-test/<process-id>/`; no existing qBittorrent profile is modified.
Each successful assertion prints `PASS`; a failed assertion exits nonzero.
The final success marker is `RESULT PASS`, followed by the container cleanup
exit status.

An alternate existing executable and dynamic library directory can be selected
using container paths:

```console
python3 tests/runtime-antileech.py \
  --binary /work/build-lt119/qbittorrent-nox \
  --library-path /work/lt119-prefix/lib
```

Coverage includes preference roundtrips and invalid-regex atomic rejection,
real BitTorrent/BEP10 rule rejection, private exemptions and their toggle,
rejection counters, raw binary peer/client identifiers through Base64,
native peer fields, and public/private client fingerprints. It also checks
unknown-peer zero IDs/empty versions, incoming shadow request suppression,
non-BEP10 peers, delayed valid versions, private shadow exemption and localhost
HTTP subscription filtering, including removal of the subscription cache.
An all-zero ID is also tested with Shield's unknown filter disabled: when
libtorrent itself rejects that handshake first, it is not expected to increment
Shield's rejection counter. `wire.json` retains actual sent handshake bytes and
received frames; preference, torrent and qBittorrent log snapshots are retained
alongside it.

Limits: HTML-like comments are checked as JSON data, not rendered in a browser.
The missing-BEP10-version 30-second timeout and outgoing shadow `write_request`
hook (the local downloading direction) are not covered. The shadow test uses
an unchoked, complete local seed and verifies an actual piece transfer before
enabling suppression, so choking is not mistaken for filtering. Port selection
has the usual short bind-to-launch race; rerun if a selected port is occupied.
