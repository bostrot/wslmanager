// Canonical argument builders for every `wsl.exe` invocation that runs
// something *inside* a distro.
//
// ## Why this file exists
//
// `wsl.exe <options> <command…>` does **not** exec the command it is given.
// It re-joins its argv into a single string and hands that string to the
// distro's *default shell*, which parses it a second time — destroying one
// level of quoting. So `bash -c '<script>'` arrives inside the distro as:
//
// ```sh
// bash -c <first word of the script>   # a throwaway child process
// <the rest of the script>             # runs in the OUTER shell
// ```
//
// Measured live against a real distro on 2026-08-28:
// `bash -c 'X=hello; echo [$X]'` printed `[]`, because the assignment
// happened in the throwaway child, and `$BASH_EXECUTION_STRING` came back as
// `bash -c echo …` rather than the script. That is what made
// `AiWorkspaceService`'s status probe `_s=$(…)` permanently empty (so the
// `running` branch could never be taken for any tool), what silently defeated
// `set -o pipefail` on installs, and — when the command string contains a
// newline, so the outer shell's re-parse fails on its second line — what
// produced the user-reported `bash: -c: line 2: syntax error near unexpected
// token '2'`.
//
// The full write-up, with two runnable reproductions, is in
// `.maestro/playbooks/2026-08-28-WSL-Manager-Backlog-Audit/Working/`.
//
// ## The rule
//
// **Never rely on wsl.exe's default-shell re-parse.** Every in-distro
// invocation goes through one of the two builders below:
//
// * [wslExecArgs] when you have real argv — it reaches the distro intact.
// * [wslShellArgs] when you have a shell *script* (pipes, `;`, `&&`, `>>`,
//   `$(…)`, quoting) — it is handed to `bash -c` as one argument.
//
// Splitting a command string yourself and appending the pieces (the old
// `splitShellArgs()` + `wsl -d X <pieces…>` pattern) is the worst of both:
// the split strips the quotes, and the re-join then feeds the unquoted result
// to a shell. `echo 'u ALL=(ALL) NOPASSWD:ALL' >> /etc/sudoers.d/x` came out
// the other side as a bash syntax error on the bare `(`.
//
// The only invocations that legitimately skip these builders are the ones
// with **no** in-distro command at all — `wsl -d X -u root` for an
// interactive stdin-driven shell ([WSLApi.startShell], [WSLApi.execCmds]),
// terminal launches that deliberately want the default shell (`start()`
// appends `;/bin/sh` to keep the window open), and host-level management
// verbs (`--list`, `--import`, `--terminate`, `--mount`, …), where `--exec`
// is not even valid.

import 'package:wsl2distromanager/components/helpers.dart'
    show splitShellArgs;

/// The `wsl.exe` option that skips the distro's default shell and execs the
/// remaining argv directly. `-e` is the short spelling; `--shell-type none`
/// behaves identically but is newer and less widely supported.
const String kWslExecFlag = '--exec';

List<String> _distroPrefix(String distro, String? user) => [
      '-d',
      distro,
      if (user != null && user.isNotEmpty) ...['-u', user],
    ];

/// Arguments for running [argv] inside [distro], with argv preserved exactly.
///
/// Use this when there is nothing to interpret — a program and its
/// parameters. No shell runs inside the distro at all, so metacharacters in
/// [argv] are literal, which is what you want for values that came from user
/// input or a path.
///
/// Pass [user] to run as somebody other than the distro's default user.
List<String> wslExecArgs(String distro, List<String> argv, {String? user}) {
  return [
    ..._distroPrefix(distro, user),
    kWslExecFlag,
    ...argv,
  ];
}

/// Arguments for running the shell [script] inside [distro] through
/// `bash -c` (or [shell]).
///
/// [script] is passed as a *single* argument, so it may contain anything a
/// shell understands. Do not pre-split it.
///
/// Shell-quoting note that keeps biting: because this ends up in
/// `Process.run(..., runInShell: false)`, a double quote inside [script]
/// reaches bash literally. Prefer single quotes in the scripts you build.
///
/// Pass `shell: 'sh'` for anything the app runs against a distro it did not
/// choose. `bash` is not in the base image of every catalogue entry — Alpine's
/// minirootfs has none, and `--exec bash -c …` there fails outright with
/// `execvpe(bash) failed: No such file or directory`. Only scripts aimed at a
/// distro this app installed itself (the AI workspace) may assume bash.
List<String> wslShellArgs(
  String distro,
  String script, {
  String? user,
  String shell = 'bash',
}) {
  return wslExecArgs(distro, [shell, '-c', script], user: user);
}

