# DisplayPilot Handbuch
Vollständige, zweisprachig gepflegte Referenz für den aktuellen verifizierten Produktstand. Hardwareabhängige oder noch nicht implementierte Abläufe sind ausdrücklich gekennzeichnet.
## DisplayPilot installieren und sicher einrichten
**Erste Schritte** · 0.1.0 (Build 1) · 2026-08-04 · partially-verified
Installiere den notarisierten Build, finde die Menüleisten-App und erteile nur die Zugriffe, die deine Funktionen benötigen.
Web: /de/hilfe/installation-erster-start-berechtigungen/
### Voraussetzungen
- macOS 26 oder neuer
- Apple-Silicon-Mac
- notarisierter DisplayPilot-Build

### Was du damit erreichst
DisplayPilot läuft ohne Dock-Symbol in der Menüleiste. Du kannst zunächst mit wenigen Rechten starten und weitere Freigaben erst dann erteilen, wenn eine konkrete Funktion sie braucht.

### Schritt für Schritt
1. **App installieren** — Verschiebe DisplayPilot in den Programme-Ordner und starte die App dort. Verwende für eine öffentliche Installation nur das signierte und notarisierten Release-Artefakt.
2. **Menü öffnen** — Klicke in der macOS-Menüleiste auf das DisplayPilot-Symbol. Von hier erreichst du das Control Center und die Einstellungen.
3. **Berechtigungen prüfen** — Öffne Einstellungen > Berechtigungen und starte den Assistenten. Öffne für benötigte Rechte jeweils den offiziellen macOS-Dialog oder die passende Systemeinstellung.
4. **Status aktualisieren** — Kehre nach einer Änderung zu DisplayPilot zurück und wähle Aktualisieren. Aktiviere erst danach die Funktion, die den Zugriff benötigt.

### Welcher Zugriff wofür gebraucht wird
- Bedienungshilfen: Fenster bewegen, Layouts wiederherstellen, direkt einsetzen, Finder Cut/Paste und fremde Statussymbole organisieren.
- Eingabeüberwachung: globale Tasten, Window Switcher, cursorbezogene Medien- und Helligkeitstasten sowie Texterweiterung.
- Bildschirmaufnahme: Window-Switcher-Vorschauen, Farbpipette und Bildschirmtext/OCR.
- Login Items: automatischer Start nach der Anmeldung.
- Lokales Netzwerk: LG-webOS-Erkennung, Pairing, Inputs und Lautstärke.

### Grenzen und wichtige Hinweise
- DisplayPilot kann macOS-Berechtigungen nicht selbst einschalten.
- Ein umfassender Workspace-Setup-Assistent ist im aktuellen öffentlichen Navigationspfad nicht erreichbar und wird hier nicht vorausgesetzt.
- Einige Änderungen an Bildschirmaufnahme oder Eingabeüberwachung können einen erneuten App-Start erfordern.

### Wenn es nicht wie erwartet funktioniert
1. **Status bleibt offen** — Öffne die passende Datenschutzseite in macOS, prüfe den DisplayPilot-Schalter, starte DisplayPilot bei Bedarf neu und aktualisiere den Status erneut.
2. **Eine Funktion reagiert nicht** — Prüfe im Funktionsartikel, welche Berechtigung wirklich nötig ist. Erstelle danach unter Einstellungen > Diagnose einen redigierten Bericht, statt Einstellungen zurückzusetzen.

## Control Center und allgemeine Einstellungen
**Erste Schritte** · 0.1.0 (Build 1) · 2026-08-04 · partially-verified
Nutze das Menü für tägliche Aktionen und stelle Darstellung, Autostart, Wachhalten und Zuklappmodus ein.
Web: /de/hilfe/control-center-und-allgemeine-einstellungen/
### Was du damit erreichst
Das Menüleisten-Popover ist die tägliche Schaltzentrale. Die Seite Allgemein enthält nur appweite Einstellungen und die Optionen, die den Mac wach halten.

### Schritt für Schritt
1. **Control Center öffnen** — Klicke auf das DisplayPilot-Symbol. Klappe nur den Bereich auf, den du gerade brauchst: Displays, Skalierung, Helligkeit, Inputs, Fenster oder Erweiterungen.
2. **Darstellung wählen** — Öffne Einstellungen > Allgemein und wähle System, Hell oder Dunkel. Die Auswahl gilt auch für Popups und Overlays.
3. **Startverhalten festlegen** — Aktiviere Beim Login starten nur, wenn DisplayPilot nach jeder Anmeldung im Menüleistenmodus bereitstehen soll.
4. **Wachhalten konfigurieren** — Aktiviere Always Awake, wähle die Standarddauer und entscheide getrennt über Display-, System- und Bildschirmschoner-Ruhezustand.
5. **Zuklappmodus prüfen** — Verbinde ein externes Display und Strom sowie eine externe Tastatur oder Maus. Starte den Modus erst, wenn die Readiness-Anzeige die Voraussetzungen bestätigt.

### Grenzen und wichtige Hinweise
- Always Awake wirkt nur, solange DisplayPilot läuft.
- macOS steuert den geschlossenen Displaybetrieb; DisplayPilot kann fehlende Hardwarevoraussetzungen nicht umgehen.
- Erweiterungs-Schnellaktionen werden im Präsentationsmodus verborgen.

### Wenn es nicht wie erwartet funktioniert
1. **Menü ist nicht sichtbar** — Starte DisplayPilot aus Programme. Prüfe danach in macOS Login Items, ob der Startstatus korrekt ist.
2. **Mac schläft trotzdem** — Prüfe, ob Always Awake aktiv und die gewünschte Dauer noch nicht abgelaufen ist. Für Zuklappmodus müssen Display, Strom und externe Eingabe angeschlossen bleiben.

## Kompatibilität, Verfügbarkeit und Updates
**Erste Schritte** · 0.1.0 (Build 1) · 2026-08-04 · hardware-dependent
Prüfe vor der Installation, welche Macs, Displays und Funktionen der aktuelle Build tatsächlich unterstützt.
Web: /de/hilfe/kompatibilitaet-verfuegbarkeit-und-updates/
### Voraussetzungen
- Aktueller Release- oder Diagnose-Status

### Was du damit erreichst
DisplayPilot ist eine freie (GPL-3.0-or-later), direkt vertriebene Apple-Silicon-App für macOS 26. Display- und Hardwarefunktionen werden zusätzlich pro angeschlossenem Gerät bewertet.

### Schritt für Schritt
1. **Mac prüfen** — Bestätige macOS 26 oder neuer und Apple Silicon. Der aktuelle Build ist nicht als Intel- oder macOS-15-Version belegt.
2. **Displayfähigkeiten prüfen** — Öffne Einstellungen > Displays und wähle Hardware prüfen. Lies Helligkeit, Lautstärke, Input und Power getrennt statt aus einem allgemeinen Bereit-Status zu schließen.
3. **Release-Status prüfen** — Erstelle unter Einstellungen > Diagnose einen Bericht. Ein öffentlicher Download muss Developer-ID-Signatur, Hardened Runtime, Notarisierung und Gatekeeper-Prüfung für dasselbe Artefakt nachweisen.
4. **Update prüfen** — Öffne Einstellungen > Allgemein und wähle Nach Updates suchen. Geprüft wird nur auf deinen Klick und nie bei gesperrter Sitzung. Builds mit signiertem Update-Feed nutzen Sparkle, alle anderen öffnen die Release-Seite https://github.com/vossmedien/DisplayPilot-Source/releases.

### Grenzen und wichtige Hinweise
- Direct Distribution ist der aktuelle Vollproduktpfad; eine App-Store-Fassung benötigt einen eigenen Sandbox-Spike.
- DDC, Inputs, Power, Umgebungslicht sowie Sleep/Wake bleiben hardware- und setupabhängig.

### Wenn es nicht wie erwartet funktioniert
1. **Eine Funktion fehlt auf meinem Mac** — Prüfe zuerst macOS-Version, Prozessor, Berechtigungen und den Capability-Status des konkreten Displays. Eine fehlende Hardwarefunktion ist kein Grund für einen Settings-Reset.

## Sprache, Darstellung und Bedienungshilfen
**Erste Schritte** · 0.1.0 (Build 1) · 2026-08-04 · partially-verified
Verwende DisplayPilot auf Deutsch oder Englisch und passe Darstellung sowie macOS-Bedienungshilfen an.
Web: /de/hilfe/sprache-darstellung-und-bedienungshilfen/
### Was du damit erreichst
DisplayPilot lokalisiert sichtbare Produkttexte auf Deutsch und Englisch und folgt wahlweise dem System-Erscheinungsbild. Interaktive Kernflächen sind für Tastatur und VoiceOver ausgelegt.

### Schritt für Schritt
1. **Sprache ändern** — Ändere die bevorzugte Sprache für DisplayPilot in den macOS-Einstellungen oder über die Systemreihenfolge und starte die App neu, wenn macOS dies verlangt.
2. **Darstellung wählen** — Öffne Einstellungen > Allgemein und wähle System, Hell oder Dunkel.
3. **Nur mit Tastatur bedienen** — Nutze Tab zum Fokussieren, Pfeiltasten in Listen, Return zum Ausführen und Escape zum Schließen oder Abbrechen. Command Palette, Window Switcher und Shelf besitzen zusätzliche sichtbare Tastaturhinweise.
4. **Bedienungshilfen prüfen** — Teste bei Bedarf VoiceOver, Bewegung reduzieren und Kontrast erhöhen in macOS. Der aktive Privacy- oder Fehlerstatus wird zusätzlich durch Text und Symbole vermittelt.

### Grenzen und wichtige Hinweise
- Screenshots allein belegen keine Accessibility.
- Nach größeren UI-Änderungen müssen beide Sprachen, Tastatur, VoiceOver, Light/Dark, Reduced Motion und Increase Contrast neu geprüft werden.

### Wenn es nicht wie erwartet funktioniert
1. **Text bleibt in der alten Sprache** — Beende DisplayPilot vollständig und starte es neu. Prüfe danach die appbezogene Sprachreihenfolge in macOS.
2. **Ein Steuerelement ist nicht erreichbar** — Prüfe, ob der zugehörige Bereich aufgeklappt ist. Dokumentiere den Screen, die Tastaturfolge und den VoiceOver-Namen in einem Diagnosebericht; verwende keine Maus als Ersatz für die Abnahme.

## Display-Sets, Monitor-Namen und Skalierung
**Displays** · 0.1.0 (Build 1) · 2026-08-04 · hardware-dependent
Wechsle angeschlossene Display-Sets, vergebe verständliche Namen und wähle Auflösung, Skalierung und Bildwiederholrate pro Monitor.
Web: /de/hilfe/display-sets-namen-und-skalierung/
### Voraussetzungen
- Mindestens ein von macOS erkanntes Display

### Was du damit erreichst
DisplayPilot zeigt nur aktuell verbundene Displays in aktiven Bedienelementen. Presets ändern das aktive Set; Skalierung und Namen werden anschließend pro Display gepflegt.

### Schritt für Schritt
1. **Verbundene Displays prüfen** — Öffne Einstellungen > Displays und vergleiche Namen, aktuelle Auflösung, Hz und HDR-Status mit den macOS-Displayeinstellungen.
2. **Namen vergeben** — Trage unter Monitor-Namen eine eindeutige Bezeichnung ein. Getrennte alte Displays erscheinen nicht in der aktiven Liste.
3. **Preset anwenden** — Öffne das Control Center > Displays und wähle das gewünschte Set. Warte auf die sichtbare Erfolgs- oder Fehlermeldung und prüfe die tatsächliche macOS-Topologie.
4. **Skalierung wählen** — Wähle pro Display eine angebotene Stufe. Aktiviere Erweiterte Auflösungen nur, wenn du zusätzliche von macOS gemeldete Modi bewusst sehen möchtest.

### Grenzen und wichtige Hinweise
- Presets hängen vom aktuell verbundenen Display-Set ab.
- Ein erfolgreicher CoreGraphics-Aufruf allein beweist noch keine konvergierte Topologie; der sichtbare Endzustand ist entscheidend.
- HDR wird als Systemstatus angezeigt und in macOS konfiguriert.
- Nicht jeder angebotene Modus ist auf jedem Kabel oder Dock stabil.

### Wenn es nicht wie erwartet funktioniert
1. **Preset endet mit Fehler** — Warte, bis macOS die Displays vollständig erkannt hat, aktualisiere die Liste und versuche den gleichen Zustand höchstens kontrolliert erneut. Öffne Diagnose, wenn die Topologie nicht konvergiert.
2. **Auflösung fehlt** — Prüfe Erweiterte Auflösungen und die macOS-Displayeinstellungen. Wenn der Modus dort ebenfalls fehlt, kontrolliere Kabel, Dock und Monitorfähigkeiten statt DisplayPilot zurückzusetzen.

