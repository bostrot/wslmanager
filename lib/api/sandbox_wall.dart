// What keeps a WSL sandbox apart from Windows.
//
// `/etc/wsl.conf` alone is a setting, and root inside an instance can change
// it. So nothing the model asks for runs as root, and nothing it asks for runs
// at all before the launcher below has looked at the state of the instance:
//
//  * `wsl.conf` switches the Windows drives and Windows programs off. It is
//    written by the first start of the instance, which runs nothing else, and
//    the instance is stopped afterwards so that it applies.
//  * the launcher is the only way in. It starts as root, refuses unless the
//    settings are in force, and then gives up root for good: ordinary user, no
//    way to gain rights, and only the kinds of sockets a program needs for
//    itself and for the network.
//  * packages are the one thing that needs root. They go through a mode of the
//    launcher that takes package names and nothing else.
//
// WSL is not a strong wall: the instances of one PC share a kernel and a
// network. See doc/sandbox.md for what this does not cover.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:wsl2distromanager/api/vm/vm_backend.dart';
import 'package:wsl2distromanager/api/wsl.dart';
import 'package:wsl2distromanager/api/wsl_args.dart';
import 'package:wsl2distromanager/components/helpers.dart';

/// The sandbox could not be shown to be apart from Windows, so nothing was run.
class SandboxNotApart implements Exception {
  const SandboxNotApart(this.reason);

  /// For the log and the model. What the user reads is `sandbox-notapart-text`.
  final String reason;

  /// What [toString] starts with; the chat panel looks for it.
  static const String code = 'sandbox-not-apart';

  @override
  String toString() => '$code: The sandbox could not be shown to be apart '
      'from Windows, so nothing was run. $reason'.trim();
}

class SandboxWall {
  const SandboxWall(this.api, this.distro);

  final WSLApi api;
  final String distro;

  /// The ordinary user everything the model asks for runs as.
  static const String user = 'sandbox';

  /// The one folder the file tools work in.
  static const String workFolder = '/home/$user/work';

  static const String launcher = '/usr/local/libexec/wslm-sandbox';

  /// Counts up when a sandbox has to be made again to be safe.
  static const int version = 1;

  /// The exit code and the start of the line of a launcher that refused.
  static const int refusedExitCode = 97;
  static const String refusedMarker = 'wslm-sandbox-refused: ';

  /// The images a sandbox can be made from. The launcher needs Perl and the
  /// package tool needs apt; both are part of every Ubuntu and Debian.
  static bool supportsImage(String name) =>
      RegExp(r'^(ubuntu|debian)\b', caseSensitive: false).hasMatch(name.trim());

  static String _markKey(WSLApi api, String distro) =>
      api.host.key('SandboxApart_$distro');

  /// Whether this app set the sandbox up this way. Kept on the host: in a
  /// sandbox of an older version the model was root, so nothing found inside
  /// one can be believed.
  bool get isMarked => prefs.getInt(_markKey(api, distro)) == version;

  Future<void> forget() => prefs.remove(_markKey(api, distro));

  /// Sets up a sandbox that was just imported and has never been started.
  /// Throws when any step fails; the caller then removes the instance.
  Future<void> build() async {
    await forget();
    final bytes = utf8.encode(launcherSource);
    // In pieces, because a command line has an end, and an early one on a
    // remote PC.
    const piece = 1500;
    for (var at = 0; at < bytes.length; at += piece) {
      final end = at + piece < bytes.length ? at + piece : bytes.length;
      final payload = base64.encode(bytes.sublist(at, end));
      await _setup(at == 0
          ? "mkdir -p /usr/local/libexec && printf %s '$payload' | "
              'base64 -d > $launcher'
          : "printf %s '$payload' | base64 -d >> $launcher");
    }
    final conf = base64.encode(utf8.encode(wslConf));
    await _setup([
      'set -e',
      'rm -f /etc/wsl.conf',
      "printf %s '$conf' | base64 -d > /etc/wsl.conf",
      'chown root:root /etc/wsl.conf $launcher',
      'chmod 0644 /etc/wsl.conf',
      'chmod 0755 $launcher',
      'useradd --create-home --user-group --shell /bin/bash $user',
      'install -d -o $user -g $user -m 0755 $workFolder',
      // A service that a package starts would run outside the launcher.
      r"printf '#!/bin/sh\nexit 101\n' > /usr/sbin/policy-rc.d",
      'chmod 0755 /usr/sbin/policy-rc.d',
      'sync',
    ].join('\n'));
    // wsl.conf is read when an instance starts.
    await api.stop(distro);
    await _launch(['check']);
    await prefs.setInt(_markKey(api, distro), version);
  }

