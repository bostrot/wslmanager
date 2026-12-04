# en-US

## Short description

Manage WSL (Windows Subsystem for Linux) distros from one GUI: install, back up, move them to another drive, shrink their virtual disks, turn any Docker image into a distro, run WSL containers and edit .wslconfig. Open source, free to use.

## Description

Every WSL front end can start and stop a distro. This one manages them.

Move an instance to another drive. Compact its virtual disk and get back the space WSL quietly keeps. Turn any Docker Hub image into a WSL distro without Docker installed. Drive WSL's own container engine, wslc, next to Docker and Podman. Manage WSL on a second Windows machine over SSH. Hand your whole WSL environment to an AI agent through a built-in MCP server. The AI features are optional and stay off until you turn them on.

MANAGE YOUR DISTROS

Install from a built-in catalogue or bring your own rootfs. Copy, rename, move, back up and delete instances. Compact virtual disks to reclaim space. Works with Ubuntu, Debian, Alpine, Kali Linux, openSUSE, SLES and anything else WSL accepts.

GET RUNNING FASTER

Turn any Docker image into a distro - Docker itself is not required. Add an instance, pick "Docker image" and name it: the app pulls it from Docker Hub or another registry.
Already have the image in your own Docker? Pick "Local Docker image" instead.
Package a configured distro as a portable .wsl file that installs on any machine.
Keep your setup commands as snippets and run them on any instance.
Point the app at your own repository of rootfs images.

CONTAINERS (EXPERIMENTAL)

See and drive the containers on your machine next to your instances: WSL's own container engine (wslc, part of WSL 2.9.3 and later), Docker and Podman, all at once. Create a container from an image, start, stop, restart and remove it, and follow its logs. The app installs nothing; it drives the engine you already have. Turn it on under Settings > Experimental features.

WINDOWS ON ARM

On a Windows on Arm PC the catalogue and Docker imports fetch Arm64 images, so the distros you install run natively instead of failing with an x64 binary. A native Arm64 build of the app itself is available on GitHub.

CONFIGURE WITHOUT EDITING FILES BY HAND

systemd, automount, default user, start command and start path per distro.
Memory, processors, swap, networking mode, firewall and DNS in .wslconfig.
Mount a physical disk or a VHD into WSL, with partition and filesystem control.

WORK THE WAY YOU ALREADY DO

Open Windows Terminal, VS Code or Explorer straight inside a distro.
Manage WSL on a different Windows machine over SSH.
Sync a distro between two machines on your network.
Dark and light themes, eleven languages.

PRO

An optional one-time purchase - no subscription, a licence for up to three of your own devices - adds:

MCP server. Expose WSL to Claude Desktop and other MCP clients. Agents can list your distros, run commands and drive real interactive terminal sessions.

AI Workspace. Install and run Hermes Agent, OpenClaw, Open WebUI and OpenCode inside a dedicated, isolated WSL distro, so nothing lands in the distros you actually work in.

AI assistant. Configuration help, script generation and error diagnosis. These run on your own OpenAI-compatible API key. No AI service is hosted or included and there is no quota - Pro unlocks the features, it does not buy AI credits.

OPEN SOURCE

GPL licensed. Source, issue tracker and documentation:
github.com/bostrot/wsl2-distro-manager

## Product features

- Move distros between drives and compact their disks
- Turn any Docker image into a distro - no Docker needed
- Import an image from your local Docker as an instance
- WSL containers (wslc), Docker and Podman in one list (experimental)
- Arm64 distros on Windows on Arm PCs
- Install, copy, rename, back up and delete instances
- Package a configured distro as a portable .wsl file
- Run saved command snippets across your instances
- Open Windows Terminal, VS Code or Explorer in a distro
- Edit .wslconfig and per-distro settings from a GUI
- Mount physical disks and VHDs into WSL
- Manage WSL on a remote Windows machine over SSH
- Pro: MCP server, AI Workspace, AI assistant
- Open source, GPL licensed

## Search terms

- WSL GUI
- WSL2 distro manager
- Linux distro manager
- WSL containers wslc
- WSL backup export import
- rootfs import
- wslconfig editor
