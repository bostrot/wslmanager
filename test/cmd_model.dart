// What cmd.exe does with a command line, for tests that run elsewhere.
import 'package:wsl2distromanager/api/remote_command.dart';

/// The text `cmd /c` hands on for [line], or null when it would have ended the
/// command at an `&`, `|`, `<` or `>`.
String? throughCmd(String line) {
  // A quote at the start: it and the last one go. The exception for exactly
  // two quotes needs a line without special characters and changes nothing
  // the tests look at.
  if (line.startsWith('"')) {
    final last = line.lastIndexOf('"');
    line = line.substring(1, last) + line.substring(last + 1);
  }
  // Expanded in one pass: what an expansion leaves is not expanded again.
  line = line.replaceAll('%cd:~,%', '\u0000');
  if (RegExp('%[^%\u0000]+%').hasMatch(line)) return null;
  line = line.replaceAll('\u0000', '');
  final out = StringBuffer();
  var quoted = false;
  for (var i = 0; i < line.length; i++) {
    final char = line[i];
    if (char == '\r' || char == '\n') return null;
    if (char == '"') quoted = !quoted;
    if (!quoted && char == '^') {
      if (++i < line.length) out.write(line[i]);
      continue;
    }
    if (!quoted && '&|<>'.contains(char)) return null;
    out.write(char);
  }
  return out.toString();
}

/// How dart:io writes [args] behind `cmd /c` (`_windowsArgumentEscape`).
String dartCommandLine(List<String> args) => [
      for (final arg in args)
        arg.isEmpty || arg.contains(RegExp(r'[ \t"]'))
            ? windowsCommandLine([arg])
            : arg
    ].join(' ');

const List<String> awkwardArguments = [
  'x&echo second',
  'x&y',
  'a|b>c<d',
  'a^b^&c',
  '(x)',
  'say "hi" & y',
  'one"&y',
  '%PATH%',
  '%CMDCMDLINE:~-1%&y',
  r'$(id);`id`',
  "O'Neil",
  'Jörg Müller',
  r'C:\Program Files\x\',
];
