# DisplayPilot für macOS

DisplayPilot bündelt Monitor-Helligkeitssteuerung (DDC/CI), Fensterlayouts auf mehreren Bildschirmen, Zwischenablage mit Schutzregeln und lokale Bildschirmaufnahmen in der macOS-Menüleiste.

[DisplayPilot für Mac](https://displaypilot-mac.vossmedien.de/) · [Audiomixer ausprobieren](https://displaypilot-mac.vossmedien.de/#live) · [English](https://displaypilot-mac.vossmedien.de/?lang=en)

## Verfügbarkeit für macOS

Der Installer der Version 0.1.0 hat die aktuelle Paketprüfung nicht bestanden. Bitte verwende ihn nicht. Bis zur Freigabe der nächsten Version kannst du die [interaktive Demo](https://displaypilot-mac.vossmedien.de/#demo) ausprobieren oder die App aus dem Quellcode bauen.

## Aus dem Quellcode bauen

Voraussetzungen: macOS 26+, Xcode 27+ (Swift 6.3+) auf Apple Silicon.

```sh
git clone https://github.com/vossmedien/DisplayPilot-Source.git
cd DisplayPilot-Source
swift build -c release --force-resolved-versions
```

Die gebauten Binaries liegen anschließend im Ausgabeordner von `swift build -c release --show-bin-path`.

## Mitwirken & Forks

Forks, Issues und Pull-Requests sind unter den Bedingungen der **GPL-3.0-or-later** herzlich willkommen. Das öffentliche Repository wird automatisiert und ohne private Historie, Secrets oder interne Infrastruktur aus dem Entwicklungsstand synchronisiert.

## Lizenz

DisplayPilot steht unter der **GNU General Public License v3.0 oder neuer (GPL-3.0-or-later)**. Siehe [LICENSE](LICENSE) und [THIRD_PARTY.md](THIRD_PARTY.md).
