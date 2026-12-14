# DisplayPilot für macOS

DisplayPilot bündelt Monitor-Helligkeitssteuerung (DDC/CI), Fensterlayouts auf mehreren Bildschirmen, Zwischenablage mit Schutzregeln und lokale Bildschirmaufnahmen in der macOS-Menüleiste.

## Download (macOS)

Fertig gepackte, Apple Developer ID signierte und notarisierte `.dmg`-Installer stehen unter **[GitHub Releases](https://github.com/vossmedien/DisplayPilot-Source/releases/latest)** bereit:

1. `DisplayPilot-<version>-macOS-arm64.dmg` herunterladen (Prüfsumme in `SHA256SUMS.txt`).
2. DMG öffnen und **DisplayPilot.app** in den Ordner **Programme** (`Applications`) ziehen.
3. App starten – die Open-Source-Fassung läuft vollständig lokal ohne kommerziellen Lizenzserver, ohne Telemetrie und ohne vorbefüllte persönliche Konten.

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
