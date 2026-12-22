# Abhängigkeiten und Rechte Dritter

Die Paketverwaltung bezieht die folgenden Pakete aus den in
[Package.resolved](Package.resolved) festgelegten Revisionen. Dieses Repository
liefert weder die Paketquellen noch fertige Frameworks oder Modelle mit.

| Paket | Verwendung | Hinweise und Lizenztexte |
|---|---|---|
| Argmax OSS 1.1.0, WhisperKit | Lokale Transkription in RecorderAI | Copyright © 2024 argmax, inc. [MIT-Lizenz](https://github.com/argmaxinc/argmax-oss-swift/blob/1e2a163736dfa5a198e637ae44c114e1c6d5cc2d/LICENSE) und [Hinweise des Projekts](https://github.com/argmaxinc/argmax-oss-swift/blob/1e2a163736dfa5a198e637ae44c114e1c6d5cc2d/NOTICES) |
| Swift Argument Parser 1.8.2 | Indirekte Paketabhängigkeit | Apple Inc. und die Swift-Projektmitwirkenden. [Apache 2.0 mit Runtime Library Exception](https://github.com/apple/swift-argument-parser/blob/6a52f3251125d74daf04fcbd5e6f08a75d074382/LICENSE.txt) |
| Sparkle 2.9.5 | Als Paket aufgelöst. Nur die Variante für den Direktvertrieb bindet den Updater ein. | Andy Matuschak und weitere Mitwirkende. [MIT- und weitere Hinweise zu den enthaltenen Komponenten](https://github.com/sparkle-project/Sparkle/blob/79bc9e872948e47877e76f194cb0c8e0412b0b90/LICENSE) |

Die [mitgelieferten Lizenztexte](Sources/DisplayPilot/Resources/ThirdPartyNotices.txt)
enthalten die MIT-Lizenz von Argmax und dessen Hinweise zu swift-transformers
(Copyright 2022 Hugging Face SAS, Apache 2.0). Sie beziehen sich auf die dort
genannten Bestandteile. DisplayPilot selbst steht unter der
[GPL-3.0-or-later](LICENSE).

`sync-server/` und `hub/` beziehen ihre Pakete aus der npm-Registry. Die genauen
Versionen stehen in der jeweiligen `pnpm-lock.yaml`, die Lizenztexte liegen den
Paketen bei.

Zur Laufzeit separat bezogene Modelle und Tokenizer unterliegen den Bedingungen
ihrer jeweiligen Anbieter. Auch für die Apple-Entwicklungswerkzeuge, Systemdienste
und optionale Drittanbieterdienste gelten deren eigene Bedingungen.
