import 'package:wsl2distromanager/api/mcp/mcp_server.dart';
import 'package:wsl2distromanager/api/wsl_host.dart';
import 'package:wsl2distromanager/components/helpers.dart';

/// Keeps a conversation, or an MCP client, from using the names it learned on
/// one PC on another.
///
/// Neither can be told that the setting changed: the names are in a transcript
/// or in the client. So after a switch every tool that acts on an instance is
/// refused until the instances were listed on the PC chosen now.
class ToolHostGate {
  const ToolHostGate(this._pref);

  static const String listTool = 'wsl_list_distros';

  /// Where the PC last listed is kept; a transcript outlives the app.
  final String _pref;

  /// [tools], which work on [host], behind the gate.
  List<McpTool> wrap(WslHost host, List<McpTool> tools) {
    if (prefs.getString(_pref) == null) prefs.setString(_pref, host.target);
    return [
      for (final tool in tools)
        if (tool.name == listTool || _actsOnInstance(tool))
          McpTool(
            name: tool.name,
            description: tool.description,
            inputSchema: tool.inputSchema,
            recording: tool.recording,
            changesInstances: tool.changesInstances,
            handler: (arguments) => _call(host, tool, arguments),
          )
        else
          tool,
    ];
  }

  static bool _actsOnInstance(McpTool tool) {
    final properties = tool.inputSchema['properties'];
    return tool.changesInstances ||
        (properties is Map && properties.containsKey('distro'));
  }

  Future<String> _call(
      WslHost host, McpTool tool, Map<String, dynamic> arguments) async {
    if (tool.name == listTool) {
      final text = await tool.handler(arguments);
      prefs.setString(_pref, host.target);
      return text;
    }
    if (prefs.getString(_pref) != host.target) {
      // For the model or the client, so not translated.
      throw StateError('Nothing was done: the app now works with WSL on '
          '$host, and names from before may belong to another PC. Call '
          '$listTool first, then decide again.');
    }
    return tool.handler(arguments);
  }
}