## Helligkeit, Lautstärke und DDC/CI
**Displays** · 0.1.0 (Build 1) · 2026-08-04 · hardware-dependent
Erkenne das reale Steuerungs-Backend jedes Displays und unterscheide native Regelung, DDC/CI und Software-Fallbacks.
Web: /de/hilfe/helligkeit-lautstaerke-und-ddc/
### Was du damit erreichst
DisplayPilot entscheidet nicht pauschal, dass ein Monitor steuerbar ist. Helligkeit, Kontrast, Lautstärke, Input und Power besitzen getrennte Capability- und Readback-Zustände.

### Schritt für Schritt
1. **Hardware prüfen** — Öffne Einstellungen > Displays und wähle Hardware prüfen. Warte, bis DDC- und Input-Scans beendet sind.
2. **Backend lesen** — Prüfe pro Display, ob Helligkeit nativ, per DDC/CI oder als Software-Abdunklung arbeitet. Prüfe Lautstärke separat als System, webOS, DDC oder nicht verfügbar.
3. **Kleine Änderung testen** — Ändere einen Wert kontrolliert und beobachte Schreib- und Readback-Status. Stelle den Ausgangswert anschließend wieder her.
4. **Cursor-Tasten optional aktivieren** — Aktiviere Helligkeits- oder Lautstärketasten nach Cursor-Monitor nur, wenn die angezeigten Ziel-Backends passen. Auf dem internen Display bleiben die normalen Tasten bei macOS.

### Grenzen und wichtige Hinweise
- Software-Abdunklung ist kein Hardware-Helligkeitswert.
- Ein lesbarer DDC-Wert beweist nicht, dass Schreiben funktioniert; stabiler Readback entscheidet.
- DDC-Unterstützung kann sich mit Kabel, Dock, Eingang oder Monitorfirmware ändern.
- Die PMO-Hardware im dokumentierten Audit nahm den Helligkeitswert nicht an und fiel korrekt auf Software-Dimming zurück.

### Wenn es nicht wie erwartet funktioniert
1. **Regler bewegt sich, Monitor bleibt gleich** — Prüfe den Write-/Readback-Status. Wenn der Zielwert nicht bestätigt wird, verwende den sichtbaren Software-Fallback oder die Monitorsteuerung und markiere DDC nicht als unterstützt.
2. **Tasten steuern das falsche Gerät** — Deaktiviere das cursorbezogene Routing, aktualisiere Displays und bewege den Cursor sichtbar auf das Ziel. Prüfe danach, ob das Ziel überhaupt ein kompatibles Hardware-Backend besitzt.

## Monitor-Inputs, LG webOS und Power
**Displays** · 0.1.0 (Build 1) · 2026-08-04 · hardware-dependent
Ordne Quellen zu Input-Profilen, verbinde einen LG-TV sicher und behandle physische Monitor-Power als experimentelle Option.
Web: /de/hilfe/monitor-inputs-lg-webos-und-power/
### Was du damit erreichst
Input-Profile speichern pro kompatiblem Monitor die Quelle für einen Arbeitsplatz oder ein Gerät. DisplayPilot erkennt den Inputwert, aber nicht automatisch, ob daran ein Mac, PC oder eine Konsole hängt.

### Schritt für Schritt
1. **Inputfähige Displays prüfen** — Öffne Einstellungen > Inputs und aktualisiere die aktuellen Werte. In der Matrix erscheinen nur verbundene Displays mit passendem Backend.
2. **Profile anlegen** — Lege Profile wie Zweiter Mac, Gaming-PC oder Konsole an. Wähle in jeder Matrixzelle die reale Quelle und teste das Profil kontrolliert.
3. **LG webOS verbinden** — Suche den TV im lokalen Netzwerk, prüfe Host und Zertifikatsstatus und starte Pairing. Bestätige die Anfrage am richtigen TV; Client-Key und MAC bleiben privat.
4. **Power nur bewusst aktivieren** — Aktiviere experimentelle DDC-Power pro Monitor nur nach einem reversiblen Hardwaretest und wähle die Strategie, deren Wake-Verhalten du geprüft hast.

### Grenzen und wichtige Hinweise
- Input und Power hängen von Monitor, Eingang, DDC/webOS und Netzwerk ab.
- LG webOS benötigt Local-Network-Zugriff; ein Zertifikatswechsel muss als möglicher Gerätewechsel geprüft werden.
- Physisches Ausschalten kann den Kommunikations- und Wake-Pfad verlieren und ist standardmäßig aus.
- DisplayPilot speichert Geräteprofile, errät aber keine Verkabelung.

### Wenn es nicht wie erwartet funktioniert
1. **LG wird nicht gefunden** — Prüfe, ob Mac und TV im gleichen lokalen Netzwerk sind, erteile Local Network, aktualisiere die Suche und verwende nur eine lokale Hostadresse.
2. **Pairing oder Trust schlägt fehl** — Prüfe den TV-Namen und Zertifikatsstatus. Verwende Pairing reparieren beziehungsweise Zertifikat neu vertrauen nur, nachdem du das Zielgerät identifiziert hast.
3. **Input wechselt nicht** — Lies den aktuellen Input erneut, prüfe das Backend und die Profilmatrix. Behandle Unsupported/Unknown als Capability-Zustand und nicht als Erfolg.

## Adaptive Display kalibrieren und planen
**Displays** · 0.1.0 (Build 1) · 2026-08-04 · hardware-dependent
Lass unterstützte externe Monitore kontrolliert folgen und verfeinere das Verhalten mit Kalibrierung, Zeit- und Kontextprofilen.
Web: /de/hilfe/adaptive-display-kalibrierung-und-zeitplaene/
### Voraussetzungen
- Mindestens ein externer Monitor
- geprüftes Helligkeits-Backend

### Was du damit erreichst
Adaptive Display berechnet pro externem Monitor ein sichtbares Ziel. Beginne mit der Synchronisierung zum internen Display und ergänze Regeln erst, wenn das grundlegende Backend zuverlässig reagiert.

### Schritt für Schritt
1. **Backend prüfen** — Führe zuerst Hardware prüfen aus und bestätige für jedes externe Display den echten Helligkeitspfad.
2. **Synchronisierung aktivieren** — Aktiviere Externe Monitore folgen dem internen Display. Verwende Jetzt anwenden und lies die Entscheidung pro Monitor.
3. **Kalibrieren** — Setze Minimum, Maximum und Verstärkung pro Monitor. Nutze die gelernte Korrektur nur nach sichtbaren manuellen Anpassungen.
4. **Übergang stabilisieren** — Passe Hysterese und Übergangsdauer so an, dass kleine Quelländerungen nicht zu permanentem Nachregeln führen.
5. **Zeit- und Kontextregeln ergänzen** — Aktiviere Zeitpläne oder trage lokale Sonnenzeiten ein. App- und Workspace-Profile verwenden Bundle- beziehungsweise Workspace-IDs und eine feste Zielhelligkeit.

### Grenzen und wichtige Hinweise
- Umgebungslicht funktioniert nur, wenn macOS einen stabilen öffentlichen Messwert liefert; auf dem Audit-Mac war das nicht der Fall.
- Lokale Sonnenzeiten sind manuelle Zeitanker ohne Standort- oder Netzwerkzugriff.
- DDC-Fehler, getrennte Displays und Software-Dimming werden als Fallback angezeigt.
- Farbkritische Arbeit braucht Pause oder manuellen Override.

### Wenn es nicht wie erwartet funktioniert
1. **Externer Monitor folgt nicht** — Prüfe, ob Sync aktiv, nicht pausiert und ohne laufenden Override ist. Lies danach Backend, Write-Status und Entscheidung für genau diesen Monitor.
2. **Helligkeit springt häufig** — Erhöhe die Hysterese, verlängere den Übergang und deaktiviere vorübergehend Zeit- und Kontextprofile, bis die Basissynchronisierung stabil ist.
3. **Umgebungslicht ist nicht verfügbar** — Behandle den sichtbaren Status als Systemgrenze. Verwende Synchronisierung, Zeitplan oder manuelle Ziele; simuliere keinen Sensorerfolg.

## Fenster anordnen, verschieben und snappen
**Fenster** · 0.1.0 (Build 1) · 2026-08-04 · partially-verified
Ordne das fokussierte Fenster in Hälften, Drittel oder eigene Zonen ein und verschiebe es zwischen Displays oder Spaces.
Web: /de/hilfe/fenster-anordnen-verschieben-und-snappen/
### Voraussetzungen
- Bedienungshilfen
- fokussiertes normales App-Fenster

### Was du damit erreichst
Fensteraktionen arbeiten immer auf einem konkret fokussierten Fenster. Du kannst sie im Control Center, Snap HUD, Window Switcher, über Shortcuts oder Automationen auslösen.

### Schritt für Schritt
1. **Fenster fokussieren** — Aktiviere das gewünschte App-Fenster und öffne Control Center > Fenster. Prüfe den angezeigten App-Namen und das Zieldisplay.
2. **Position wählen** — Wähle im räumlichen Raster Hälfte, Drittel, Viertel, Zentrum oder Maximieren. Weitere Zyklen und Größenänderungen stehen im Mehr-Menü bereit.
3. **Display oder Space wechseln** — Wähle das Ziel in der Display- oder Space-Zeile. DisplayPilot bewegt nur das fokussierte Fenster.
4. **Eigene Position speichern** — Öffne Einstellungen > Fenster, lege ein Custom-Snap-Raster an oder übernimm die aktuelle Fenstergeometrie. Teste den Preset vor einem globalen Shortcut.
5. **Letzte Änderung zurücknehmen** — Wähle Rückgängig direkt nach dem Snap oder Displaywechsel. Der Undo bezieht sich auf die letzte von DisplayPilot ausgeführte Fensteränderung.

### Grenzen und wichtige Hinweise
- Bedienungshilfen ist zwingend; geschützte oder nicht standardkonforme Fenster können Operationen ablehnen.
- Verfügbare Displays und Spaces werden aus dem aktuellen macOS-Zustand gelesen.
- Drag Snap und globale Shortcuts benötigen zusätzlich passende Eingabeereignisse.

### Wenn es nicht wie erwartet funktioniert
1. **Keine Fensteraktion möglich** — Prüfe Bedienungshilfen und fokussiere ein normales, sichtbares App-Fenster. Aktualisiere danach den Fensterbereich.
2. **Fenster landet auf falschem Display** — Prüfe das im Control Center angezeigte Zieldisplay und die aktuelle macOS-Anordnung. Verwende Rückgängig und wiederhole die Aktion mit eindeutig fokussiertem Fenster.

## Fensterlayouts sicher speichern und wiederherstellen
**Fenster** · 0.1.0 (Build 1) · 2026-08-04 · partially-verified
Speichere eine reale Fenstersituation, prüfe den Wiederherstellungsplan und behandle Teilerfolge nachvollziehbar.
Web: /de/hilfe/fensterlayouts-wiederherstellen-und-rueckgaengig/
### Voraussetzungen
- Bedienungshilfen
- geöffnete Zielfenster

### Was du damit erreichst
Ein Layout speichert App-, Fenster-, Display- und Geometriebezüge. Vor der Ausführung zeigt DisplayPilot, welche Ziele gefunden wurden und wo ein Fallback nötig ist.

### Schritt für Schritt
1. **Layout erfassen** — Ordne die gewünschten Fenster an, öffne Einstellungen > Fenster und speichere das Layout mit einem eindeutigen Namen.
2. **Plan prüfen** — Wähle Wiederherstellen und prüfe fehlende Apps, Fenster, Displays oder Spaces vor der Bestätigung.
3. **Ergebnis kontrollieren** — Lies Erfolg, Teilerfolg oder Fehler pro Fenster. Verwende Rückgängig direkt, wenn die neue Anordnung nicht passt.
4. **Recovery nutzen** — Wenn eine Wiederherstellung unterbrochen wurde, öffne den Recovery-Hinweis und setze nur die nachvollziehbare Aktion fort oder zurück.

### Grenzen und wichtige Hinweise
- Ein fehlendes Display oder Space wird nicht stillschweigend als vollständiger Erfolg gewertet.
- Geschlossene, umbenannte oder geschützte Fenster können nur teilweise zugeordnet werden.
- Undo ist bewusst zeitlich und auf die letzte DisplayPilot-Aktion begrenzt.

### Wenn es nicht wie erwartet funktioniert
1. **Fenster wird nicht gefunden** — Öffne die App und das Zielfenster, aktualisiere den Plan und prüfe Titel sowie Rolle. Speichere das Layout neu, wenn sich die App dauerhaft geändert hat.
2. **Falsches Display oder Space** — Verwende Rückgängig, prüfe die aktuelle macOS-Topologie und bestätige den Fallback im nächsten Plan bewusst.

## Window Switcher: suchen, wechseln und handeln
**Fenster** · 0.1.0 (Build 1) · 2026-08-04 · partially-verified
Wechsle mit Tastaturfokus zwischen Fenstern, grenze den Umfang ein und führe sichere Fensteraktionen aus.
Web: /de/hilfe/window-switcher-suche-und-aktionen/
### Voraussetzungen
- Bedienungshilfen
- Eingabeüberwachung für globale Tastenkombination
- Bildschirmaufnahme für Vorschauen

