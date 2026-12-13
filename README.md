# DisplayPilot für macOS

DisplayPilot bündelt die Steuerung von Monitoren, Fensterlayouts, Zwischenablage
und Bildschirmaufnahmen in der macOS-Menüleiste. Dieser Quellstand enthält den
nativen Client, die lokalen Swift-Pakete und ausgewählte Tests. Er ist zur
Einsicht veröffentlicht. [Copyright © 2026 Christian Voss](COPYRIGHT.md).

## Quellstand installieren und bauen

Vorausgesetzt sind macOS ab 26, das vollständige Xcode mit Swift ab 6.3 und ein
passendes macOS-SDK. Geprüfte Umgebung ist Apple Silicon mit Xcode 27.2.
Für die erste Auflösung der festgeschriebenen Pakete ist Netzwerkzugriff nötig.

```sh
git clone https://github.com/vossmedien/DisplayPilot-Source.git
cd DisplayPilot-Source
xcodebuild -version
swift --version
swift build --force-resolved-versions -j 2
```

Der Standardbuild erzeugt die lokalen Entwicklungsprodukte unter
`.build/debug`. Mit `swift build --show-bin-path` lässt sich der genaue
Ausgabeordner ermitteln. Die Installation des Quellstands endet im Projektordner.

### Einen Text lokal umwandeln

Der Skriptprozessor der Zwischenablage lässt sich mit einem selbst verfassten
Beispiel ausprobieren. Er liest eine JSON-Zeile von der Standardeingabe.
Das Beispiel gibt `DISPLAYPILOT` aus und braucht weder Zugriff auf die echte
Zwischenablage noch einen Bildschirm oder einen API-Schlüssel. Nur eigenen,
vertrauenswürdigen Code ausführen.

```sh
printf '%s\n' '{"source":"return input.toUpperCase()","input":"DisplayPilot"}' | swift run --skip-build DisplayPilotScriptRunner
```

### Prüfungen ohne angeschlossene Geräte

```sh
swift test --force-resolved-versions -j 2
swift run --skip-build DisplayPilotDDCParserCTests
swift test --package-path Modules/RecorderCore -j 2 --filter ProjectStoreTests
```

Die Tests im Hauptpaket prüfen unter anderem die Erkennung vertraulicher Inhalte,
die Authentifizierung des Tresors und die Trennung von Vertriebsvarianten.
Der DDC-Test verarbeitet künstliche Datenpakete. Er sendet keine Monitorbefehle.

## Grenzen der Installation

Der Quellstand enthält keinen signierten Installer. Die Menüleisten-App benötigt
für eine vollständige Installation ein geprüftes App-Bundle mit passenden
Signaturen, Berechtigungen und eingebetteten Hilfsdiensten. Die dafür benötigte
Vertriebskonfiguration ist separat. Das rohe SwiftPM-Programm gehört nicht in
`/Applications` und ersetzt keine installierte App. Für eine lokale Erprobung
des Programms in Xcode ein eigenes macOS-Testkonto ohne vorhandene App-Daten
verwenden und das Schema `DisplayPilot` auswählen.

Das Paket enthält weder Signierprofile noch eine gültige Teamkennung für den
privilegierten Dienst. Die Signaturprüfung bleibt aktiv. Funktionen mit
privilegiertem Helper, signiertem XPC-Dienst, iCloud-Berechtigung oder dem
Updater stehen beim einfachen Entwicklungsbuild nicht vollständig zur Verfügung.
Hardwareabhängige Funktionen benötigen kompatible Geräte. Einzelne Funktionen
nutzen versionsabhängige Systemschnittstellen.

## Berechtigungen und externe Dienste

- Je nach Funktion fragt macOS nach Bedienungshilfen, Eingabeüberwachung,
  Bildschirmaufnahme oder Mikrofonzugriff. Nur benötigte Freigaben erteilen.
  Für den obigen Textversuch braucht es keine davon.
- Bei aktivierter Zwischenablage oder Aufzeichnung können sensible lokale Daten
  entstehen. Die Datenschutzregeln, der geschützte Tresor und die
  Authentifizierungsprüfungen sind Teil des Clients.
- Die Monitorsteuerung kann lokale Netzwerkverbindungen zu ausgewählten
  Geräten aufbauen. Ein automatisches Hardware-Prüfprogramm gehört nicht zum
  Einstieg.
- Modelle für lokale Spracherkennung werden separat geladen. Optionale
  KI-Anbieter können nach Konfiguration und Freigabe Inhalte erhalten.
  Eigene Zugänge können Kosten verursachen.
- Dienste für Lizenzen, Updates, Gerätesynchronisierung und Video-Uploads
  sind separat. Enthalten sind die zugehörigen clientseitigen Schnittstellen
  und Prüfungen. Server, Konten und Zugangsdaten sind nicht enthalten.

## Im Code orientieren

| Bereich | Einstieg |
|---|---|
| Menüs und App-Start | [App](Sources/DisplayPilot/App) |
| Monitore und Gerätekommunikation | [DisplayHardware](Modules/DisplayHardware) und [DDC](Sources/DisplayPilotDDC) |
| Zwischenablage | [Clipboard](Sources/DisplayPilot/Clipboard) |
| Aufnahme und Bearbeitung | [ScreenRecorder](Sources/DisplayPilot/Extensions/ScreenRecorder) und [RecorderCore](Modules/RecorderCore) |
| Tests des Clients | [DisplayPilotTests](Tests/DisplayPilotTests) |

Die [Dateiliste](FILES.txt) nennt alle Dateien dieses Stands einschließlich der
Liste selbst. [Hinweise Dritter](THIRD_PARTY.md) ergänzen den
[Copyright-Hinweis](COPYRIGHT.md). Für DisplayPilot wird keine allgemeine
Open-Source-Lizenz erteilt.