  Future<void> _setup(String script) async {
    final out = await api.runVerb(
        ['--cd', '/', ...wslShellArgs(distro, script, user: 'root', shell: 'sh')],
        timeout: const Duration(minutes: 2));
    if (!out.ok) {
      throw SandboxNotApart('The sandbox could not be set up. '
          '${out.stderr.trim()}'.trim());
    }
  }

  /// Throws [SandboxNotApart] unless the sandbox is apart right now.
  Future<void> check() async {
    _requireMark();
    await _launch(['check']);
  }

  List<String> _launcherArgs(List<String> arguments) => [
        '--cd',
        '/',
        ...wslExecArgs(distro, [launcher, ...arguments], user: 'root'),
      ];

  Future<VmCommandOutput> _launch(List<String> arguments,
      {Duration timeout = const Duration(minutes: 2)}) async {
    final out = await api.runVerb(_launcherArgs(arguments), timeout: timeout);
    final refused = out.exitCode == refusedExitCode &&
        out.stderr.contains(refusedMarker);
    final unproven = arguments.first == 'check' &&
        !(out.ok && out.stdout.trim() == 'apart');
    if (refused || unproven) {
      // Perl may complain about the locale first.
      throw SandboxNotApart(out.stderr.split(refusedMarker).last.trim());
    }
    return VmCommandOutput(out.exitCode, out.stdout, out.stderr);
  }

  void _requireMark() {
    if (!isMarked) {
      throw const SandboxNotApart(
          'This sandbox was made by an older version of the app.');
    }
  }

  /// Runs [command] with bash as [user], in [cwd] or the work folder.
  Future<VmCommandOutput> run(String command,
      {String cwd = '', Duration timeout = const Duration(minutes: 5)}) async {
    _requireMark();
    return _launch([
      'run',
      cwd.isEmpty ? workFolder : cwd,
      '/bin/bash',
      '-c',
      command,
    ], timeout: timeout);
  }

  /// A shell that reads its commands from stdin, as [user].
  Future<Process> startShell() async {
    _requireMark();
    return api
        .startVerb(_launcherArgs(['run', workFolder, '/bin/bash']));
  }

  /// Installs [packages] with apt, which is all that ever runs as root.
  Future<VmCommandOutput> install(List<String> packages,
      {Duration timeout = const Duration(minutes: 30)}) async {
    _requireMark();
    for (final name in packages) {
      if (!isPackageName(name)) {
        throw ArgumentError('Not a package name: $name');
      }
    }
    if (packages.isEmpty) throw ArgumentError('packages is required');
    return _launch(['install', ...packages], timeout: timeout);
  }

  /// A plain package name: no option, file, version or removal.
  static bool isPackageName(String name) =>
      name.length <= 100 &&
      RegExp(r'^[a-z0-9][a-z0-9+.-]*[a-z0-9+]$').hasMatch(name);

  /// [path] as an absolute path in the work folder, or null when it is not in
  /// there. Links are followed inside the sandbox, by the scripts below.
  static String? inWorkFolder(String path) {
    if (path.contains(RegExp(r'[\x00-\x1f]'))) return null;
    final absolute = path.startsWith('/') ? path : '$workFolder/$path';
    final parts = <String>[];
    for (final part in absolute.split('/')) {
      if (part.isEmpty || part == '.') continue;
      if (part == '..') {
        if (parts.isNotEmpty) parts.removeLast();
        continue;
      }
      parts.add(part);
    }
    final plain = '/${parts.join('/')}';
    return plain.startsWith('$workFolder/') ? plain : null;
  }

  static String _requireInside(String path) {
    final inside = inWorkFolder(path);
    if (inside == null) {
      throw ArgumentError('Only files in $workFolder can be used: $path');
    }
    return inside;
  }

  static const String _readScript = r'''
file=$(realpath -e -- "$1") || exit 3
case "$file" in "$2"/*) ;; *) exit 4 ;; esac
[ -f "$file" ] || exit 3
exec cat -- "$file"
''';

  static const String _writeScript = r'''
file=$(realpath -m -- "$1") || exit 3
case "$file" in "$2"/*) ;; *) exit 4 ;; esac
mkdir -p -- "$(dirname -- "$file")" || exit 3
printf %s "$3" | base64 -d > "$file" || exit 3
''';

  Future<String> readFile(String path) async {
    _requireMark();
    final file = _requireInside(path);
    final out = await _fileScript(_readScript, [file]);
    _explain(out, path, 'read');
    return out.stdout;
  }

  Future<void> writeFile(String path, String content) async {
    _requireMark();
    final file = _requireInside(path);
    final out = await _fileScript(
        _writeScript, [file], [base64.encode(utf8.encode(content))]);
    _explain(out, path, 'write');
  }

  Future<VmCommandOutput> _fileScript(String script, List<String> file,
          [List<String> more = const []]) =>
      _launch([
        'run',
        workFolder,
        '/bin/sh',
        '-c',
        script,
        'sh',
        ...file,
        workFolder,
        ...more,
      ]);