### Was du damit erreichst
Der Window Switcher zeigt reale, wechselbare Fenster. Ohne Bildschirmaufnahme bleibt er mit App-Symbolen nutzbar; Vorschaubilder werden dann nicht vorgetäuscht.

### Schritt für Schritt
1. **Öffnen und navigieren** — Nutze die konfigurierte Option-Tab-Kombination, halte den Fokus im Overlay und navigiere mit Tab, Pfeiltasten oder Suche.
2. **Umfang wählen** — Filtere bei Bedarf nach aktueller App, Display oder Space. Der sichtbare Scope bestimmt die Kandidatenliste.
3. **Aktion ausführen** — Bestätige zum Aktivieren oder öffne das Aktionsmenü für Verschieben, Snappen oder Schließen. Prüfe das markierte Fenster vor destruktiven Aktionen.

### Grenzen und wichtige Hinweise
- Vorschauen benötigen Bildschirmaufnahme; Icons bleiben der ehrliche Fallback.
- Globale Option-Tab-Erkennung benötigt Eingabeüberwachung.
- Minimierte, geschützte oder ungewöhnliche Fenster können weniger Metadaten liefern.

### Wenn es nicht wie erwartet funktioniert
1. **Shortcut öffnet nichts** — Prüfe Eingabeüberwachung, den eingestellten Shortcut und einen möglichen Konflikt mit anderen Window-Switchern.
2. **Keine Vorschaubilder** — Erteile Bildschirmaufnahme, starte DisplayPilot bei Bedarf neu und prüfe erneut. Nutze bis dahin App-Symbole und Titel.

## Zwischenablage-Verlauf und Bibliothek
**Zwischenablage** · 0.1.0 (Build 1) · 2026-08-04 · partially-verified
Aktiviere den verschlüsselten Verlauf bewusst, finde Inhalte schnell wieder und verwalte dauerhafte Bibliothekseinträge.
Web: /de/hilfe/zwischenablage-verlauf-und-bibliothek/
### Was du damit erreichst
Der Verlauf ist standardmäßig eine bewusste, lokale Funktion. Inhalte werden verschlüsselt gespeichert und über einen Blindindex gesucht, ohne dass das Handbuch pauschal vollständige Offline-Verarbeitung verspricht.

### Schritt für Schritt
1. **Verlauf aktivieren** — Öffne Einstellungen > Zwischenablage, lies den Datenschutzhinweis und aktiviere den Verlauf nur auf einem vertrauenswürdigen Mac.
2. **Eintrag finden** — Öffne die Bibliothek, suche nach Inhalt oder Kategorie und grenze bei Bedarf Typ und Zeitraum ein.
3. **Dauerhaft organisieren** — Fixiere wichtige Einträge oder überführe sie in Snippets, Sammlungen oder Stacks. Lösche sensible Inhalte bewusst.

### Grenzen und wichtige Hinweise
- Ein aktivierter Verlauf kann vertrauliche Kopien enthalten; Ausschlüsse und Aufbewahrung müssen zum Einsatz passen.
- Suche arbeitet mit einem Blindindex und kann nicht jede semantische Variante erraten.
- Löschen aus DisplayPilot entfernt keine Kopien, die bereits in anderen Apps oder Cloud-Diensten liegen.

### Wenn es nicht wie erwartet funktioniert
1. **Neue Kopie fehlt** — Prüfe, ob Verlauf aktiv, nicht pausiert und die Quell-App nicht ausgeschlossen ist. Kopiere anschließend einen unkritischen Testtext.
2. **Suche findet nichts** — Verkürze den Suchbegriff, entferne Filter und prüfe, ob der Eintrag noch innerhalb der Aufbewahrungsgrenze liegt.

## Clipboard Shelf: Vorschau, Einsetzen und Organisation
**Zwischenablage** · 0.1.0 (Build 1) · 2026-08-04 · partially-verified
Arbeite per Tastatur mit aktuellen Kopien, prüfe Inhalte vor dem Einsetzen und ordne sie ohne Kontextverlust.
Web: /de/hilfe/clipboard-shelf-vorschau-und-organisation/
### Voraussetzungen
- Aktivierter Verlauf
- Bedienungshilfen für direktes Einsetzen

### Was du damit erreichst
Das Shelf ist die schnelle, kontextnahe Oberfläche für letzte Kopien und Bibliotheksinhalte. Vorschau und Metadaten helfen, vor dem Einsetzen den richtigen Eintrag zu wählen.

### Schritt für Schritt
1. **Shelf öffnen** — Nutze den eingestellten Shortcut und navigiere mit Suche, Pfeiltasten und Vorschau durch die Treffer.
2. **Sicher einsetzen** — Prüfe Vorschau und Ziel-App. Kopieren stellt nur den Inhalt bereit; Direkt einsetzen sendet zusätzlich einen Paste-Befehl an das fokussierte Ziel.
3. **Organisieren** — Fixiere, tagge oder verschiebe den Eintrag in eine Sammlung, einen Stack oder ein Snippet, wenn er dauerhaft gebraucht wird.

### Grenzen und wichtige Hinweise
- Direkt einsetzen benötigt Bedienungshilfen und ein editierbares fokussiertes Ziel.
- Präsentationsmodus blockiert oder verbirgt Clipboard-Oberflächen, um versehentliche Offenlegung zu vermeiden.
- Große Bilder und Dateien können eine reduzierte Vorschau zeigen.

### Wenn es nicht wie erwartet funktioniert
1. **Inhalt wird nur kopiert** — Prüfe Bedienungshilfen und fokussiere ein editierbares Feld. Verwende Copy als sicheren Fallback, wenn das Ziel Paste-Automation ablehnt.
2. **Shelf bleibt verborgen** — Prüfe Präsentationsmodus, Shortcut-Konflikte und den Verlaufsstatus. Beende zuerst eine aktive Schutzsitzung.

## Smart Paste kontrolliert einsetzen
**Zwischenablage** · 0.1.0 (Build 1) · 2026-08-04 · partially-verified
Formatiere Inhalte passend zum Ziel, ohne Secrets, Terminalbefehle oder Zwischenablagezustand unbemerkt zu riskieren.
Web: /de/hilfe/smart-paste-regeln-und-sicherheitsgrenzen/
### Voraussetzungen
- Bedienungshilfen für direktes Einsetzen

### Was du damit erreichst
Smart Paste wählt Regeln anhand des sichtbaren Zielkontexts. Vor jeder automatischen Einsetzung prüft DisplayPilot Ziel, Sensitivität und mögliche Mehrzeilenbefehle.

### Schritt für Schritt
1. **Regel prüfen** — Öffne Einstellungen > Zwischenablage > Smart Paste und prüfe Ziel-App, Bedingung, Transformation und Priorität.
2. **Mit Testinhalt prüfen** — Verwende einen unkritischen Beispieltext und lies die Vorschau, bevor du die Regel aktivierst.
3. **Einsetzen bestätigen** — Prüfe den erkannten Zielkontext. Secrets und mehrzeilige Terminalinhalte benötigen einen ausdrücklichen sicheren Pfad beziehungsweise eine Bestätigung.
4. **Clipboard-Rückgabe kontrollieren** — DisplayPilot stellt den vorherigen Clipboard-Inhalt nur wieder her, wenn sich der macOS-Change-Count während der Aktion nicht fremd verändert hat.

### Grenzen und wichtige Hinweise
- Zielerkennung ist eine Sicherheitsentscheidung und muss bei unklarem Fokus scheitern.
- Secrets werden nicht durch eine Formatregel ungefährlich.
- Mehrzeilige Terminaleingaben können Befehle ausführen und verlangen eine bewusste Bestätigung.
- Lokale Modellfunktionen werden nur genutzt, wenn das System sie bereitstellt.

### Wenn es nicht wie erwartet funktioniert
1. **Falsche Regel wird gewählt** — Prüfe Bundle-ID, Fenstertitelbedingung und Priorität. Mache Bedingungen enger und teste erneut mit Vorschau.
2. **Direkt einsetzen wird blockiert** — Lies den sichtbaren Sicherheitsgrund. Korrigiere Fokus oder Berechtigung; umgehe Secret- oder Terminalschutz nicht mit einer allgemeineren Regel.

## Snippets, Texterweiterung und lokale Intelligenz
**Zwischenablage** · 0.1.0 (Build 1) · 2026-08-04 · partially-verified
Baue verlässliche Textbausteine und nutze OCR oder lokale Kategorisierung nur dort, wo das System sie wirklich unterstützt.
Web: /de/hilfe/snippets-texterweiterung-und-lokale-intelligenz/
### Voraussetzungen
- Eingabeüberwachung für globale Texterweiterung

### Was du damit erreichst
Snippets sind explizit gepflegte Inhalte; lokale Intelligenz ergänzt Kategorien, OCR oder Vorschläge nur bei verfügbarer macOS-Unterstützung. Der manuelle Weg bleibt sichtbar.

### Schritt für Schritt
1. **Snippet anlegen** — Erstelle Titel, Inhalt und einen eindeutigen Trigger. Vermeide Passwörter, Tokens und mehrdeutige kurze Kürzel.
2. **Erweiterung testen** — Aktiviere Texterweiterung, prüfe Eingabeüberwachung und teste in einem unkritischen Textfeld. Verwende Undo, wenn die Ziel-App den Inhalt verändert.
3. **Intelligenz bewusst nutzen** — Prüfe vor OCR, Kategorisierung oder Vorschlägen den angezeigten lokalen Capability-Status und bestätige das Ergebnis vor dauerhafter Ablage.

### Grenzen und wichtige Hinweise
- Foundation-Models-Funktionen hängen von Gerät, Sprache und macOS-Verfügbarkeit ab.
- OCR und Kategorien können falsch sein und ersetzen keine Inhaltsprüfung.
- Texterweiterung darf in Passwort- und sicheren Eingabefeldern nicht erzwungen werden.

### Wenn es nicht wie erwartet funktioniert
1. **Trigger expandiert nicht** — Prüfe Eingabeüberwachung, globalen Aktivstatus, sicheren Eingabemodus und einen Konflikt mit einem anderen Snippet.
2. **Lokale Funktion ist nicht verfügbar** — Behandle den Capability-Hinweis als echte Grenze. Kategorisiere oder bearbeite den Inhalt manuell und simuliere kein KI-Ergebnis.

## Clipboard Sync, Vault und lokaler MCP-Zugriff
**Zwischenablage** · 0.1.0 (Build 1) · 2026-08-04 · partially-verified
Aktiviere optionale Synchronisierung, schütze Secrets im Vault und begrenze Automationszugriff auf autorisierte Snippet-Ordner.
Web: /de/hilfe/clipboard-sync-vault-und-lokaler-mcp/
### Was du damit erreichst
Synchronisierung, Vault und MCP sind getrennte Vertrauensgrenzen. Sie werden einzeln aktiviert, und ein lokaler MCP-Client erhält nicht automatisch Zugriff auf den gesamten Verlauf.

### Schritt für Schritt
1. **Sync-Umfang wählen** — Aktiviere iCloud-Synchronisierung nur nach Prüfung des Kontos und wähle ausdrücklich, ob Verlauf zusätzlich zu freigegebenen Bibliotheksinhalten synchronisiert werden darf.
2. **Recovery sichern** — Erstelle den Recovery-Code, bewahre ihn außerhalb des Macs sicher auf und bestätige die Wiederherstellbarkeit, bevor du weitere Geräte einbindest.
3. **Vault verwenden** — Lege Secrets nur im Vault ab und entsperre sie mit der konfigurierten lokalen Authentifizierung. Kopiere Werte nur in ein geprüftes Ziel.
4. **MCP begrenzen** — Aktiviere den lokalen MCP-Dienst und autorisiere ausschließlich benötigte Snippet-Ordner. Prüfe Client und Port auf demselben Mac.

### Grenzen und wichtige Hinweise
- Clipboard-Verlaufssync ist Opt-in und darf nicht aus allgemeinem Sync abgeleitet werden.
- Der Recovery-Code kann nicht aus einem verlorenen Schlüssel rekonstruiert werden.
- Vault-Inhalte dürfen weder in Suche, Diagnose noch MCP ohne expliziten Pfad erscheinen.
- MCP ist lokal und auf autorisierte Snippet-Ordner beschränkt.

### Wenn es nicht wie erwartet funktioniert
1. **Sync bleibt aus** — Prüfe iCloud-Konto, Schlüsselstatus und gewählten Umfang. Setze keinen neuen Schlüssel, solange ein anderer Mac noch nicht abgeglichen ist.
2. **MCP findet kein Snippet** — Prüfe lokalen Dienst, Clientadresse und Ordnerfreigabe. Autorisiere den kleinsten nötigen Ordner statt den gesamten Verlauf.

