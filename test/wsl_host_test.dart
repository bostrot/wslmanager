import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shelf/shelf.dart';
import 'package:wsl2distromanager/api/ai_service.dart';
import 'package:wsl2distromanager/api/mcp/mcp_server.dart';
import 'package:wsl2distromanager/api/mcp/tool_host_gate.dart';
import 'package:wsl2distromanager/api/mcp/wsl_mcp_service.dart';
import 'package:wsl2distromanager/api/recipes/recipe_service.dart';
import 'package:wsl2distromanager/api/vm/vm_backend.dart';
import 'package:wsl2distromanager/api/vm/vm_platform.dart';
import 'package:wsl2distromanager/api/web/web_dashboard_service.dart';
import 'package:wsl2distromanager/api/wsl_host.dart';
import 'package:wsl2distromanager/components/action_guard.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/components/notify.dart';

import 'fake_provisioning_backend.dart';
import 'mocks.dart';

const _other = 'user@otherpc';

/// Answers with an instance named after the PC it was built for.
class _Backend extends ScriptedBackend {
  @override
  Future<Instances> list(bool showDocker) async {
    final names = [host.isRemote ? 'there' : 'here'];
    return lastDistroList = Instances(names, names);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    vmBackendBuilder = _Backend.new;
  });

  tearDown(() async {
    await WslMcpService().stop();
    await WebDashboardService().stop();
    vmBackendBuilder = defaultVmBackendBuilder;
  });

  void chooseOther() => WslHost.choose(enabled: true, target: _other);

  test('a target that cannot be used means this PC', () {
    WslHost.choose(enabled: true, target: '-oProxyCommand=x');
    expect(WslHost.current, WslHost.thisPc);
    expect(prefs.getString(WslHost.targetPref), isNull);
  });

  test('switching off keeps the target for the next time', () {
    chooseOther();
    WslHost.choose(enabled: false);
    expect(WslHost.current.isRemote, isFalse);
    WslHost.choose(enabled: true);
    expect(WslHost.current.target, _other);
  });

  test('tells listeners about another PC, not about the same one', () {
    var calls = 0;
    void listen() => calls++;
    WslHost.changed.addListener(listen);
    addTearDown(() => WslHost.changed.removeListener(listen));
    chooseOther();
    chooseOther();
    expect(calls, 1);
  });

  test('work keeps its PC over a switch, also in what it starts later',
      () async {
    final gate = Completer<void>();
    final work = WslHost.current.run(() async {
      await gate.future;
      return vmBackend().host;
    });
    chooseOther();
    gate.complete();
    expect(await work, WslHost.thisPc);
    expect(vmBackend().host.target, _other);
  });

  test('a long-lived holder follows the switch, a held backend does not', () {
    final following = FollowingBackend();
    final held = following.value;
    expect(identical(following.value, held), isTrue);
    chooseOther();
    expect(held.host, WslHost.thisPc);
    expect(following.value.host.target, _other);
  });

  test('the MCP server answers for the PC chosen now', () async {
    late Handler handler;
    await WslMcpService(serverFactory: (h, address, port) async {
      handler = h;
      return MockHttpServer();
    }).start();
    Future<String> list() async {
      final response = await handler(Request(
          'POST', Uri.parse('http://127.0.0.1:59133/'),
          headers: {
            'authorization': 'Bearer ${WslMcpService().token}',
            'content-type': 'application/json',
          },
          body: json.encode({
            'jsonrpc': '2.0',
            'id': 1,
            'method': 'tools/call',
            'params': {'name': 'wsl_list_distros', 'arguments': {}},
          })));
      return response.readAsString();
    }

    expect(await list(), contains('here'));
    chooseOther();
    expect(await list(), contains('there'));
  });

  test('the dashboard shows the PC chosen now', () async {
    late Handler handler;
    await WebDashboardService(serverFactory: (h, address, port) async {
      handler = h;
      return MockHttpServer();
    }).start();
    Future<String> state() async => (await handler(Request(
            'GET', Uri.parse('http://127.0.0.1:59134/api/state'),
            headers: {'x-dashboard-token': WebDashboardService().token})))
        .readAsString();

    expect(await state(), contains('"here"'));
    chooseOther();
    expect(await state(), contains('"there"'));
  });

  test('the chat uses the PC chosen now', () async {
    Future<String> list() => AiService()
        .tools
        .firstWhere((tool) => tool.name == 'wsl_list_distros')
        .handler({});
    expect(await list(), contains('here'));
    chooseOther();
    expect(await list(), contains('there'));
  });

  test('a click in the list of another PC is refused with a message', () async {
    final messages = <String>[];
    Notify();
    Notify.message = (msg,
        {duration,
        severity = InfoBarSeverity.info,
        loading = false,
        useWidget = false,
        leadingIcon = true,
        dynamic widget}) {
      messages.add('${severity.name}: $msg');
    };
    final guard = ActionGuard();
    var ran = 0;
    chooseOther();
    await guard.run('box', 'clean', () async => ran++,
        listedOn: WslHost.thisPc);
    await guard.once('box/copy', () => ran++, listedOn: WslHost.thisPc);
    expect(guard.begin('box', 'stop', listedOn: WslHost.thisPc), isNull);
    expect(ran, 0);
    expect(messages, List.filled(3, 'error: wslhostchanged-text'));

    await guard.run('box', 'clean', () async => ran++,
        listedOn: WslHost.current);
    expect(ran, 1);
  });

  test('an action holds the name on its own PC only', () {
    final guard = ActionGuard();
    final hold = guard.begin('box', 'clean');
    chooseOther();
    expect(guard.actionOn('box'), isNull);
    WslHost.choose(enabled: false);
    expect(guard.actionOn('box'), 'clean');
    hold!.done();
  });

  test('the dashboard refuses a button of the list of another PC', () async {
    late Handler handler;
    await WebDashboardService(serverFactory: (h, address, port) async {
      handler = h;
      return MockHttpServer();
    }).start();
    Future<int> stop(String listedOn) async => (await handler(Request(
            'POST',
            Uri.parse('http://127.0.0.1:59134/api/instances/here/stop'),
            headers: {
              'x-dashboard-token': WebDashboardService().token,
              WebDashboardService.hostHeader: listedOn,
            })))
        .statusCode;
    expect(await stop(''), 200);
    chooseOther();
    expect(await stop(''), 409);
    expect(await stop(_other), 200);
  });

  test('an MCP client has to list again after a switch', () async {
    final asked = <String>[];
    Future<String> stop(WslHost host) => const ToolHostGate('Test')
        .wrap(host, [
          McpTool(
              name: 'stop',
              description: '',
              inputSchema: const {
                'properties': {'distro': {}}
              },
              handler: (_) async {
                asked.add(host.target);
                return '';
              }),
        ])
        .single
        .handler({'distro': 'box'});
    await stop(WslHost.thisPc);
    await expectLater(stop(WslHost.of(_other)), throwsStateError);
    expect(asked, ['']);
  });

  test('a recipe waits for the instance on its own PC', () async {
    await prefs.setString(RecipeService.pendingKey('box'), 'recipe');
    expect(RecipeService.hasPending('box', WslHost.thisPc), isTrue);
    expect(RecipeService.hasPending('box', WslHost.of(_other)), isFalse);
  });
}
