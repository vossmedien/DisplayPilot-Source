# DisplayPilot für macOS

DisplayPilot bündelt Monitor-Helligkeitssteuerung (DDC/CI), Fensterlayouts auf mehreren Bildschirmen, Zwischenablage mit Schutzregeln und lokale Bildschirmaufnahmen in der macOS-Menüleiste.

[DisplayPilot für Mac](https://displaypilot-mac.vossmedien.de/) · [Audiomixer ausprobieren](https://displaypilot-mac.vossmedien.de/#live) · [English](https://displaypilot-mac.vossmedien.de/?lang=en)

## DisplayPilot für Mac laden

[DMG für Apple Silicon laden](https://github.com/vossmedien/DisplayPilot-Source/releases/download/v0.1.1/DisplayPilot-0.1.1-macOS-arm64.dmg) · [SHA-256](https://github.com/vossmedien/DisplayPilot-Source/releases/download/v0.1.1/SHA256SUMS.txt) · [Versionsverlauf](https://displaypilot-mac.vossmedien.de/#changelog)

Ab macOS 26. Öffne das DMG und ziehe DisplayPilot nach „Programme“. Falls du die fehlerhafte Ausgabe 0.1.0 geladen hast, ersetze sie durch 0.1.1 oder neuer.

[Mac download and release history in English](https://displaypilot-mac.vossmedien.de/?lang=en#changelog)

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