## Workspaces erstellen und sicher aktivieren
**Workflows** · 0.1.0 (Build 1) · 2026-08-04 · hardware-dependent
Bündele Displays, Inputs, Helligkeit, Skalierung und Fenster zu einem wiederholbaren Arbeitsplatz.
Web: /de/hilfe/workspaces-erstellen-und-aktivieren/
### Was du damit erreichst
Ein Workspace verknüpft vorhandene Konfigurationen, statt Hardwarezustände zu erfinden. Die Aktivierung zeigt einen Plan und kann deshalb auch mit fehlenden Teilfähigkeiten nachvollziehbar umgehen.

### Schritt für Schritt
1. **Bausteine vorbereiten** — Lege benötigte Display-Sets, Input-Profile, Skalierungen und Fensterlayouts zuerst einzeln an und teste sie.
2. **Workspace anlegen** — Öffne Einstellungen > Workspaces, vergib einen klaren Namen und ordne nur die geprüften Bausteine zu.
3. **Aktivierungsplan lesen** — Prüfe verbundene Displays, Ziel-Inputs und Fensterzuordnung. Bestätige erst, wenn Fallbacks und Auslassungen plausibel sind.
4. **Ergebnis sichern** — Lies das Ergebnis pro Schritt und nutze begrenztes Undo bei einer unerwünschten Änderung.

### Grenzen und wichtige Hinweise
- Nicht verbundene Hardware wird nicht als Erfolg behandelt.
- Input, DDC, Power und Wake bleiben pro Gerät abhängig.
- Ein Workspace kann teilweise erfolgreich sein; der Ergebnisbericht ist maßgeblich.

### Wenn es nicht wie erwartet funktioniert
1. **Workspace bleibt teilweise** — Öffne die fehlgeschlagenen Schritte, prüfe Hardware- und Berechtigungsstatus und teste den betroffenen Baustein einzeln.
2. **Falsche Fensterzuordnung** — Verwende Undo, öffne die Ziel-Apps und aktualisiere das verknüpfte Fensterlayout mit stabileren Fenstermerkmalen.

## Workspace-Szenen und Autopilot
**Workflows** · 0.1.0 (Build 1) · 2026-08-04 · partially-verified
Erweitere Arbeitsplätze um Apps, Dateien und URLs und automatisiere sie mit sichtbarem Plan, sicheren Abbrüchen und begrenztem Undo.
Web: /de/hilfe/workspace-szenen-und-autopilot/
### Was du damit erreichst
Eine Szene ergänzt den technischen Workspace um Start- und Fokusaktionen. Autopilot darf sie nur nach nachvollziehbarer Trigger- und Bedingungsprüfung anwenden.

### Schritt für Schritt
1. **Szene definieren** — Wähle Workspace, Apps, Dateien und URLs. Markiere Apps zum Beenden nur, wenn Safe Quit deren ungespeicherten Zustand respektiert.
2. **Vorschau ausführen** — Prüfe den Szenenplan und führe zuerst einen manuellen Test aus. Lies jeden Teilschritt und seine Rückgängig-Grenze.
3. **Autopilot aktivieren** — Lege Trigger und Bedingungen eng fest, aktiviere Dry Run und schalte echte Ausführung erst nach plausiblen Protokollen ein.
4. **Fehler behandeln** — Bei Teilerfolg stoppe abhängige Schritte, lies den Ergebnisbericht und verwende nur das angebotene begrenzte Undo.

### Grenzen und wichtige Hinweise
- Safe Quit muss bei ungespeichertem Inhalt fehlschlagen statt Datenverlust zu riskieren.
- Geöffnete URLs und Dateien können externe Apps oder Netzwerkzugriffe auslösen.
- Undo kann gestartete externe Prozesse nicht immer vollständig zurückdrehen.

### Wenn es nicht wie erwartet funktioniert
1. **Szene stoppt bei einer App** — Öffne die App, sichere Änderungen und wiederhole den Plan. Entferne Safe Quit nicht als Umgehung für ungespeicherte Dokumente.
2. **Autopilot läuft unerwartet** — Deaktiviere die Regel, prüfe Triggerprotokoll und Bedingungen und führe sie im Dry Run mit engerem Scope erneut aus.

## Integrierte Erweiterungen aktivieren und verstehen
**Workflows** · 0.1.0 (Build 1) · 2026-08-04 · partially-verified
Aktiviere nur benötigte Werkzeuge, prüfe deren Fähigkeiten und unterscheide integrierte Module von einem offenen Plugin-System.
Web: /de/hilfe/erweiterungen-aktivieren-und-verstehen/
### Was du damit erreichst
DisplayPilot-Erweiterungen sind mit der App ausgelieferte, kompilierte Module. Sie sind standardmäßig deaktivierbar und erklären Berechtigungen sowie sichtbare Oberflächen vor der Aktivierung.

### Schritt für Schritt
1. **Katalog öffnen** — Öffne Einstellungen > Erweiterungen und wähle ein integriertes Modul. Lies Zweck, Oberflächen und benötigte Capabilities.
2. **Gezielt aktivieren** — Aktiviere nur das benötigte Modul und erteile keine zusätzliche macOS-Berechtigung, bevor die konkrete Funktion sie verlangt.
3. **Schnellaktion prüfen** — Öffne das Control Center und teste die neue Aktion mit unkritischen Daten. Deaktiviere das Modul, wenn du es nicht mehr nutzt.

### Grenzen und wichtige Hinweise
- Der aktuelle Build besitzt keinen Runtime-Loader für Drittanbieter-Plugins.
- Ein integriertes Modul ist keine separat installierbare oder signierte Erweiterung.
- Präsentationsmodus kann Erweiterungs-Schnellaktionen ausblenden.

### Wenn es nicht wie erwartet funktioniert
1. **Aktion fehlt** — Prüfe, ob das Modul aktiviert ist, seine Voraussetzung erfüllt ist und keine Präsentationssitzung die Oberfläche ausblendet.
2. **Plugin-Datei lässt sich nicht laden** — Das ist im aktuellen Produkt nicht unterstützt. Verwende nur die integrierten Module und installiere keine inoffiziellen Binaries.

## Bildschirmrecorder, Schulungseditor und AI
**Workflows** · 0.1.0 (Build 1) · 2026-08-04 · partially-verified
Nimm Fenster, Display oder Bereich kontrolliert auf, bearbeite ein wiederherstellbares Projekt und nutze lokale oder bewusst gewählte BYOK-Anbieter.
Web: /de/hilfe/bildschirmrecorder-schulungseditor-und-ai/
### Voraussetzungen
- Aktivierte integrierte Bildschirmrecorder-Erweiterung
- Bildschirmaufnahme-Berechtigung
- ausreichend freier lokaler Speicher

### Was du damit erreichst
Der Recorder ist eine abschaltbare, mit DisplayPilot ausgelieferte Erweiterung. Rohmedien, Projekte und AI-Ergebnisse bleiben lokal, bis du einen Cloud-Anbieter oder Hub-Upload ausdrücklich auswählst.

### Schritt für Schritt
1. **Recorder aktivieren** — Öffne Einstellungen > Erweiterungen > Bildschirmrecorder, lies Capability Disclosure und Berechtigungsabstufung und öffne anschließend den dauerhaft verfügbaren Recorder-Workspace.
2. **Quelle und optionale Spuren wählen** — Wähle über den Systempicker ein Fenster oder Display oder ziehe einen Bereich. Systemton, Mikrofon, Kamera und editierbare Cursorereignisse werden getrennt aktiviert; Kamera und Mikrofon bleiben standardmäßig aus.
3. **Qualität und Aufnahme prüfen** — Wähle Quelle/nativ bis 4K, soweit unterstützt, 30 oder 60 fps, Qualität und H.264/HEVC. Prüfe Countdown, freien Speicher und HUD und nutze Pause/Fortsetzen nur über die sichtbaren Controls.
4. **Nicht-destruktiv bearbeiten** — Öffne das `.displaypilotproject`, splitte oder ordne Segmente, nutze Ripple-Löschen und Undo/Redo und passe Screen, getrennte Audiomischung, Webcam, Cursor, Klickimpulse und einzelne Zoomvorschläge an.
5. **Transkript und Kapitel erzeugen** — Nutze Apple Speech und Apple Foundation Models lokal, sofern verfügbar. Für OpenAI, Anthropic oder einen kompatiblen Endpoint prüfst du vor dem ersten Lauf Provider, Endpoint, Modell, Capability und Datenübertragung; es gibt keinen automatischen Cloud-Fallback.
6. **MP4 oder Hub-Paket exportieren** — Exportiere H.264/AAC mit Fast Start oder ein validiertes `.dpvideo` mit Video, Transkript, Kapiteln, WebVTT, Poster, Thumbnails und Prüfsummen. Das editierbare Projekt und seine Rohspuren werden nie automatisch hochgeladen.

### Aufnahmezustand und Wiederherstellung
Das HUD zeigt Dauer, Zustand, System- und Mikrofonpegel, Kameraindikator, Dateigröße beziehungsweise freien Speicher und einen eindeutigen Stoppweg. Segmente und Manifest werden fortlaufend atomar gesichert.
- Eine verschwundene Quelle, ein Streamabbruch oder knapper Speicher beendet kontrolliert und bietet ein Teilprojekt zur Wiederherstellung an.
- Ohne Eingabeüberwachung bleibt Aufnahme mit eingebranntem Systemcursor möglich.
- DisplayPilot-Fenster und HUD werden aus Fenster-/Displayaufnahmen ausgeschlossen.

### AI- und Schlüsselgrenze
API-Schlüssel liegen ausschließlich in der macOS-Keychain. Lange Jobs streamen Audio in überlappenden Abschnitten, deduplizieren Grenzen und setzen nach einem Neustart am letzten bestätigten Checkpoint fort.
- Anthropic verarbeitet Kapitel und Inhaltsstruktur, nicht Speech-to-Text.
- HTTP ist für eigene Endpoints nur auf Loopback wie localhost oder 127.0.0.1 zulässig.
- AI-Ergebnisse bleiben bearbeitbare Vorschläge; verwerfen oder neu erzeugen ändert nie heimlich andere Abschnitte.

### Grenzen und wichtige Hinweise
- HDR und ein allgemeiner Mehrspur-Filmeditor gehören nicht zum ersten Release.
- 4K, 60 fps, Kamera und lokale Apple-Modelle hängen von realer Hardware, Berechtigungen und installierten Modellen ab.
- Cloud-Providerkosten und deren Datenschutzbedingungen trägt beziehungsweise bewertet der Nutzer selbst.

### Wenn es nicht wie erwartet funktioniert
1. **Aufnahme stoppt unerwartet** — Öffne das angebotene Recovery-Projekt, prüfe Quelle und freien Speicher und verwerfe vorhandene Segmente nicht. Erzeuge bei Bedarf einen redigierten Diagnosebericht.
2. **Lokales Modell fehlt** — Lies den sichtbaren Verfügbarkeitsgrund, installiere das benötigte Sprachmodell oder bearbeite manuell. Wähle einen Cloud-Anbieter nur bewusst.
3. **Export ist nicht abspielbar** — Prüfe den Exportstatus, freien Speicher, Quellsegmente und Paketvalidierung. Starte den Export erneut, ohne das Projekt oder die getrennten Audiospuren zu löschen.

## Selbst gehosteten Video Hub betreiben
**Workflows** · 0.1.0 (Build 1) · 2026-08-04 · partially-verified
Installiere den enthaltenen Docker-Hub, kopple DisplayPilot und verwalte private Videos, Suche, Freigaben, Revisionen und Updates auf eigener Infrastruktur.
Web: /de/hilfe/selbst-gehosteten-video-hub-betreiben/
### Voraussetzungen
- Docker-/Compose-Host mit persistentem Speicher
- eigene Domain und TLS für öffentliche Nutzung

### Was du damit erreichst
Der Hub ist freie Software und läuft vollständig beim Nutzer. Vossmedien hostet keine Videos; ein Konto bei Dritten ist nicht nötig.

### Schritt für Schritt
1. **Stack sicher starten** — Konfiguriere PostgreSQL, Medienvolume, Caddy/TLS und sichere Secrets nach der Betriebsanleitung. Öffne den Hub erst, wenn Readiness Datenbank, Migrationen, Storage und freien Speicher bestätigt.
2. **Einmaliges Admin-Setup** — Erstelle genau ein Admin-Konto, speichere das Passwort im eigenen Passwortmanager und prüfe Logout/Login. Setup lässt sich nach erfolgreichem Abschluss nicht übernehmen oder wiederholen.
3. **Mac koppeln** — Erzeuge einen kurzlebigen Pairing-Code und gib Hub-URL plus Code in DisplayPilot ein. Das langlebige, bis zum Widerruf gültige Gerätetoken wird in der Keychain gespeichert und kann im Hub widerrufen werden.
4. **Paket hochladen** — Übertrage ausschließlich ein validiertes `.dpvideo`. TUS setzt nach einer Unterbrechung am bestätigten Offset fort; sichtbar wird das Video erst nach vollständiger Prüfung und atomarer Promotion.
5. **Backup und Update betreiben** — Sichere PostgreSQL und Medienvolume gemeinsam. Aktualisiere den Stack bewusst aus dem Quellstand nach der Betriebsanleitung.

