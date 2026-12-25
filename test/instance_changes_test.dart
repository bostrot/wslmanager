import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wsl2distromanager/api/mcp/mcp_server.dart';
import 'package:wsl2distromanager/api/mcp/wsl_mcp_tools.dart';
import 'package:wsl2distromanager/api/mcp/wsl_terminal_manager.dart';
import 'package:wsl2distromanager/api/vm/instance_changes.dart';
import 'package:wsl2distromanager/components/helpers.dart';

import 'vm_backend_test.dart' show FakeBackend;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late int notified;
  late StreamSubscription<void> sub;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    notified = 0;
    sub = InstanceChanges.stream.listen((_) => notified++);
  });

  tearDown(() => sub.cancel());

  /// Lets the broadcast stream deliver what was added.
  Future<void> settle() => Future<void>.delayed(Duration.zero);

  McpTool tool(
          {ToolRecording? recording,
          bool? changesInstances,
          Future<String> Function(Map<String, dynamic>)? handler}) =>
      McpTool(
        name: 't',
        description: '',
        inputSchema: const {'type': 'object', 'properties': {}},
        recording: recording,
        changesInstances: changesInstances,
        handler: handler ?? (_) async => 'ok',
      );

  test('a recorded tool tells the list after it ran', () async {
    expect(await tool(recording: const ToolRecording()).invoke({}), 'ok');
    await settle();
    expect(notified, 1);
  });

  test('a failed call still tells the list, and still throws', () async {
    final failing = tool(
        changesInstances: true,
        handler: (_) async => throw Exception('half done'));
    await expectLater(failing.invoke({}), throwsException);
    await settle();
    expect(notified, 1);
  });

  test('a read-only tool leaves the list alone', () async {
    await tool().invoke({});
    await tool(recording: const ToolRecording(), changesInstances: false)
        .invoke({});
    await settle();
    expect(notified, 0);
  });

  test('the MCP server goes through invoke', () async {
    final server = McpServer(
        serverName: 's',
        serverVersion: '1',
        tools: [tool(changesInstances: true)]);
    await server.handle({
      'jsonrpc': '2.0',
      'id': 1,
      'method': 'tools/call',
      'params': {'name': 't', 'arguments': {}},
    });
    await settle();
    expect(notified, 1);
  });

  test('stop, shutdown, delete and run_command count; list does not', () {
    final backend = FakeBackend();
    final tools = {
      for (final t
          in buildWslMcpTools(backend, WslTerminalManager(wslApi: backend)))
        t.name: t
    };
    for (final name in [
      'wsl_stop_distro',
      'wsl_shutdown',
      'wsl_unregister_distro',
      'wsl_run_command',
      'wsl_terminal_start',
    ]) {
      expect(tools[name]?.changesInstances, isTrue, reason: name);
    }
    for (final name in ['wsl_list_distros', 'wsl_distro_info']) {
      expect(tools[name]?.changesInstances, isFalse, reason: name);
    }
  });

  test('sandbox tools that can start the sandbox count', () {
    final backend = FakeBackend();
    final tools = {
      for (final t in buildSandboxTools(
          backend, WslTerminalManager(wslApi: backend), 'box'))
        t.name: t
    };
    expect(tools['sandbox_run_command']?.changesInstances, isTrue);
    expect(tools['sandbox_terminal_start']?.changesInstances, isTrue);
    expect(tools['sandbox_terminal_read']?.changesInstances, isFalse);
  });
}
