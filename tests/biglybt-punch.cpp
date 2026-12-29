// Offline Azureus DHT rendezvous test. The wire addresses are TEST-NET
// placeholders. No datagram leaves the process.
#include "biglybtpunch.h"

#include <cstdio>
#include <cstdlib>
#include <QDataStream>
#include <QIODevice>

using namespace std::chrono_literals;
using AutoStun::Endpoint;

namespace
{
	constexpr Endpoint Seed {0xc0000201, 6881};
	constexpr Endpoint Relay {0xcb00710a, 6881};
	constexpr Endpoint Alice {0xc000020b, 5001};
	constexpr Endpoint Bob {0xc633640c, 5002};
	constexpr int AliceMapped = 41001;
	constexpr int BobMapped = 41002;

	void check(bool ok, const char *what)
	{
		if (!ok)
		{
			std::fprintf(stderr, "Failed: %s\n", what);
			std::exit(1);
		}
	}

	QByteArray bootstrapReply(const QByteArray &request)
	{
		QByteArray packet;
		QDataStream out(&packet, QIODevice::WriteOnly);
		out << quint32(1029);
		out.writeRawData(request.constData() + 12, 4);
		out.writeRawData(request.constData(), 8);
		out << quint8(51) << quint8(0) << quint32(0) << quint32(1) << quint8(0)
			<< quint32(0) << quint32(1) << quint32(100) << quint8(0) << quint16(1)
			<< quint8(1) << quint8(51) << quint8(4) << Relay.ip << quint16(Relay.port);
		return packet;
	}
}

static void simulate(const bool dropFirstProbe)
{
	using Time = std::chrono::steady_clock::time_point;
	auto now = Time {} + 1h;
	BiglyBTPunch alice({0, Alice.port}, false), bob({0, Bob.port}, true), relay(Relay, true);
	const Endpoint target {Bob.ip, BobMapped};
	const int bobDirect = dropFirstProbe ? BobMapped : 42002;
	int stores = 0, connects = 0, probes = 0, retries = 0;
	bool bobOnline = true;
	QByteArray connectRequest, inbound;
	const auto advance = [&](int steps)
	{
		for (int i = 0; i < steps; ++i, now += 100ms)
		{
			const auto tick = [&](BiglyBTPunch &node, Endpoint source, int mapped)
			{
				node.tick([&](quint32 ip, int port, const char *data, int size)
				{
					const QByteArray packet(data, size);
					const Endpoint to {ip, port};
					if (to == Seed)
					{
						check(size == 72 && data[11] == 4, "seed FIND_NODE");
						node.receive(Seed, bootstrapReply(packet), now);
						return;
					}
					if (to == Relay)
					{
						if (size == 108 && data[11] == 2)
							++stores;
						relay.receive({source.ip, mapped}, packet, now);
						return;
					}
					if (source == Relay)
					{
						if (packet.endsWith("4:typei4ee"))
						{
							++connects;
							connectRequest = packet;
						}
						if (ip == Bob.ip)
						{
							check(port == BobMapped, "relay used Bob's observed port");
							if (bobOnline)
								bob.receive(Relay, packet, now);
						}
						else
						{
							check(ip == Alice.ip && port == AliceMapped, "relay used Alice's observed port");
							alice.receive(Relay, packet, now);
						}
						return;
					}
					if (source == Bob)
					{
						check(ip == Alice.ip && port == AliceMapped, "passive probe destination");
						if (packet.endsWith("d4:typei6ee"))
						{
							++probes;
							if (dropFirstProbe && (probes == 1))
								return;
							inbound = packet;
						}
						alice.receive({Bob.ip, bobDirect}, packet, now);
					}
					else
					{
						check(ip == Bob.ip && (port == bobDirect || port == BobMapped), "probe destination");
						bob.receive({Alice.ip, AliceMapped}, packet, now);
					}
				}, source == Relay ? QList<quint32>{} : QList<quint32>{Seed.ip}, now);
			};
			tick(alice, Alice, AliceMapped);
			if (bobOnline)
				tick(bob, Bob, BobMapped);
			tick(relay, Relay, Relay.port);
		}
	};

	advance(35);
	check(stores == 2, "both bindings published");
	const auto retry = [&](int port)
	{
		check(port == bobDirect, "retry uses observed UDP port");
		++retries;
	};
	check(alice.start(target, retry, now), "start punch");
	advance(55);
	check(connects == 1 && probes == (dropFirstProbe ? 2 : 1) && retries == 1, "bind -> punch -> connect -> tunnel -> retry");
	check(!bob.receive({Alice.ip, AliceMapped}, connectRequest, now), "reject untrusted CONNECT");
	check(!alice.receive({Bob.ip, BobMapped}, inbound, now), "ignore stale tunnel");

	check(bob.start(Alice, [&](int port)
	{
		check(port == AliceMapped, "reverse retry port");
		++retries;
	}, now), "reverse punch");
	advance(55);
	check(connects == 2 && retries == 2, "peers can exchange roles");

	// Keep the lease alive beyond its original five minutes, then stop Bob.
	for (int i = 0; i < 7; ++i)
	{
		now += 50s;
		advance(10);
	}
	check(alice.start(target, retry, now), "renewed binding");
	advance(55);
	check(connects == 3 && retries == 3, "binding survives regular keepalives");
	bobOnline = false;
	now += 5min + 1s;
	advance(5);
	check(alice.start(target, retry, now), "retry after lease expiry");
	advance(35);
	check(connects == 3 && retries == 3, "expired binding cannot be used");
}

int main()
{
	simulate(false);
	simulate(true);
	std::puts("PASS: both directions, DHT publication, relay, lost probe, direct port and lease expiry");
}