### Bibliothek, Player und Freigaben
Videos sind standardmäßig privat. Suche und Transkript führen direkt zu Zeitpunkten; Kapitel, Untertitel, HTTP-Range und Deep Links bleiben nach Reload reproduzierbar.
- Metadatenänderungen verwenden ETag/If-Match und überschreiben parallele Änderungen nicht still.
- Freigaben können unlisted, kennwortgeschützt, befristet und widerrufbar sein; Roh-Tokens liegen nicht in der Datenbank.
- Ein Re-Upload derselben videoID erhöht die Medienrevision und bewahrt URL und Freigaben.
- Papierkorb-Inhalte bleiben 30 Tage wiederherstellbar; endgültige Löschung verlangt exakte Bestätigung.

### Hub-Updates bleiben Operatorentscheidungen
Es gibt kein automatisches Image-Pull.
- Prüfe Backup und Restore vor jedem Schema-Upgrade in einem frischen Stack.

### Grenzen und wichtige Hinweise
- Server, Domain, TLS, Backups und Betrieb liegen beim Nutzer.
- Der Hub rendert, transkribiert und analysiert keine Rohprojekte.
- Ein Cross-Build beweist keine physische Ausführung auf beiden CPU-Architekturen.

### Wenn es nicht wie erwartet funktioniert
1. **Readiness ist nicht grün** — Prüfe Datenbank, Migration, Medienvolume und freien Speicher einzeln. Mache den Hub nicht öffentlich erreichbar, solange eine Teilprüfung fehlschlägt.
2. **Upload setzt nicht fort** — Wähle dieselbe lokale Datei erneut, prüfe Hub-URL und Gerätetoken und lasse den bestätigten Offset per HEAD ermitteln. Lösche die Session nicht vorschnell.

## Farben aufnehmen, konvertieren und prüfen
**Workflows** · 0.1.0 (Build 1) · 2026-08-04 · partially-verified
Nimm Bildschirmfarben auf, verwalte Paletten und prüfe Kontrast mit nachvollziehbaren Formaten.
Web: /de/hilfe/farben-aufnehmen-konvertieren-und-pruefen/
### Voraussetzungen
- Aktivierte Color-Tools-Erweiterung
- Bildschirmaufnahme für Pipette

### Was du damit erreichst
Color Tools verbindet Pipette, Formatkonvertierung, Paletten und Kontrastprüfung. Werte bleiben prüfbar; DisplayPilot behauptet keine Farbverbindlichkeit ohne kalibrierten Workflow.

### Schritt für Schritt
1. **Farbe aufnehmen** — Öffne die Color-Tools-Schnellaktion, aktiviere die Pipette und bestätige den sichtbaren Pixel. Ohne Bildschirmaufnahme nutze die manuelle Werteingabe.
2. **Format wählen** — Kopiere HEX, RGB, HSL oder das angebotene Zielformat und prüfe Alpha sowie Farbraumhinweis.
3. **Palette und Kontrast** — Speichere Farben in einer Palette, exportiere bei Bedarf ASE und prüfe Vorder-/Hintergrundkontrast für den vorgesehenen Textumfang.

### Grenzen und wichtige Hinweise
- Bildschirmaufnahme ist für Pixelaufnahme erforderlich.
- Farbwerte hängen von Farbraum, Displayprofil, HDR und Rendering ab.
- Kontrastwerte unterstützen die Prüfung, ersetzen aber keinen vollständigen Accessibility-Test.

### Wenn es nicht wie erwartet funktioniert
1. **Pipette bleibt gesperrt** — Prüfe Bildschirmaufnahme, starte die App bei Bedarf neu und verwende bis dahin manuelle Eingabe.
2. **Farbe weicht ab** — Prüfe Farbraum, HDR, Displayprofil und Alpha. Vergleiche Werte im gleichen Zielprogramm statt nur visuell auf zwei Displays.

## Bildschirmtext, Tabellen und Codes erkennen
**Workflows** · 0.1.0 (Build 1) · 2026-08-04 · partially-verified
Erfasse einen Bildschirmbereich und prüfe OCR, Tabellenstruktur, QR- oder Barcode-Ergebnisse vor der Verwendung.
Web: /de/hilfe/bildschirmtext-tabellen-und-qr-erkennen/
### Voraussetzungen
- Aktivierte Erweiterung
- Bildschirmaufnahme

### Was du damit erreichst
Screen Text Finder verarbeitet einen bewusst ausgewählten Bereich. Ergebnisart und erkannte Struktur bleiben sichtbar, damit Text, Tabellen und Codes vor dem Kopieren geprüft werden können.

### Schritt für Schritt
1. **Bereich wählen** — Starte die Schnellaktion, ziehe einen engen Bereich um den Inhalt und vermeide unnötige vertrauliche Nachbarflächen.
2. **Ergebnis prüfen** — Wechsle zwischen Text-, Tabellen- und Codeansicht. Korrigiere OCR-Fehler und öffne URLs erst nach Prüfung von Schema und Ziel.
3. **Weiterverwenden** — Kopiere Text oder Tabelle im passenden Format. Die vorherige Region kann erneut verwendet werden, solange Bildschirm und Inhalt unverändert sind.
4. **Finder Cut/Paste nutzen** — Für Finder-Dateien nutze die gesonderte Cut/Paste-Aktion nur mit Bedienungshilfen und prüfe Quelle sowie Zielordner vor dem Verschieben.

### Grenzen und wichtige Hinweise
- OCR und Tabellenerkennung können Zeichen oder Spalten falsch zuordnen.
- QR- und Barcode-Inhalte sind Daten, keine Vertrauensbestätigung.
- Finder Cut/Paste verändert Dateien und ist keine OCR-Funktion.

### Wenn es nicht wie erwartet funktioniert
1. **Auswahl bleibt leer** — Prüfe Bildschirmaufnahme, wähle einen kleineren kontrastreichen Bereich und vermeide geschützte Videooberflächen.
2. **Tabelle ist verschoben** — Erfasse nur die Tabellenfläche, erhöhe sichtbaren Zoom und prüfe jede Spalte vor CSV- oder Markdown-Export.

## Menüleiste gruppieren und aufräumen
**Workflows** · 0.1.0 (Build 1) · 2026-08-04 · partially-verified
Ordne Statussymbole in Gruppen und Shelves, ohne fremde Apps oder Notch-Grenzen zu verschleiern.
Web: /de/hilfe/menueleiste-gruppieren-und-aufräumen/
### Voraussetzungen
- Bedienungshilfen

### Was du damit erreichst
DisplayPilot organisiert sichtbare Statussymbole anderer Apps über macOS Accessibility. Eigentümer und Verfügbarkeit bleiben bei der jeweiligen App; DisplayPilot verändert nicht deren interne Einstellungen.

### Schritt für Schritt
1. **Statussymbole erfassen** — Öffne Einstellungen > Menüleiste, aktualisiere die Liste und prüfe App-Name, Symbol und aktuellen Sichtbarkeitsstatus.
2. **Gruppen bilden** — Lege eine Gruppe an, füge eindeutig erkannte Items hinzu und wähle, ob sie sichtbar, verborgen oder in einem Shelf erreichbar sein sollen.
3. **Notch und Displays testen** — Prüfe die resultierende Leiste auf dem realen Mac, besonders bei Notch, mehreren Displays und wechselnder App-Aktivität.

### Grenzen und wichtige Hinweise
- Fremde Statussymbole können sich nach App-Updates oder Neustarts ändern.
- Notch und macOS-Platzierung begrenzen den sichtbaren Bereich.
- Das Beenden der Eigentümer-App entfernt ihr Statussymbol unabhängig von DisplayPilot.

### Wenn es nicht wie erwartet funktioniert
1. **Symbol wird nicht erkannt** — Prüfe Bedienungshilfen, aktualisiere nach dem Start der Eigentümer-App und ordne nur eindeutig zuordenbare Items einer Gruppe zu.
2. **Symbol ist unerreichbar** — Deaktiviere die betroffene Gruppe oder öffne das Shelf. Stelle die sichtbare Standardanordnung wieder her, bevor du weitere Items verbirgst.

## Automationen planen, testen und ausführen
**Workflows** · 0.1.0 (Build 1) · 2026-08-04 · partially-verified
Verbinde Trigger, Bedingungen und Aktionen mit Dry Run, sichtbarem Verlauf und klaren Sicherheitsgrenzen.
Web: /de/hilfe/automationen-planen-testen-und-ausführen/
### Was du damit erreichst
Eine Automation besteht aus beobachtbarem Trigger, prüfbaren Bedingungen und konkreten Aktionen. DisplayPilot zeigt Plan und Laufverlauf, damit Automatik nicht mit stiller Hintergrundmagie verwechselt wird.

### Schritt für Schritt
1. **Regel aufbauen** — Wähle einen engen Trigger, ergänze notwendige Bedingungen und füge nur Aktionen hinzu, die du manuell bereits getestet hast.
2. **Dry Run prüfen** — Aktiviere Dry Run, löse den Trigger kontrolliert aus und vergleiche geplante Aktionen mit dem erwarteten Kontext.
3. **Ausführung begrenzen** — Aktiviere die Regel, beobachte den ersten echten Lauf und setze Cooldown oder weitere Bedingungen gegen Wiederholung.
4. **Verlauf lesen** — Prüfe Erfolg, Auslassung und Fehler pro Aktion. Deaktiviere die Regel vor Änderungen am Trigger.

### Grenzen und wichtige Hinweise
- Shell-Aktionen können Daten und externe Systeme verändern; Befehl und Arbeitsverzeichnis müssen sichtbar geprüft werden.
- Nicht jede externe App-Aktion ist rückgängig zu machen.
- Bedingungen dürfen fehlende Sensor-, Display- oder Fensterdaten nicht als wahr behandeln.

### Wenn es nicht wie erwartet funktioniert
1. **Regel löst nicht aus** — Prüfe Aktivstatus, Triggerprotokoll, Berechtigungen und jede Bedingung einzeln im Dry Run.
2. **Regel läuft zu oft** — Deaktiviere sie, erhöhe Cooldown und ergänze eine Zustandsbedingung. Reaktiviere erst nach sauberem Dry Run.

## Aktionen über Shortcuts, Spotlight und Command Palette
**Workflows** · 0.1.0 (Build 1) · 2026-08-04 · partially-verified
Rufe denselben DisplayPilot-Aktionskern über Hotkeys, App Intents, Kurzbefehle oder die Command Palette auf.
Web: /de/hilfe/aktionen-shortcuts-spotlight-und-command-palette/
### Was du damit erreichst
Alle Einstiegswege lösen registrierte DisplayPilot-Aktionen aus. Voraussetzungen, Plan, Fehler und Ergebnis bleiben damit konsistent, auch wenn der Startpunkt wechselt.

### Schritt für Schritt
1. **Aktion manuell prüfen** — Führe die Aktion zuerst in DisplayPilot mit einem sicheren Ziel aus und lies ihre Voraussetzungen.
2. **Shortcut zuweisen** — Lege einen eindeutigen globalen Hotkey fest und prüfe Konflikte mit macOS sowie anderen Apps.
3. **Systemintegration nutzen** — Füge den bereitgestellten App Intent in Kurzbefehle ein oder suche ihn über Spotlight. Prüfe Parameter vor dem Lauf.
4. **Command Palette bedienen** — Öffne die Palette, suche nach Titel oder Synonym und bestätige den markierten Treffer. Spotlight zeigt höchstens zehn DisplayPilot-Vorschläge.

### Grenzen und wichtige Hinweise
- Globale Hotkeys benötigen Eingabeüberwachung und können mit anderen Apps kollidieren.
- Spotlight-Vorschläge sind auf zehn DisplayPilot-Treffer begrenzt.
- Shortcuts und App Intents umgehen keine Hardware-, Fokus- oder Berechtigungsgrenzen.

### Wenn es nicht wie erwartet funktioniert
1. **Hotkey reagiert nicht** — Prüfe Eingabeüberwachung, Konflikte und ob die Zielaktion aktuell verfügbar ist. Weise testweise eine andere eindeutige Kombination zu.
2. **Aktion fehlt in Spotlight** — Starte DisplayPilot, prüfe App-Intent-Verfügbarkeit und suche mit genauerem Namen. Nutze Command Palette als direkten Fallback.

## Tonausgabe, Mikrofon und Text ohne Formatierung
**Alltag** · 0.3.0
Wechsle das Ausgabegerät, schalte das Mikrofon stumm und setze Text ohne Formatierung ein, ohne die aktuelle App zu verlassen.

### Die drei Kurzbefehle
Du änderst sie unter Einstellungen > Shortcuts.
1. **Tonausgabe wechseln (⌃⌥⌘O)** — Schaltet auf das nächste angeschlossene Ausgabegerät und zeigt seinen Namen. Virtuelle Geräte werden übersprungen.
2. **Mikrofon stummschalten (⌃⌥⌘S)** — Schaltet das Mikrofon des Mac stumm und wieder an. Wechselst du das Mikrofon, wird auch das neue stumm. Beim Beenden von DisplayPilot ist das Mikrofon wieder an.
3. **Ohne Formatierung einsetzen (⌃⌥⌘V)** — Setzt den kopierten Text ohne Schriftart, Farbe und Links ein. Danach liegt wieder das Original in der Zwischenablage. Benötigt die Bedienungshilfen.

