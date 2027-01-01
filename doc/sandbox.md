# The sandbox on Windows

What keeps a WSL sandbox apart from Windows, and what does not. The code is
`lib/api/sandbox_wall.dart`. On macOS a sandbox is a virtual machine of its own
and none of this applies.

## What is done

- **WSL 2, Ubuntu or Debian.** WSL 1 cannot refuse a program single system
  calls, and the launcher needs Perl and apt, which both distributions bring.
- **The settings.** `/etc/wsl.conf` switches Windows drives, Windows programs,
  systemd, the GPU and graphical applications off. The first start of the
  instance only writes the settings; then the instance is stopped, because WSL
  reads them when an instance starts.
- **An ordinary user.** Everything the chat runs is run by the user `sandbox`,
  without sudo and without a way to gain rights. Only root can change the
  settings.
- **One way in.** Every tool goes through `/usr/local/libexec/wslm-sandbox`. At
  every use it looks whether the settings are unchanged and in force. If they
  are not, it runs nothing. Then it hides the folder all instances share and the
  sockets of WSL, gives up root, and leaves only the kinds of sockets a program
  needs for itself and for the network.
- **Packages.** `sandbox_install_packages` takes package names and nothing else
  and hands them to apt. It is the only thing that runs as root.
- **Files.** The file tools work in `/home/sandbox/work`. Paths are normalised
  and links are followed before they are compared.
- **When it is not certain, nothing runs.** A sandbox that cannot be set up is
  removed. One that fails the check, or was made by version 2.8.3 or older, is
  refused. It is not repaired: the chat was root in it, so nothing in it can be
  trusted. Copy out the files you need, delete it and add a new one.

## What remains

WSL is made for working together with Windows, not as a strong wall.

- All WSL 2 instances share one kernel. A fault in the kernel, in WSL or in
  this app can open the wall.
- All WSL 2 instances share one network. The sandbox can use the internet, the
  local network and services that listen on this computer or in another
  instance.
- Installing a package runs its install scripts as root. They come from the
  distribution's own archive.
- Windows can read the files of the sandbox. Treat a file you copy out of it
  like a download from the internet.
- A copy or an export of a sandbox is an ordinary instance. So is the sandbox
  itself for everything but its chat: a terminal you open in it, the assistant
  and the MCP server work in it as root.
- Version 2.8.3 and older do not know any of this. Do not use one on a sandbox
  a newer version made.

Keep passwords, keys and other secrets out of a sandbox.

Microsoft's pages on the settings:
[wsl-config](https://learn.microsoft.com/windows/wsl/wsl-config),
[file systems and interoperability](https://learn.microsoft.com/windows/wsl/filesystems),
[networking](https://learn.microsoft.com/windows/wsl/networking).