  static void _explain(VmCommandOutput out, String path, String verb) {
    if (out.exitCode == 0) return;
    if (out.exitCode == 4) {
      throw ArgumentError('Only files in $workFolder can be used: $path');
    }
    throw StateError('Could not $verb $path.');
  }

  /// The whole `/etc/wsl.conf` of a sandbox. The launcher compares the file
  /// with this text.
  ///
  /// No `[user] default`: a terminal the user opens on the sandbox then does
  /// not read start-up files the model could have written.
  static const String wslConf = '''
[automount]
enabled=false
mountFsTab=false
[interop]
enabled=false
appendWindowsPath=false
[boot]
systemd=false
[gpu]
enabled=false
[general]
guiApplications=false
''';

  /// Perl, because it is in every Ubuntu and Debian image as it comes and can
  /// make the system calls that neither a shell nor an older setpriv offers.
  static final String launcherSource = _launcherTemplate
      .replaceAll('@CONF@', wslConf)
      .replaceAll('@USER@', user);

  static const String _launcherTemplate = r'''
#!/usr/bin/perl
# WSL Manager: the only way the sandbox chat runs anything in this instance.
# usage: wslm-sandbox check | run DIR PROGRAM [ARG...] | install PACKAGE...
use strict;
use warnings;
use POSIX ();
use Cwd ();

my $conf = <<'CONF';
@CONF@CONF

sub refuse { print STDERR "wslm-sandbox-refused: $_[0]\n"; POSIX::_exit(97); }
sub slurp {
  open(my $in, '<', $_[0]) or refuse("$_[0] cannot be read");
  local $/;
  my $text = <$in>;
  return defined $text ? $text : '';
}

my $mode = shift @ARGV;
$mode = '' unless defined $mode;
refuse('unknown mode') unless $mode =~ /^(check|run|install)$/;
refuse('not started as root') unless $< == 0 && $> == 0;

# System call numbers and the name the kernel gives this kind of CPU.
my %calls = (
  x86_64 => { arch => 0xC000003E, mount => 165, unshare => 272, prctl => 157,
    socket => 41, socketpair => 53, setgroups => 116, setresuid => 117,
    setresgid => 119 },
  aarch64 => { arch => 0xC00000B7, mount => 40, unshare => 97, prctl => 167,
    socket => 198, socketpair => 199, setgroups => 159, setresuid => 147,
    setresgid => 149 },
);
my $call = $calls{(POSIX::uname())[4]} or refuse('unknown kind of CPU');

# Nothing that was open before is handed on.
opendir(my $fds, '/proc/self/fd') or refuse('/proc cannot be read');
my @open = grep { /^\d+$/ && $_ > 2 && $_ != fileno($fds) } readdir($fds);
closedir($fds);
POSIX::close($_) for @open;
for my $fd (0, 1, 2) {
  my $to = readlink("/proc/self/fd/$fd");
  refuse('input or output is a socket') if defined $to && $to =~ /^socket:/;
}

# The settings are the ones the app wrote, and only root can change them.
my @conf = lstat('/etc/wsl.conf') or refuse('the settings are missing');
refuse('the settings belong to somebody else')
  unless -f _ && $conf[4] == 0 && !($conf[2] & 022);
refuse('the settings were changed') unless slurp('/etc/wsl.conf') eq $conf;

# And they are in force.
refuse('systemd is running') if -e '/run/systemd/system';
# WSL makes the socket 1_interop in any case; with the settings in force
# nothing answers on it. Each session gets one more only when they are not.
refuse('Windows programs are switched on')
  if $ENV{WSL_INTEROP} || grep { !m{/1_interop$} } glob('/run/WSL/*_interop');
sub windows_mounts {
  return grep { /^\S+ \S+ (?:drvfs|9p|virtiofs) / }
    split(/\n/, slurp('/proc/self/mounts'));
}
refuse('a Windows folder is mounted') if windows_mounts();
# Asked without a filter, a kernel that has filters finds the address wrong
# (14); WSL 1 has none. Here, so that it counts for packages too.
refuse('the kernel does not filter calls')
  unless syscall($call->{prctl}, 22, 2, 0, 0, 0) == -1 && $! == 14;

# A view of the files of its own, without the folder all instances share and
# without the sockets of WSL.
my $resolv = -e '/etc/resolv.conf' ? slurp('/etc/resolv.conf') : '';
my $resolv_at = Cwd::abs_path('/etc/resolv.conf') || '';
my ($none, $root, $mnt, $wsl, $tmpfs, $size) =
  ('none', '/', '/mnt', '/run/WSL', 'tmpfs', 'size=1m,mode=755');
syscall($call->{unshare}, 0x20000) == 0 or refuse('no view of its own');
syscall($call->{mount}, $none, $root, 0, 0x4000 | 0x40000, 0) == 0
  or refuse('the view is not private');
syscall($call->{mount}, $tmpfs, $mnt, $tmpfs, 6, $size) == 0
  or refuse('/mnt could not be covered');
if (-d $wsl) {
  syscall($call->{mount}, $tmpfs, $wsl, $tmpfs, 6, $size) == 0
    or refuse('/run/WSL could not be covered');
}
# The name servers are in a file of that folder.
if ($resolv_at =~ m{^(/mnt/(?:[^/]+/)*)[^/]+$}) {
  my $at = '';
  for my $part (grep { length } split(m{/}, $1)) {
    $at .= "/$part";
    mkdir($at, 0755) unless -d $at;
  }
  open(my $out, '>', $resolv_at) or refuse('the name servers are missing');
  print $out $resolv;
  close($out);
}

my $dir = '/';
my $home = $mode eq 'install' ? '/root' : '/home/@USER@';
%ENV = (
  PATH => '/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin',
  HOME => $home,
  LANG => 'C.UTF-8',
  TERM => 'dumb',
);
umask(022);

if ($mode eq 'install') {
  refuse('no package') unless @ARGV;
  for my $name (@ARGV) {
    refuse('not a package name')
      unless $name =~ /\A[a-z0-9][a-z0-9+.-]*[a-z0-9+]\z/;
  }
  $ENV{DEBIAN_FRONTEND} = 'noninteractive';
  chdir('/');
  open(STDIN, '<', '/dev/null');
  system('/usr/bin/apt-get', '-q', 'update') == 0 or exit(1);
  exec('/usr/bin/apt-get', '-q', '-y', '--no-install-recommends', '--no-remove',
    'install', '--', @ARGV) or exit(127);
}

# Root is given up for good.
my (undef, undef, $uid, $gid) = getpwnam('@USER@');
refuse('the ordinary user is missing') unless $uid && $gid && $uid >= 1000;
syscall($call->{setgroups}, 0, 0) == 0
  && syscall($call->{setresgid}, $gid, $gid, $gid) == 0
  && syscall($call->{setresuid}, $uid, $uid, $uid) == 0
  or refuse('root could not be given up');
syscall($call->{prctl}, 38, 1, 0, 0, 0) == 0
  or refuse('rights could be gained again');

# Sockets: the instance itself, IPv4, IPv6 and the kernel's network tables.
# Programs for another kind of CPU number their calls differently, and
# io_uring opens sockets without these calls, so neither is let through.
sub op { return pack('SCCL', @_); }
my @filter = (
  op(0x20, 0, 0, 4), op(0x15, 1, 0, $call->{arch}), op(0x06, 0, 0, 0x50001),
  op(0x20, 0, 0, 0), op(0x35, 0, 1, 0x40000000), op(0x06, 0, 0, 0x50001),
  op(0x15, 0, 1, 425), op(0x06, 0, 0, 0x50026),
  op(0x15, 2, 0, $call->{socket}), op(0x15, 1, 0, $call->{socketpair}),
  op(0x06, 0, 0, 0x7fff0000),
  op(0x20, 0, 0, 16),
  op(0x15, 4, 0, 1), op(0x15, 3, 0, 2), op(0x15, 2, 0, 10), op(0x15, 1, 0, 16),
  op(0x06, 0, 0, 0x50061), op(0x06, 0, 0, 0x7fff0000),
);
my $filter = join('', @filter);
my $program = pack('S x6 P', scalar(@filter), $filter);
syscall($call->{prctl}, 22, 2, $program, 0, 0) == 0
  or refuse('the kernel does not filter calls');

# Believe the kernel, not the lines above.
my $status = slurp('/proc/self/status');
refuse('still not an ordinary user')
  unless $status =~ /^Uid:\t$uid\t$uid\t$uid\t$uid$/m
  && $status =~ /^Gid:\t$gid\t$gid\t$gid\t$gid$/m
  && $status =~ /^Groups:\s*$/m
  && $status =~ /^CapPrm:\t0+$/m && $status =~ /^CapEff:\t0+$/m
  && $status =~ /^CapAmb:\t0+$/m
  && $status =~ /^NoNewPrivs:\t1$/m && $status =~ /^Seccomp:\t2$/m;
refuse('the host can be called')
  unless syscall($call->{socket}, 40, 1, 0) == -1 && $! == 97;

if ($mode eq 'check') { print "apart\n"; exit(0); }
$dir = shift @ARGV;
refuse('nothing to run') unless defined $dir && @ARGV;
chdir($dir) or do { print STDERR "No such folder: $dir\n"; exit(1); };
my $run = $ARGV[0];
exec { $run } @ARGV or exit(127);
''';
}
