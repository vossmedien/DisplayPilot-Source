# DisplayPilot für macOS

DisplayPilot bündelt Monitor-Helligkeitssteuerung (DDC/CI), Fensterlayouts auf mehreren Bildschirmen, Zwischenablage mit Schutzregeln und lokale Bildschirmaufnahmen in der macOS-Menüleiste.

[DisplayPilot für Mac](https://displaypilot-mac.vossmedien.de/) · [Audiomixer ausprobieren](https://displaypilot-mac.vossmedien.de/#live) · [English](https://displaypilot-mac.vossmedien.de/?lang=en)

## DisplayPilot für Mac laden

[DMG für Apple Silicon laden](https://github.com/vossmedien/DisplayPilot-Source/releases/download/v0.3.0/DisplayPilot-0.3.0-macOS-arm64.dmg) · [SHA-256](https://github.com/vossmedien/DisplayPilot-Source/releases/download/v0.3.0/SHA256SUMS.txt) · [Versionsverlauf](https://displaypilot-mac.vossmedien.de/#changelog)

Ab macOS 26. Öffne das DMG und ziehe DisplayPilot nach „Programme“. Alle Funktionen sind frei nutzbar, ohne Konto und ohne Lizenzschlüssel.

[Mac download and release history in English](https://displaypilot-mac.vossmedien.de/?lang=en#changelog)

## Aus dem Quellcode bauen

Voraussetzungen: macOS 26+, Xcode 27+ (Swift 6.3+) auf Apple Silicon.

```sh
git clone https://github.com/vossmedien/DisplayPilot-Source.git
cd DisplayPilot-Source
swift build -c release --force-resolved-versions
```

Die gebauten Binaries liegen anschließend im Ausgabeordner von `swift build -c release --show-bin-path`.

## Was in diesem Repository liegt

- `Sources/` und `Modules/`: die Mac-App.
- [`sync-server/`](sync-server/README.md): der verschlüsselte Geräte-Abgleich zum Selbstbetreiben. Der Server sieht nur verschlüsselte Inhalte.
- [`hub/`](hub/README.md): der Video-Hub zum Selbstbetreiben für eigene Aufnahmen.
- [`docs/USER_GUIDE.md`](docs/USER_GUIDE.md): das Benutzerhandbuch.

## Mitwirken & Forks

Forks, Issues und Pull-Requests sind unter den Bedingungen der **GPL-3.0-or-later** herzlich willkommen. Das öffentliche Repository wird automatisiert und ohne private Historie, Secrets oder interne Infrastruktur aus dem Entwicklungsstand synchronisiert.

## Lizenz

DisplayPilot steht unter der **GNU General Public License v3.0 oder neuer (GPL-3.0-or-later)**. Siehe [LICENSE](LICENSE) und [THIRD_PARTY.md](THIRD_PARTY.md).
