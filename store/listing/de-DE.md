# de-DE

## Short description

WSL-Distributionen (Windows-Subsystem für Linux) in einer GUI verwalten: installieren, sichern, auf ein anderes Laufwerk verschieben, Datenträger verkleinern, Docker-Images als Distribution nutzen, WSL-Container steuern, .wslconfig bearbeiten. Open Source, kostenlos.

## Description

WSL Manager ist eine kostenlose Open-Source-Oberfläche für das Windows-Subsystem für Linux (WSL und WSL2). Installieren, starten, kopieren, umbenennen, sichern und löschen Sie Ihre Linux-Distributionen, verschieben Sie sie auf ein anderes Laufwerk und verkleinern Sie ihre virtuellen Datenträger, um den Speicherplatz zurückzuholen, den WSL von sich aus nie freigibt. Machen Sie aus jedem Docker-Image eine Distribution und steuern Sie WSLs eigene Container-Engine wslc neben Docker und Podman. Die KI-Funktionen sind optional und bleiben ausgeschaltet, bis Sie sie aktivieren.

DISTRIBUTIONEN VERWALTEN

Aus dem eingebauten Katalog installieren oder ein eigenes rootfs importieren. Instanzen kopieren, umbenennen, verschieben, sichern und löschen. Virtuelle Datenträger komprimieren. Funktioniert mit Ubuntu, Debian, Alpine, Kali Linux, openSUSE, SLES und allem anderen, was WSL akzeptiert.

SCHNELLER STARTEN

Jedes Docker-Image als Distribution verwenden – Docker selbst ist nicht nötig. Instanz hinzufügen, „Docker-Image“ wählen und den Namen eingeben: Die App lädt es von Docker Hub oder einer anderen Registry.
Das Image liegt schon in Ihrem eigenen Docker? Dann „Lokales Docker-Image“ wählen.
Eine eingerichtete Distribution als portable .wsl-Datei verpacken, die sich auf jedem Rechner installieren lässt.
Einrichtungsbefehle als Snippets speichern und auf jeder Instanz ausführen.
Eigene rootfs-Quellen hinzufügen.

CONTAINER (EXPERIMENTELL)

Die Container auf Ihrem Rechner direkt neben Ihren Instanzen sehen und steuern: WSLs eigene Container-Engine (wslc, ab WSL 2.9.3 enthalten), Docker und Podman, alle zugleich. Container aus einem Image erstellen, starten, stoppen, neu starten und entfernen und ihre Logs verfolgen. Die App installiert nichts, sie steuert die Engine, die Sie schon haben. Einschalten unter Einstellungen > Experimentelle Funktionen.

WINDOWS ON ARM

Auf einem Windows-on-Arm-PC laden Katalog und Docker-Importe Arm64-Images, sodass Ihre Distributionen nativ laufen, statt an einem x64-Programm zu scheitern. Ein nativer Arm64-Build der App selbst steht auf GitHub bereit.

KONFIGURIEREN OHNE DATEIEN VON HAND ZU BEARBEITEN

systemd, automount, Standardbenutzer, Startbefehl und Startpfad je Distribution.
Arbeitsspeicher, Prozessoren, Swap, Netzwerkmodus, Firewall und DNS in der .wslconfig.
Physische Datenträger oder VHDs in WSL einbinden, mit Auswahl von Partition und Dateisystem.

SO ARBEITEN, WIE SIE ES GEWOHNT SIND

Windows Terminal, VS Code oder den Explorer direkt in einer Distribution öffnen.
WSL auf einem anderen Windows-PC per SSH verwalten.
Eine Distribution zwischen zwei Rechnern im Netzwerk synchronisieren.
Helles und dunkles Design, 10 Sprachen.

PRO

Ein optionaler Einmalkauf – kein Abo, Lizenz für bis zu drei eigene Geräte – schaltet frei:

MCP-Server: WSL für Claude Desktop und andere MCP-Clients freigeben. Agenten können Distributionen auflisten, Befehle ausführen und echte interaktive Terminal-Sitzungen steuern.

AI Workspace: Hermes Agent, OpenClaw, Open WebUI und OpenCode in einer eigenen, isolierten WSL-Distribution installieren und betreiben – nichts landet in den Distributionen, mit denen Sie arbeiten.

KI-Assistent: Hilfe bei der Konfiguration, Skripterstellung und Fehlerdiagnose – mit Ihrem eigenen OpenAI-kompatiblen API-Schlüssel. Es wird kein KI-Dienst betrieben oder mitgeliefert und es gibt kein Kontingent.

OPEN SOURCE

GPL-lizenziert. Quellcode, Issue-Tracker und Dokumentation:
github.com/bostrot/wsl2-distro-manager

## Product features

- Distributionen zwischen Laufwerken verschieben und ihre Datenträger verkleinern
- Jedes Docker-Image als Distribution nutzen – ohne Docker
- Ein Image aus Ihrem lokalen Docker als Instanz importieren
- WSL-Container (wslc), Docker und Podman in einer Liste (experimentell)
- Arm64-Distributionen auf Windows-on-Arm-PCs
- Instanzen installieren, kopieren, umbenennen, sichern und löschen
- Eine eingerichtete Distribution als portable .wsl-Datei verpacken
- Gespeicherte Befehls-Snippets auf Ihren Instanzen ausführen
- Windows Terminal, VS Code oder Explorer in einer Distribution öffnen
- .wslconfig und Einstellungen je Distribution per GUI bearbeiten
- Physische Datenträger und VHDs in WSL einbinden
- WSL auf einem entfernten Windows-PC per SSH verwalten
- Pro: MCP-Server, AI Workspace, KI-Assistent
- Open Source, GPL-lizenziert

## Search terms

- WSL GUI
- WSL Verwaltung
- Linux Distribution verwalten
- WSL2 Distro Manager
- WSL Container wslc
- WSL Backup Export Import
- wslconfig Editor
