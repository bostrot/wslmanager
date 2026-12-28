import 'package:flutter_test/flutter_test.dart';
import 'package:wsl2distromanager/api/containers/container_ports.dart';

void main() {
  List<String> urls(String ports, {String? remoteHost}) =>
      publishedPorts(ports, remoteHost: remoteHost)
          .map((port) => '${port.url}')
          .toList();

  test('the IPv4 and IPv6 halves of a mapping are one address', () {
    expect(urls('0.0.0.0:8080->80/tcp, [::]:8080->80/tcp'),
        ['http://localhost:8080']);
    expect(urls('0.0.0.0:8080->80/tcp, :::8080->80/tcp'),
        ['http://localhost:8080']);
    expect(urls(':::8080->80/tcp'), ['http://localhost:8080']);
  });

  test('exposed-only and UDP ports have nothing to open', () {
    expect(urls(''), isEmpty);
    expect(urls('8448/tcp, 19090/tcp, 127.0.0.1:18008->8008/tcp'),
        ['http://127.0.0.1:18008']);
    expect(urls('0.0.0.0:5353->5353/udp'), isEmpty);
  });

  test('a port bound to one address is opened there', () {
    expect(urls('192.168.1.5:9000->9000/tcp'), ['http://192.168.1.5:9000']);
    expect(urls('[::1]:9000->9000/tcp'), ['http://[::1]:9000']);
  });

  test('the container port decides between http and https', () {
    // 443 on the host side is the scheme's default port, so it is not shown.
    expect(urls('0.0.0.0:9443->443/tcp, 0.0.0.0:443->8443/tcp'),
        ['https://localhost:9443', 'https://localhost']);
  });

  test('databases, SSH and the like are not offered to a browser', () {
    expect(urls('0.0.0.0:15432->5432/tcp, 0.0.0.0:2222->22/tcp'), isEmpty);
  });

  test('a range is spelled out, up to the limit', () {
    expect(urls('0.0.0.0:8080-8081->80-81/tcp'),
        ['http://localhost:8080', 'http://localhost:8081']);
    expect(urls('0.0.0.0:3000-3999->3000-3999/tcp'), hasLength(6));
  });

  test('a remote engine is reached at its host, except its loopback', () {
    expect(
        urls('0.0.0.0:8080->80/tcp, 127.0.0.1:9000->9000/tcp',
            remoteHost: 'winbox'),
        ['http://winbox:8080']);
  });

  test('text that is no mapping is ignored', () {
    expect(urls('n/a, ->, 80->x/tcp'), isEmpty);
  });
}