### Eigenes Ausgabegerät pro App
Öffne „Lautstärke pro App“ und wähle beim Lautsprechersymbol einer App ein Gerät, zum Beispiel Musik auf dem Fernseher und den Anruf auf dem Headset. „Wie System“ hebt die Wahl auf.

### Grenzen und wichtige Hinweise
- Ist das gewählte Gerät nicht verbunden, spielt die App über die Systemausgabe. Deine Wahl bleibt gespeichert.
- Solange du auf mehreren Geräten gleichzeitig hörst, pausieren die eigenen Ausgabegeräte.
- Einige Mikrofone lassen sich nicht stummschalten. DisplayPilot meldet dann, dass man dich weiterhin hört.
- Ein eigenes Ausgabegerät braucht die Erlaubnis für Systemaudio. Der Ton wird weder aufgezeichnet noch gespeichert.

## Privacy Guard und Präsentationsmodus
**Datenschutz** · 0.1.0 (Build 1) · 2026-08-04 · partially-verified
Schütze sensible Fenster und Zwischenablage-Inhalte bei Bildschirmfreigaben mit sichtbaren, überprüfbaren Regeln.
Web: /de/hilfe/privacy-guard-und-praesentationsmodus/
### Voraussetzungen
- Bedienungshilfen für Fensterregeln
- geprüfte Freigabe-App

### Was geschützt wird
Privacy Guard erkennt definierte sensible Fenster und wendet die gewählte Schutzreaktion an. Der Präsentationsmodus ergänzt dies um eine zeitlich sichtbare Sitzung, in der Clipboard Shelf, Smart Paste und Erweiterungs-Schnellaktionen verborgen oder blockiert werden können.

### Schritt für Schritt
1. **Sensible App festlegen** — Öffne Einstellungen > Datenschutz, füge die App über ihre Bundle-ID hinzu und begrenze die Regel bei Bedarf auf stabile Fenstertitelmerkmale.
2. **Reaktion wählen** — Wähle die sichtbare Schutzreaktion und teste sie mit synthetischem Inhalt. Prüfe, dass ein normales Fenster derselben App nicht unbeabsichtigt blockiert wird.
3. **Präsentation starten** — Öffne den Präsentationsmodus, prüfe Schutzumfang und Dauer und starte erst danach die externe Bildschirmfreigabe.
4. **Aktiven Schutz prüfen** — Kontrolliere im sichtbaren Status, dass die Sitzung aktiv ist. Teste vor Gästen, ob Shelf, Smart Paste und gewählte Erweiterungen tatsächlich gesperrt sind.
5. **Sitzung beenden** — Beende zuerst die Bildschirmfreigabe und danach den Präsentationsmodus. Prüfe, dass normale Oberflächen kontrolliert zurückkehren.

### Grenzen
- Privacy Guard ersetzt keine Prüfung der tatsächlich freigegebenen Fenster oder Displays.
- Fenstertitel können sich ändern; zu breite Regeln können normale Inhalte ausblenden, zu enge Regeln sensible Inhalte verpassen.
- Geschützte Video-, Remote-Desktop- oder systemeigene Oberflächen können weniger Metadaten liefern.
- Ein aktiver Präsentationsmodus muss sichtbar bleiben und darf nicht als unsichtbare Vollschutz-Garantie vermarktet werden.

### Fehler sicher eingrenzen
1. **Regel greift nicht** — Prüfe Bundle-ID, sichtbaren Fenstertitel, Bedienungshilfen und den aktiven Regelstatus mit synthetischen Daten. Erweitere die Regel nur schrittweise.
2. **Oberfläche bleibt gesperrt** — Prüfe den sichtbaren Präsentationsstatus und beende die Sitzung regulär. Setze nicht die gesamte App zurück, solange Sitzungszustand und Diagnose verfügbar sind.

## Datenschutz, Speicherung und Netzwerkzugriffe
**Datenschutz** · 0.1.0 (Build 1) · 2026-08-04 · partially-verified
Verstehe, welche Daten lokal verschlüsselt liegen, welche Schlüssel im Schlüsselbund bleiben und welche Funktionen bewusst Netzwerkzugriff nutzen.
Web: /de/hilfe/datenschutz-speicherung-und-netzwerk/
### Speicher- und Vertrauensgrenzen
DisplayPilot speichert Einstellungen und Funktionsdaten auf dem Mac. Clipboard-Inhalte werden in der lokalen SQLite-Datenbank verschlüsselt; Suchbegriffe werden über einen Blindindex zugeordnet. Schlüssel und sensible Gerätegeheimnisse gehören in den macOS-Schlüsselbund.
- Lokale App-Daten: Einstellungen, Workspaces, Regeln, Protokoll- und Diagnosemetadaten.
- Verschlüsselte Datenbank: opt-in Clipboard-Verlauf, Bibliothek und zugehörige Metadaten.
- Schlüsselbund: Datenbankschlüssel, Vault-Schlüssel, webOS-Client-Key und ähnliche Secrets.
- Optionales CloudKit: nur nach aktiviertem Sync und nach dem dort gewählten Umfang.
- Lokales Netzwerk: LG-webOS-Erkennung, Pairing und Steuerung; kein allgemeiner Internetbedarf daraus ableiten.

### Datenumfang kontrollieren
1. **Opt-ins prüfen** — Öffne Clipboard-, Sync-, Vault- und Erweiterungseinstellungen getrennt. Aktiviere nur die benötigten Bereiche.
2. **Ausschlüsse setzen** — Schließe Passwortmanager, sensible Apps und nicht benötigte Datenarten vom Verlauf und von Automationen aus.
3. **Aufbewahrung wählen** — Setze eine zur Nutzung passende Aufbewahrungsdauer und lösche Test- oder sensible Einträge bewusst über die vorgesehene Oberfläche.
4. **Diagnose redigieren** — Prüfe vor Export die Vorschau. Pfade, Fenstertitel, Clipboard-Inhalte, Hosts, IP/MAC, Tokens, Schlüssel und Recovery-Codes dürfen nicht im Supportarchiv stehen.

### Ehrliche Grenzen
- Eine lokale Kernfunktion bedeutet nicht, dass jede optionale Integration offline ist.
- CloudKit- und webOS-Funktionen benötigen ihre ausdrücklich beschriebenen Netzwerkpfade.
- Verschlüsselung schützt nicht vor einem bereits entsperrten Benutzerkonto oder vor Einsetzen in die falsche App.
- Backups enthalten bewusst keine Schlüssel; ohne Keychain oder Recovery-Pfad kann verschlüsselter Inhalt nicht lesbar sein.

## AltTab, Moom und Paste kontrolliert migrieren
**Support** · 0.1.0 (Build 1) · 2026-08-04 · partially-verified
Finde unterstützte Quelldaten, prüfe Vorschau und Umfang und importiere erst nach einem Backup ohne die Originale anzutasten.
Web: /de/hilfe/alttab-moom-und-paste-importieren/
### Voraussetzungen
- Quell-App auf demselben Benutzerkonto
- aktuelles DisplayPilot-Backup

### Sicherer Importablauf
1. **Backup erstellen** — Öffne Einstellungen > Diagnose > Backup und erzeuge vor dem Import ein geprüftes Backup der aktuellen DisplayPilot-Daten.
2. **Quelle suchen** — Öffne Migration und starte die Erkennung für AltTab, Moom oder Paste. Gewähre Dateizugriff nur auf den angezeigten Quellordner.
3. **Vorschau prüfen** — Lies erkannte Version, Zeitraum, Anzahl, Auslassungen und Konflikte. Wähle bei Paste einen begrenzten Datums- oder Mengenbereich.
4. **Import ausführen** — Bestätige nur die gewünschten Datentypen. Lass die Quell-App und ihre Originaldaten unverändert, bis das Ergebnis geprüft ist.
5. **Ergebnis verifizieren** — Prüfe importierte Shortcuts, Layouts oder Clipboard-Einträge mit synthetischen Beispielen und lies den Ergebnisbericht für Auslassungen.

### Quellspezifische Grenzen
- AltTab: Nur erkannte, unterstützte Einstellungen werden in passende Window-Switcher-Optionen übersetzt.
- Moom: Layouts und Zonen können wegen unterschiedlicher Display- und Koordinatenmodelle eine manuelle Nachprüfung brauchen.
- Paste: Verlauf ist besonders sensibel; Umfang begrenzen, Secrets ausschließen und Import nicht mit Cloud-Sync verwechseln.
- Der Import löscht oder deinstalliert keine Quell-App.

### Wenn die Quelle fehlt
1. **Standardpfad prüfen** — Starte die Quell-App einmal, bestätige denselben macOS-Benutzer und prüfe, ob die unterstützte Version lokale Daten angelegt hat.
2. **Zugriff gezielt geben** — Wähle nur den erwarteten Quellordner. Kopiere, verschiebe oder ändere die Quelldaten nicht als ersten Reparaturversuch.
3. **Stoppen und berichten** — Wenn Erkennung oder Vorschau weiterhin unplausibel ist, brich vor Import ab und sende einen redigierten Diagnosebericht.

## Backup, Datenbank-Recovery und Diagnose
**Support** · 0.1.0 (Build 1) · 2026-08-04 · partially-verified
Sichere Konfigurationen ohne Secrets, erhalte Originaldaten bei Datenbankproblemen und teile nur redigierte Diagnoseinformationen.
Web: /de/hilfe/backup-datenbank-diagnose-und-release-status/
### Backup und Restore
1. **Umfang prüfen** — Öffne Einstellungen > Diagnose > Backup und lies, welche Einstellungen, Workspaces und Daten eingeschlossen oder bewusst ausgeschlossen werden.
2. **Backup erzeugen** — Speichere das Archiv an einem geschützten Ort und notiere App-Version sowie Zeitpunkt. Schlüssel, Tokens und temporäre Dateien bleiben ausgeschlossen.
3. **Restore zuerst planen** — Öffne ein Backup und prüfe Version, Inhalt und Konflikte in der Vorschau. Ersetze aktuelle Daten erst nach einem zusätzlichen aktuellen Backup.

### Datenbank-Migration und Recovery
1. **App schließen** — Beende DisplayPilot regulär, wenn eine Datenbankmigration oder Integritätswarnung angezeigt wird. Vermeide parallele Schreibzugriffe.
2. **Original erhalten** — Erstelle über den angebotenen Recovery-Pfad eine Kopie des Originalbestands. Benenne, verschiebe oder lösche Datenbankdateien nicht manuell.
3. **Recovery prüfen** — Starte die vorgesehene Migration oder Wiederherstellung und prüfe danach Zähler, Bibliothek und Suchindex. Ein Teilergebnis bleibt als solches sichtbar.

### Diagnose- und Release-Bericht
1. **Bereiche aktualisieren** — Aktualisiere Security, Compatibility, Hardware und Events. Release Readiness bewertet das konkrete Artefakt und seine Signatur-/Notarisierungsnachweise.
2. **Redaktion prüfen** — Öffne die Vorschau und suche ausdrücklich nach Clipboard-Inhalten, Fenstertiteln, Pfaden, Hosts, IP/MAC, Tokens, Keys und Recovery-Codes.
3. **Sicher senden** — Sende nur das redigierte Exportarchiv über den offiziellen Supportweg. Teile niemals Datenbank-, Keychain- oder Recovery-Dateien ungeprüft.

### Grenzen und Stop-Punkte
- Ein Backup enthält bewusst keine Schlüssel und ist daher nicht automatisch auf einem anderen Benutzerkonto entschlüsselbar.
- Datenbank-Reset oder manuelles Löschen ist kein erster Troubleshooting-Schritt.
- Release Readiness beweist nur das konkret geprüfte Artefakt, nicht einen später neu gebauten Download.
- Bei unerklärlichem Datenverlust oder Integritätsfehler vor jeder Bereinigung stoppen und Original plus redigierte Diagnose sichern.

## Fehlerbehebung nach sichtbarem Symptom
**Support** · 0.1.0 (Build 1) · 2026-08-04 · partially-verified
Grenze die 16 wichtigsten Fehlerzustände ein, ohne Hardware, Originaldaten oder Sicherheitseinstellungen vorschnell zurückzusetzen.
Web: /de/hilfe/fehlerbehebung-nach-symptom/
### Vor jedem Eingriff
Arbeite vom sichtbaren Symptom aus. Aktualisiere Status, prüfe die kleinste betroffene Funktion und bewahre Originaldaten sowie aktuelle Hardwarezustände. Ein Reset, manuelles Datenbanklöschen, Zertifikatswechsel oder Neu-Pairing ist niemals der erste Schritt.

