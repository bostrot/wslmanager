/// A published TCP port a browser can be pointed at.
class PublishedPort {
  /// The port on the engine's host, the one to connect to.
  final int hostPort;
  final Uri url;

  const PublishedPort(this.hostPort, this.url);
}

/// Container ports that speak something a browser cannot show: SSH, mail,
/// DNS, databases, caches and brokers. A button for one would only ever open
/// an error page.
const _notForBrowsers = {
  22, 25, 53, 110, 143, 465, 587, 993, 995, //
  1433, 1521, 1883, 3306, 5432, 5672, 6379, 9042, 9092, 11211, 27017,
};

const _httpsPorts = {443, 8443};

/// `<address>:<host port(s)>-><container port(s)>/tcp`, the address being
/// absent, IPv4, `[::]` or Docker's older bare `::`.
final RegExp _mapping =
    RegExp(r'^(?:(.*):)?(\d+)(?:-(\d+))?->(\d+)(?:-(\d+))?/tcp$');

/// The browser addresses behind the `Ports` text of `docker ps` and its kin,
/// e.g. `0.0.0.0:8080->80/tcp, [::]:8080->80/tcp, 6379/tcp`.
///
/// Ports that are only exposed, not published, have no host side and are
/// left out, as are UDP ports. The IPv4 and IPv6 halves of one mapping count
/// once. [remoteHost] is the machine the engine runs on when that is not
/// this one; a port bound to that machine's loopback is unreachable from
/// here and is left out too. A published range can be hundreds of ports
/// long, so at most [limit] are returned.
List<PublishedPort> publishedPorts(
  String ports, {
  String? remoteHost,
  int limit = 6,
}) {
  final found = <int, PublishedPort>{};
  for (final part in ports.split(',')) {
    final match = _mapping.firstMatch(part.trim());
    if (match == null) continue;
    final host = _hostFor(match.group(1) ?? '', remoteHost);
    if (host == null) continue;
    final first = int.parse(match.group(2)!);
    final last = int.parse(match.group(3) ?? match.group(2)!);
    final target = int.parse(match.group(4)!);
    for (var port = first; port <= last && found.length < limit; port++) {
      final inside = target + port - first;
      if (port < 1 || port > 65535 || _notForBrowsers.contains(inside)) {
        continue;
      }
      found.putIfAbsent(
        port,
        () => PublishedPort(
          port,
          Uri(
            scheme: _httpsPorts.contains(inside) ? 'https' : 'http',
            host: host,
            port: port,
          ),
        ),
      );
    }
  }
  return found.values.toList();
}

/// Where to reach a port bound to [address], or null when it cannot be
/// reached from this machine.
String? _hostFor(String address, String? remoteHost) {
  final bare = address.replaceAll('[', '').replaceAll(']', '');
  if (const {'', '0.0.0.0', '::', '*'}.contains(bare)) {
    return remoteHost ?? 'localhost';
  }
  if (bare == '::1' || bare.startsWith('127.')) {
    return remoteHost == null ? bare : null;
  }
  return bare;
}