/// The arguments that run [startCmd] in the distro's default shell and leave
/// a shell open behind it, for a terminal window.
///
/// A command may end in `;` of its own, as images write it (`daemon off;`).
/// A second one behind it is a syntax error, and the window closed at once.
List<String> startCommandArgs(String startCmd) {
  final args = splitShellArgs(startCmd);
  // A word with a space in it reaches the shell in quotes: its `;` is text.
  while (args.isNotEmpty && !args.last.contains(RegExp(r'\s'))) {
    final word = args.last.replaceFirst(RegExp(r';+$'), '');
    if (word == args.last) break;
    args.removeLast();
    if (word.isNotEmpty) args.add(word);
  }
  if (args.isEmpty) return args;
  // `&` ends a command as well.
  final background = args.last.endsWith('&') && !args.last.endsWith('&&');
  return [...args, background ? '/bin/sh' : ';/bin/sh'];
}

/// [executable] and [args] for `cmd /c`, which is what `runInShell: true` is
/// on Windows, so that the program gets every argument as it is written here.
///
/// Everything started that way goes through this; test/cmd_command_test.dart
/// fails on a place that does not.
(String, List<String>) cmdCommand(String executable, List<String> args) {
  // A quote at the start of the line makes cmd.exe drop it and the last one.
  // `start` in front keeps the line as it is; its first argument is a title.
  if (executable.contains(RegExp(r'[\s"&|<>^()%]'))) {
    return ('start', escapeCmdArgs(['', executable, ...args]));
  }
  return (executable, escapeCmdArgs(args));
}

/// The program and leading arguments behind the terminal [setting]: the path
/// of a program, or a command like `wezterm start --`. `%NAME%` stands for an
/// entry of [environment].
(String, List<String>) terminalCommand(
    String setting, Map<String, String> environment) {
  final names = {
    for (final entry in environment.entries)
      entry.key.toUpperCase(): entry.value,
  };
  final text = setting.trim().replaceAllMapped(
      RegExp('%([^%]+)%'), (m) => names[m[1]!.toUpperCase()] ?? m[0]!);
  if (text.contains(RegExp(r'[\\/:]'))) return (text, const []);
  final words = text.split(RegExp(r'\s+'));
  return (words.first, words.sublist(1));
}

/// Whether [args] reach [terminal], a program from the settings, unchanged.
///
/// A batch file goes through cmd.exe once more, with nothing left of the
/// escaping, so only a program that is certainly none gets everything.
bool canHandToTerminal(String terminal, List<String> args) =>
    RegExp(r'(^wt|\.(exe|com))$', caseSensitive: false).hasMatch(terminal) ||
    !args.any((arg) => arg.contains(RegExp(r'[&|<>^%!"\r\n]')));

/// [args] with what cmd.exe acts on escaped. See [cmdCommand].
///
/// dart:io quotes an argument for the program that receives it, not for the
/// `cmd /c` in between. cmd.exe takes `^` as an escape outside quotes only,
/// and counts every `"` dart:io writes, the escaped ones too. `%` is active
/// inside quotes as well and is kept by putting an expansion to nothing behind
/// it. A line break ends the command, so it becomes a space.
List<String> escapeCmdArgs(List<String> args) {
  var quoted = false;
  return [
    for (final arg in args.map((a) => a.replaceAll(RegExp(r'[\r\n]+'), ' ')))
      () {
        final quotes = arg.contains(RegExp(r'[ \t"]'));
        if (quotes) quoted = !quoted;
        final out = StringBuffer();
        for (final char in arg.split('')) {
          if (char == '"') quoted = !quoted;
          if (char == '%') {
            out.write('%%cd:~,%');
            continue;
          }
          if (!quoted && '&|<>^()'.contains(char)) out.write('^');
          out.write(char);
        }
        if (quotes) quoted = !quoted;
        return out.toString();
      }(),
  ];
}

/// In-distro paths this app is willing to interpolate into a shell script.
///
/// Absolute, and built only from characters no shell interprets — no space,
/// no quote, no `$`, no `;`. [wslShellArgs] hands its script to `bash -c`, so
/// a path that reaches it unquoted is code; `/etc/wsl.conf; rm -rf /` would
/// be two commands. Every path this app writes to (`/etc/wsl.conf`,
/// `/etc/wsl-distribution.conf`, `/etc/oobe.sh`) matches, so the guard costs
/// nothing and closes the one hole the base64 payload encoding does not:
/// the payload is safe, the *destination* was not.
///
/// A path that fails this is not quoted-and-passed — it is refused. There is
/// no legitimate caller with a space in an `/etc` path, and a guard that
/// silently rewrites its input is harder to reason about than one that says no.
bool isPlainDistroPath(String path) =>
    RegExp(r'^/[A-Za-z0-9._/-]+$').hasMatch(path);