### Display oder Preset wird nicht vollständig angewendet
Symptom: Nach Display-Set, Skalierung, Workspace oder Preset bleiben einzelne Ziele unverändert oder das Ergebnis ist partiell.
1. **Gefahrlos prüfen** — Öffne keine macOS-Displaydateien manuell. Notiere aktuelle Verkabelung und prüfe, ob macOS alle erwarteten Displays sieht.
2. **Konkreter UI-Weg** — Öffne Einstellungen > Displays > Hardware prüfen, danach das betroffene Preset oder den Workspace und lies Plan sowie Ergebnis pro Schritt.
3. **Erwartetes Resultat** — Jeder verfügbare Schritt ist erfolgreich; fehlende Hardware oder Modi erscheinen ausdrücklich als ausgelassen, nicht verfügbar oder Fallback.
4. **Stop-Punkt** — Stoppe vor Neuverkabelung, Display-Override oder Löschen des Presets, wenn die aktuelle Topologie nicht eindeutig ist. Nutze Undo, falls angeboten.
5. **Redigierte Diagnose** — Bleibt das Symptom bestehen, öffne Einstellungen > Diagnose > Diagnosebericht, prüfe die Redaktionsvorschau und sende nur das bereinigte Archiv an den offiziellen Support.
- Wahrscheinliche Ursachen:
- Ein Display ist getrennt oder wurde neu identifiziert.
- Skalierungsmodus, Input oder DDC-Fähigkeit fehlt am konkreten Pfad.
- Der Plan enthält einen bewusst nicht bestätigten Fallback.

### Monitor-Helligkeit ändert sich nicht
Symptom: Der Regler bewegt sich, aber das sichtbare Monitorbild oder der zurückgelesene Wert bleibt gleich.
1. **Gefahrlos prüfen** — Ändere nur einen kleinen Wert und notiere den Ausgangswert. Prüfe Kabel, Dock, aktiven Eingang und Monitor-OSD ohne Firmware-Reset.
2. **Konkreter UI-Weg** — Öffne Einstellungen > Displays > Hardware prüfen, wähle den Monitor und vergleiche Backend, Write-Status und Readback. Teste danach den Software-Fallback getrennt.
3. **Erwartetes Resultat** — Ein bestätigter Hardwarewert wird zurückgelesen; andernfalls kennzeichnet DisplayPilot den Pfad ehrlich als fehlgeschlagen oder Software-Dimming.
4. **Stop-Punkt** — Stoppe vor DDC-Erzwingung, Monitor-Reset oder wiederholtem Power-Cycling. Stelle den Ausgangswert wieder her, wenn der Monitor reagiert.
5. **Redigierte Diagnose** — Bleibt das Symptom bestehen, öffne Einstellungen > Diagnose > Diagnosebericht, prüfe die Redaktionsvorschau und sende nur das bereinigte Archiv an den offiziellen Support.
- Wahrscheinliche Ursachen:
- DDC-Schreibzugriff wird vom Monitor, Dock oder Eingang nicht angenommen.
- Der Bildschirm nutzt ein anderes Backend oder nur Software-Dimming.
- Ein Monitor-OSD, HDR-Modus oder Hardwarelimit blockiert die Änderung.

### DDC/CI ist unbekannt oder nicht unterstützt
Symptom: Die Hardwareprüfung zeigt für Helligkeit, Lautstärke, Input oder Power Unknown oder Unsupported.
1. **Gefahrlos prüfen** — Prüfe das Monitorhandbuch und die DDC/CI-OSD-Option. Ändere immer nur einen physischen Faktor und dokumentiere den Zustand.
2. **Konkreter UI-Weg** — Führe Einstellungen > Displays > Hardware prüfen erneut aus und lies jede Capability getrennt. Verwende den sichtbaren nativen oder Software-Fallback, wenn vorhanden.
3. **Erwartetes Resultat** — Unterstützte Funktionen erhalten stabilen Write/Readback; nicht unterstützte bleiben sichtbar begrenzt und werden nicht als Erfolg simuliert.
4. **Stop-Punkt** — Stoppe vor inoffiziellen DDC-Tools, Firmware-Flash oder Registry-Overrides. Hardwareabhängigkeit ist ein zulässiges Endergebnis.
5. **Redigierte Diagnose** — Bleibt das Symptom bestehen, öffne Einstellungen > Diagnose > Diagnosebericht, prüfe die Redaktionsvorschau und sende nur das bereinigte Archiv an den offiziellen Support.
- Wahrscheinliche Ursachen:
- Der Monitor meldet keine stabile Capability oder keinen Readback.
- Kabel, Dock, Eingang oder Monitorfirmware reicht DDC nicht durch.
- Die einzelne VCP-Funktion wird vom Monitor nicht unterstützt.

### LG webOS wird nicht gefunden
Symptom: Die lokale Gerätesuche zeigt den erwarteten LG-TV nicht an.
1. **Gefahrlos prüfen** — Prüfe am TV dessen sichtbaren Namen und Netzwerkstatus. Teile keine IP- oder MAC-Adresse im Chat oder Screenshot.
2. **Konkreter UI-Weg** — Öffne Einstellungen > Inputs > LG webOS, prüfe Local Network, starte Aktualisieren und verwende nur eine bestätigte lokale Hostadresse für die gezielte Verbindung.
3. **Erwartetes Resultat** — Der richtige TV erscheint mit nachvollziehbarem Host- und Trust-Status; es wird noch kein fremdes Gerät gepairt.
4. **Stop-Punkt** — Stoppe vor Router-Umbau, Netzwerkreset oder Pairing mit einem nicht eindeutig identifizierten Gerät.
5. **Redigierte Diagnose** — Bleibt das Symptom bestehen, öffne Einstellungen > Diagnose > Diagnosebericht, prüfe die Redaktionsvorschau und sende nur das bereinigte Archiv an den offiziellen Support.
- Wahrscheinliche Ursachen:
- Mac und TV befinden sich nicht im selben lokalen Netzsegment.
- Local-Network-Zugriff fehlt oder Discovery ist am Router isoliert.
- TV, Netzwerksteuerung oder Wake-on-LAN ist nicht bereit.

### LG Pairing oder Zertifikatsbindung reparieren
Symptom: Pairing schlägt fehl, der Client-Key wird abgelehnt oder DisplayPilot meldet ein geändertes Zertifikat.
1. **Gefahrlos prüfen** — Vergleiche TV-Name und sichtbare Geräteinformationen vor jeder Trust-Änderung. Sichere oder teile Client-Key und Zertifikatsdetails nicht extern.
2. **Konkreter UI-Weg** — Öffne Einstellungen > Inputs > LG webOS, wähle das bekannte Gerät und nutze Pairing reparieren oder Neues Zertifikat vertrauen nur nach positiver Identifikation am TV.
3. **Erwartetes Resultat** — Der TV zeigt eine neue Bestätigung, der Trust-Status wird grün und eine harmlose Statusabfrage funktioniert.
4. **Stop-Punkt** — Stoppe sofort, wenn Host, Name oder Zertifikat nicht zum physischen TV passt. Lösche nicht pauschal alle Keychain-Einträge.
5. **Redigierte Diagnose** — Bleibt das Symptom bestehen, öffne Einstellungen > Diagnose > Diagnosebericht, prüfe die Redaktionsvorschau und sende nur das bereinigte Archiv an den offiziellen Support.
- Wahrscheinliche Ursachen:
- TV wurde zurückgesetzt oder die webOS-App-Daten änderten sich.
- Host zeigt inzwischen auf ein anderes Gerät.
- Zertifikat oder gespeicherter Client-Key passt nicht mehr.

### Fenster lassen sich nicht bewegen oder wiederherstellen
Symptom: Snap, Displaywechsel oder Layout-Restore führt für ein oder mehrere Fenster keine Änderung aus.
1. **Gefahrlos prüfen** — Öffne ein unkritisches Standardfenster und fokussiere es. Bewahre das vorhandene Layout und nutze keine manuelle AX-Datenmanipulation.
2. **Konkreter UI-Weg** — Öffne Einstellungen > Berechtigungen und aktualisiere Bedienungshilfen. Prüfe danach Fenster > Layout-Wiederherstellungsplan und das Ergebnis pro Fenster.
3. **Erwartetes Resultat** — Das Testfenster lässt sich bewegen; unpassende Layout-Fenster werden als fehlend oder partiell gemeldet.
4. **Stop-Punkt** — Stoppe vor Löschen des Layouts oder Reset der App. Nutze Undo, wenn ein Fenster auf dem falschen Ziel landet.
5. **Redigierte Diagnose** — Bleibt das Symptom bestehen, öffne Einstellungen > Diagnose > Diagnosebericht, prüfe die Redaktionsvorschau und sende nur das bereinigte Archiv an den offiziellen Support.
- Wahrscheinliche Ursachen:
- Bedienungshilfen fehlt oder wurde nach einem Update entzogen.
- Kein normales fokussiertes Fenster ist vorhanden.
- App-Fenster ist geschützt, geschlossen oder im Layout nicht mehr eindeutig.

### Window Switcher zeigt keine Live-Vorschauen
Symptom: Der Switcher zeigt Fenster und App-Symbole, aber keine Miniaturansichten.
1. **Gefahrlos prüfen** — Prüfe, ob Titel und Icons korrekt sind; dieser Fallback ist nutzbar. Teste keine sensiblen Fenster als Vorschauprobe.
2. **Konkreter UI-Weg** — Öffne Einstellungen > Berechtigungen > Bildschirmaufnahme, erteile Zugriff, starte DisplayPilot bei Bedarf neu und prüfe Fenster > Window Switcher > Vorschauen.
3. **Erwartetes Resultat** — Normale Testfenster zeigen aktuelle Miniaturen; geschützte Fenster bleiben mit Icon oder Privacy-Platzhalter sichtbar.
4. **Stop-Punkt** — Stoppe vor Aufhebung von Schutzmechanismen in der Quell-App. Ein Icon-Fallback ist korrekter als eine erzwungene Aufnahme.
5. **Redigierte Diagnose** — Bleibt das Symptom bestehen, öffne Einstellungen > Diagnose > Diagnosebericht, prüfe die Redaktionsvorschau und sende nur das bereinigte Archiv an den offiziellen Support.
- Wahrscheinliche Ursachen:
- Bildschirmaufnahme fehlt oder benötigt einen App-Neustart.
- Das einzelne Fenster schützt seinen Inhalt.
- Vorschau ist in den Switcher-Einstellungen deaktiviert.

### Globaler Shortcut reagiert nicht
Symptom: Eine konfigurierte Tastenkombination öffnet keine Oberfläche oder startet keine Aktion.
1. **Gefahrlos prüfen** — Führe die Zielaktion zuerst über ihre sichtbare DisplayPilot-Oberfläche aus. Ändere keine systemweiten Shortcuts ohne Notiz des Ausgangszustands.
2. **Konkreter UI-Weg** — Öffne Einstellungen > Berechtigungen > Eingabeüberwachung und danach Einstellungen > Aktionen beziehungsweise die betroffene Funktionsseite. Weise testweise eine eindeutige Kombination zu.
3. **Erwartetes Resultat** — Die Kombination wird als gültig angezeigt und löst dieselbe registrierte Aktion wie die sichtbare Oberfläche aus.
4. **Stop-Punkt** — Stoppe vor dem Entfernen anderer Accessibility-Tools oder globaler Systembelegungen. Dokumentiere den Konflikt stattdessen im Diagnosebericht.
5. **Redigierte Diagnose** — Bleibt das Symptom bestehen, öffne Einstellungen > Diagnose > Diagnosebericht, prüfe die Redaktionsvorschau und sende nur das bereinigte Archiv an den offiziellen Support.
- Wahrscheinliche Ursachen:
- Eingabeüberwachung fehlt.
- Die Kombination kollidiert mit macOS oder einer anderen App.
- Die Zielaktion ist im aktuellen Kontext nicht verfügbar.

### Clipboard-Verlauf bleibt leer
Symptom: Nach dem Kopieren eines normalen Testtexts erscheint kein neuer Verlaufseintrag.
1. **Gefahrlos prüfen** — Kopiere ausschließlich einen synthetischen Testtext. Ändere keine Datenbankdatei und deaktiviere keine Passwortmanager-Ausschlüsse als Schnelltest.
2. **Konkreter UI-Weg** — Öffne Einstellungen > Zwischenablage, prüfe Consent, Pause, App-Ausschlüsse und Aufbewahrung. Öffne danach Bibliothek und entferne Suchfilter.
3. **Erwartetes Resultat** — Der synthetische Eintrag erscheint einmal und ist suchbar; ausgeschlossene Quellen bleiben ausgeschlossen.
4. **Stop-Punkt** — Stoppe vor Datenbank-Reset oder Keychain-Löschen. Bei Schlüssel- oder Integritätsfehler Originaldaten sichern und Diagnose erstellen.
5. **Redigierte Diagnose** — Bleibt das Symptom bestehen, öffne Einstellungen > Diagnose > Diagnosebericht, prüfe die Redaktionsvorschau und sende nur das bereinigte Archiv an den offiziellen Support.
- Wahrscheinliche Ursachen:
- Verlauf ist nicht aktiviert oder pausiert.
- Quell-App beziehungsweise Datentyp ist ausgeschlossen.
- Datenbank- oder Schlüsselstatus verhindert Speicherung.

### Shelf kopiert nur, statt einzusetzen
Symptom: Der gewählte Inhalt liegt danach in der Zwischenablage, erscheint aber nicht im fokussierten Feld.
1. **Gefahrlos prüfen** — Nutze ein leeres, unkritisches Textfeld. Prüfe, ob manuelles Command-V dort funktioniert, ohne sensible Clipboard-Inhalte zu verwenden.
2. **Konkreter UI-Weg** — Öffne Einstellungen > Berechtigungen > Bedienungshilfen, beende gegebenenfalls Präsentationsmodus und wähle im Shelf ausdrücklich Direkt einsetzen statt Kopieren.
3. **Erwartetes Resultat** — Der Testtext erscheint im weiterhin fokussierten Feld; bei unsicherem Ziel bleibt Copy der sichtbare sichere Fallback.
4. **Stop-Punkt** — Stoppe, wenn das Ziel ein Passwort-, Terminal- oder anderes sicheres Feld ist. Umgehe die Target-Prüfung nicht.
5. **Redigierte Diagnose** — Bleibt das Symptom bestehen, öffne Einstellungen > Diagnose > Diagnosebericht, prüfe die Redaktionsvorschau und sende nur das bereinigte Archiv an den offiziellen Support.
- Wahrscheinliche Ursachen:
- Bedienungshilfen für den Paste-Befehl fehlt.
- Das Ziel ist nicht editierbar oder nicht mehr fokussiert.
- Präsentationsmodus oder Secure-Target-Prüfung blockiert Direktes Einsetzen.

### Smart Paste bleibt geschlossen
Symptom: Die Smart-Paste-Oberfläche öffnet nicht oder schließt direkt mit einem Sicherheitsgrund.
1. **Gefahrlos prüfen** — Lies den sichtbaren Blockiergrund und teste nur mit synthetischem Einzeilentext in einem normalen Editor.
2. **Konkreter UI-Weg** — Öffne Einstellungen > Datenschutz für Präsentationsstatus, danach Zwischenablage > Smart Paste für Regel, Ziel-App und Sicherheitsgrenzen.
3. **Erwartetes Resultat** — Smart Paste öffnet im sicheren Testziel mit Vorschau; Secrets und mehrzeilige Terminalinhalte bleiben bestätigt oder blockiert.
4. **Stop-Punkt** — Stoppe vor Aufweichen der Secret-, Secure-Target- oder Terminalregel. Ein absichtlicher Fail-closed-Status ist kein Defekt.
5. **Redigierte Diagnose** — Bleibt das Symptom bestehen, öffne Einstellungen > Diagnose > Diagnosebericht, prüfe die Redaktionsvorschau und sende nur das bereinigte Archiv an den offiziellen Support.
- Wahrscheinliche Ursachen:
- Präsentationsmodus ist aktiv.
- Zielkontext ist unsicher, nicht editierbar oder verloren.
- Secret- oder Terminalregel verlangt eine Bestätigung.

### OCR oder Farbpipette startet nicht
Symptom: Die Erweiterungsaktion öffnet keine Auswahl oder meldet fehlenden Zugriff.
1. **Gefahrlos prüfen** — Verwende eine inhaltsfreie Testfläche. Versuche nicht, geschützte Video- oder Remote-Desktop-Flächen zu erfassen.
2. **Konkreter UI-Weg** — Öffne Einstellungen > Erweiterungen und aktiviere Color Tools beziehungsweise Screen Text Finder. Prüfe dann Berechtigungen > Bildschirmaufnahme und den Präsentationsstatus.
3. **Erwartetes Resultat** — Die Auswahl startet auf einer normalen Testfläche; ohne Zugriff bleibt eine klare Berechtigungs- oder Privacy-Meldung.
4. **Stop-Punkt** — Stoppe vor Deaktivieren von Inhaltsschutz in anderen Apps. Nutze manuelle Farbeingabe oder vorhandenen Text als sicheren Fallback.
5. **Redigierte Diagnose** — Bleibt das Symptom bestehen, öffne Einstellungen > Diagnose > Diagnosebericht, prüfe die Redaktionsvorschau und sende nur das bereinigte Archiv an den offiziellen Support.
- Wahrscheinliche Ursachen:
- Die integrierte Erweiterung ist deaktiviert.
- Bildschirmaufnahme fehlt oder benötigt einen Neustart.
- Präsentationsmodus verbirgt Erweiterungsaktionen.

### iCloud-Sync meldet fehlendes Entitlement
Symptom: Sync kann nicht aktiviert werden und zeigt, dass der laufende Build keine passende CloudKit-Berechtigung besitzt.
1. **Gefahrlos prüfen** — Prüfe App-Version und Quelle. Erstelle keinen neuen iCloud-Container und ändere keine Apple-Developer-Konfiguration als Nutzerreparatur.
2. **Konkreter UI-Weg** — Öffne Einstellungen > Zwischenablage > Sync und notiere den sichtbaren Status. Öffne Einstellungen > Diagnose > Security/Release und aktualisiere den Artefaktbericht.
3. **Erwartetes Resultat** — Ein korrekt freigegebener Build weist das Entitlement nach; andernfalls bleibt Sync aus, lokale Clipboard-Funktionen bleiben getrennt nutzbar.
4. **Stop-Punkt** — Stoppe vor Neu-Signierung, Containerwechsel oder Schlüsselrotation. Melde Artefaktversion und redigierten Release-Bericht an Support.
5. **Redigierte Diagnose** — Bleibt das Symptom bestehen, öffne Einstellungen > Diagnose > Diagnosebericht, prüfe die Redaktionsvorschau und sende nur das bereinigte Archiv an den offiziellen Support.
- Wahrscheinliche Ursachen:
- Der verwendete Build wurde ohne das Release-Entitlement signiert.
- Container- oder Signaturkonfiguration gehört nicht zum Artefakt.
- Es läuft ein lokaler Entwicklungsbuild statt des freigegebenen Builds.

### Finder Cut/Paste kollidiert mit Command X
Symptom: Command-X löst die falsche Aktion aus, reagiert doppelt oder beeinflusst Text statt ausgewählter Finder-Dateien.
1. **Gefahrlos prüfen** — Erstelle eine entbehrliche Testdatei in einem temporären Ordner und notiere Quelle sowie Ziel. Verwende keine Originaldokumente.
2. **Konkreter UI-Weg** — Öffne Einstellungen > Erweiterungen > Finder Cut/Paste, prüfe Shortcut und Sicherheitsstatus. Fokussiere Finder, markiere genau die Testdatei und führe Cut dann Paste im Testziel aus.
3. **Erwartetes Resultat** — Genau die Testdatei wechselt einmal den Ordner; Textfelder und andere Apps behalten ihr normales Command-X-Verhalten.
4. **Stop-Punkt** — Stoppe bei Mehrfachauslösung, uneindeutiger Auswahl oder abweichendem Ziel. Nutze Finder Undo und ändere den Shortcut statt Originaldateien erneut zu testen.
5. **Redigierte Diagnose** — Bleibt das Symptom bestehen, öffne Einstellungen > Diagnose > Diagnosebericht, prüfe die Redaktionsvorschau und sende nur das bereinigte Archiv an den offiziellen Support.
- Wahrscheinliche Ursachen:
- Shortcut überschneidet sich mit einer anderen App oder Systembelegung.
- Finder ist nicht eindeutig vorn oder Auswahl ist keine Datei.
- Bedienungshilfen oder Eingabeüberwachung fehlt.

### Migration findet AltTab, Moom oder Paste nicht
Symptom: Die Quellerkennung meldet keine unterstützte Installation oder keinen lesbaren Datenbestand.
1. **Gefahrlos prüfen** — Starte die Quell-App einmal und prüfe Version sowie denselben macOS-Benutzer. Kopiere, verschiebe oder bearbeite ihre Daten nicht.
2. **Konkreter UI-Weg** — Öffne Einstellungen > Migration, aktualisiere die betreffende Quelle und wähle bei Aufforderung nur den erwarteten lokalen Quellordner.
3. **Erwartetes Resultat** — Eine unterstützte Quelle erscheint mit Version, Umfang und Vorschau; eine nicht unterstützte Version bleibt mit nachvollziehbarem Grund aus.
4. **Stop-Punkt** — Stoppe vor manueller Datenkonvertierung oder Import ohne Vorschau. Bewahre Quelldaten unverändert und melde nur redigierte Pfadinformationen.
5. **Redigierte Diagnose** — Bleibt das Symptom bestehen, öffne Einstellungen > Diagnose > Diagnosebericht, prüfe die Redaktionsvorschau und sende nur das bereinigte Archiv an den offiziellen Support.
- Wahrscheinliche Ursachen:
- Quell-App liegt in einem anderen Benutzerkonto oder wurde nie gestartet.
- Version oder Datenformat wird nicht unterstützt.
- Der erwartete Ordner benötigt gezielten Dateizugriff.

### Diagnosebericht sicher an Support senden
Symptom: Support benötigt technische Informationen, aber der Bericht könnte private App-, Fenster-, Clipboard-, Geräte- oder Pfaddaten enthalten.
1. **Gefahrlos prüfen** — Reproduziere das Problem einmal mit synthetischen Daten und notiere nur Zeitpunkt, sichtbares Symptom und ungefährliche Schritte. Schließe sensible Apps vorher.
2. **Konkreter UI-Weg** — Öffne Einstellungen > Diagnose, aktualisiere relevante Bereiche und wähle Diagnosebericht. Prüfe jede Vorschauseite vor dem Export.
3. **Erwartetes Resultat** — Das Archiv enthält Versionen, Status und redigierte Ereignisse, aber keine Clipboard-Inhalte, Fenstertitel, privaten Pfade, Hosts, IP/MAC, Tokens, Keys, Zertifikatsdetails oder Recovery-Codes.
4. **Stop-Punkt** — Stoppe den Versand, sobald ein privater Wert sichtbar ist. Hänge niemals Datenbank, Keychain-Export, Recovery-Code oder unredigiertes Log manuell an.
5. **Redigierte Diagnose** — Bleibt das Symptom bestehen, öffne Einstellungen > Diagnose > Diagnosebericht, prüfe die Redaktionsvorschau und sende nur das bereinigte Archiv an den offiziellen Support.
- Wahrscheinliche Ursachen:
- Die Vorschau wurde nicht gelesen.
- Ein unredigierter Einzel-Log oder Datenbankbestand wurde manuell angehängt.
- Host-, Geräte- oder Schlüsselwerte stammen aus einem Hardware- oder Sync-Fehler.

## Recorder und Hub datensparsam diagnostizieren
**Support** · 0.1.0 (Build 1) · 2026-08-04 · partially-verified
Erstelle einen redigierten Zustandsbericht, ohne Frames, Audio, Transkripte, Dateinamen, Schlüssel oder Zugriffstokens preiszugeben.
Web: /de/hilfe/recorder-und-hub-datensparsam-diagnostizieren/
### Was du damit erreichst
Support benötigt Zustände und aggregierte Zähler, nicht private Aufnahmen oder Zugangsdaten. Verwende für Reproduktionen ausschließlich synthetische Medien und Texte.

### Schritt für Schritt
1. **Synthetisch reproduzieren** — Schließe sensible Apps und reproduziere den Fehler mit dem QA-Raster oder einem neutralen Testprojekt. Notiere Zeit und sichtbaren Zustand.
2. **Vorschau kontrollieren** — Öffne Einstellungen > Diagnose, aktualisiere die Zustände und lies jede Vorschauseite vor dem Export.
3. **Inhalte ausschließen** — Frames, Audio, Transkript- und Kapiteltext, Dateinamen und Pfade, AI-Schlüssel, Pairing-/Geräte-/Freigabetokens sowie Hub-Passwörter dürfen nicht enthalten sein.
4. **Nur redigiert senden** — Sende ausschließlich das erzeugte redigierte Archiv über den offiziellen Supportweg. Hänge keine Datenbank, Keychain-Exporte oder Rohlogs an.

### Grenzen und wichtige Hinweise
- Ein erfolgreicher Diagnoseexport beweist keine funktionierende Aufnahme oder Wiedergabe.
- Containerlogs können Betriebsfehler zeigen, dürfen aber keine Medieninhalte oder Roh-Tokens enthalten.
- Ein echter Providerlauf bleibt ohne bereitgestellte Zugangsdaten credential-blockiert.

### Wenn es nicht wie erwartet funktioniert
1. **Privater Wert ist sichtbar** — Stoppe den Export, bewahre die Vorschau als lokalen Beleg und melde die konkrete Feldart ohne den Wert. Sende den Bericht nicht.
2. **Support benötigt mehr Kontext** — Erzeuge eine neue synthetische Reproduktion und ergänze sichtbare Schritte, erwartetes und tatsächliches Ergebnis. Teile keine Originalaufnahme.
