# Breakwater II · Flottenraum

Der Flottenraum spielt das Gefecht in einem gemeinsamen Koordinatensystem ab. Der Desktop-Player baut das Bild bei jedem Zeitschritt neu auf. Die interaktive Fassung und der Export benutzen denselben Renderer. Die Flugbahnen und die größeren Verformungen liegen als vorberechnete Daten vor. Licht, Wasseroberfläche, Rauch, Gischt, Brechung und Bewegungsunschärfe entstehen beim Zeichnen. Eine Änderung am Blickpunkt wirkt sofort. Für eine andere Flugbahn oder einen neuen Treffer müssten die beteiligten Simulationsdaten neu berechnet werden.

## Bauen

Öffne ein Terminal im Ordner `Flottenraum` dieses Repos. Entpacke die [Szenendaten](https://github.com/LoggeL/Breakwater-II/releases/tag/v10.0) außerhalb des Quellordners. Das Windows-Paket liefert auch die Daten für macOS. Du brauchst Python ab 3.11. Für die MP4-Ausgabe gehören ffmpeg mit libx264 und ffprobe in den Suchpfad. Die Umgebungsvariablen FFMPEG und FFPROBE akzeptieren auch vollständige Programmpfade.

Wähle als Datenquelle die fertige Flottenraum.app oder den Ordner Flottenraum aus dem entpackten Windows-Paket. Beide enthalten dieselben Szenendaten. prepare10.py prüft deren SHA-256-Werte und legt lokale Kopien an. Rechne mit rund 2,6 GB. Mit --only-data entfällt der Bau der Programme. Eine erneute Übersetzung mit bereits kopierten Daten braucht kein Pfadargument. Die Originalprogramme werden weder geöffnet noch geändert.

### Mac mit Apple Silicon

Getestet auf dem M5 Pro. Benötigt werden clang++, das macOS-SDK und die Apple-Kommandozeilenwerkzeuge. Das Ziel ist arm64 ab macOS 14. Raytracing benötigt Hardwareunterstützung.

```sh
python3 prepare10.py "/Pfad/zu/Flottenraum.app"
./metal_build/Flottenraum --home .
```

Der zweite Befehl startet die Oberfläche. Das Kommandozeilenprogramm heißt metal_build/BW10. Es lädt die Metal-Quellen beim Start aus dem Projektordner.

### Windows mit NVIDIA

Die mitgelieferten cmd-Dateien verwenden MSVC 2019 Build Tools x64, das Windows-SDK, CUDA 12.4 und OptiX 7.4.0. Das Ziel sm_86 passt zur RTX 3090 Ti. Prüfe bei einer anderen Installation die Pfade in compile.cmd, compile_rt.cmd und launcher10.cmd. Mit BW_OPTIX lässt sich der Ordner mit optix.h festlegen. Es sind keine SDKs oder Treiber im Archiv.

```powershell
python prepare10.py "D:\Filme\Flottenraum"
.\build\Flottenraum.exe
```

Die RTX-Version braucht build\Walk.ptx neben build\BreakwaterRTX.exe. Für CUDA ohne Raytracing reichen die folgenden Befehle.

```powershell
python prepare10.py "D:\Filme\Flottenraum" --only-data
.\compile.cmd
.\build\Flottenraum.exe --raster
```

## Aufnahmen selbst rendern

Alle folgenden Befehle laufen im entpackten Quellordner. Auf Windows kannst du python3 durch python ersetzen. Die Auswahl ist inklusive und beginnt im Export bei Bild 1. Die interne Zeit und die Bilder im Zeitcode beginnen bei 0. Die Ausgabe läuft mit 24 Bildern pro Sekunde.

```sh
python3 film10_gpu.py U:947-977 --width 960 --aa 3 --rt 0 --audio foley --output Kontakt.mp4
python3 film10_gpu.py U --width 1920 --aa 12 --steps 36 --shadow 4096 --rt 4 --audio foley --crf 13 --preset slow --output Geschuetz.mp4
python3 film10_gpu.py S --width 1920 --aa 12 --steps 36 --shadow 4096 --rt 4 --audio sound --crf 13 --preset slow --output Film.mp4
python3 film10_gpu.py S:654-759,S:887-960,S:1074-1283,S:1721-1795 --lens lens/fourRD.bin --cycles-rd --width 1920 --aa 12 --steps 36 --shadow 4096 --rt 4 --audio foley --output Treffer.mp4
```

- S ist der durchgehende Filmschnitt. A und B führen durch die komplette Szene. Q folgt einem Trümmerteil. U bleibt am Geschütz des schwarzen Schiffs. Nach dem Datenimport stehen die Zeitbereiche in `dailies/show.json`.
- sound wählt die Filmmischung. foley liefert Geräusche ohne Musik. Für U spielt dann die eigene Außenaufnahme. silent erzeugt ein stummes Video.
- --overcrank 3 nimmt drei Belichtungen pro Filmzeitschritt auf und verlangsamt den Ton passend. --aa bestimmt die Abtastungen innerhalb einer Belichtung.
- --rt 4 verwendet Instanzen und aktualisiert deformierte Teilnetze. --rt 0 berechnet die Raster- und Volumeneffekte ohne Hardware-Raytracing.
- Die Linse fourRD ist für die vier Vergleichsausschnitte gebaut. Die Einstellungen teilen Blickrichtung und Zeittakt mit den entsprechenden Blender-Aufnahmen. Wo die zusammenhängende Welt andere Fahrzeuge in den Blick bringt, bleiben diese sichtbar. In der Vergleichsfassung mit --cycles-rd folgt der Schuss auf den schwarzen Turm der gemessenen Bahn im Blender-Bild. Im durchgehenden Schnitt fliegt das Geschoss aus der Mündung des anderen Schiffs in derselben Welt. Die unterschiedlichen Blickwinkel zeigen den Kontakt mit der Reling aus verschiedenen Richtungen.

## Wasserlinie und Trümmer

Die Aufnahmen bei der roten Boje liegen im Filmschnitt S. Das Bildpaar 2619 und 2620 der nullbasierten Filmzeit entspricht bei der Ausgabe den Bildern 2620 und 2621. Folgender Ausschnitt enthält den gesamten Übergang.

```sh
python3 film10_gpu.py S:2524-2667 --audio foley --width 1920 --aa 12 --steps 36 --shadow 4096 --rt 4 --output Boje.mp4
```

heave10.py berechnet die Lage beider Bojen mit neun Auftriebspunkten bei 120 Hz. Die mitgelieferten Spuren sind bereits vollständig. Für einen eigenen Versuch braucht das Skript NumPy. Es schreibt meshtest/tracks/heave.bin und heave.json. Metal und CUDA übernehmen dieselbe Lage auch für die Wellen direkt am Schwimmkörper. Der letzte Schritt der Schnittpunktsuche endet an der sichtbaren Dreiecksfläche. So gelangt kein Stück der Wasserfläche hinter der Boje vor den roten Rumpf.

Die Geschützperspektive U bleibt bei den Geschützrohren des schwarzen Schiffs. Die Gebiete am Deck und die Nachläufe der Trümmer stecken in meshtest/xpbd und meshtest/scrap. Die Flugbahnen sind weltfest und laufen bei einem Kamerawechsel weiter. Die zugehörigen Wasserkontakte stehen in tidetest/secondary10.f32. Für den Vergleich mit und ohne Sichtbarkeitsprüfung akzeptiert die Windows-Fassung von film10_gpu.py die Schalter --cull 1 und --cull 0. Die Prüfung ist unter Windows im Normalbetrieb eingeschaltet.

## Im Code

- native10.mm und Viewer10.mm starten die Metal-Fassung. Metal10.hpp bindet die Daten und die einzelnen Shader ein. renderer10.cu und viewer10.cpp bilden das Gegenstück unter Windows. Flottenraum.cpp ist der Windows-Starter.
- trace10 enthält die Strukturen für bewegte Geometrie, die Lichtpfade und die Backend-Anbindung. Die Druckfront liest Pulse10.h. Whitewater10.h verbindet die Wasserlinie mit der Unterwasseransicht. Die CUDA-Varianten der Szenenfunktionen stehen in scope.
- prepare10.py, film10_gpu.py und die Player benötigen zur Wiedergabe keine Blender-Installation. Die optionalen Werkzeuge für Bildprüfung und Vorschaustreifen verwenden NumPy und OpenCV. story10.py aktualisiert die Vorschauen auf dem Mac.
- engineRoom enthält ausgewählte C++-Quellen der Simulationsvorbereitung. Unter keelBlack liegen die Kontaktberechnung mit Bullet 3.25, die elastische Biegung und die Abstandsprüfungen. heaving enthält die Knickgelenke. pulseDeck behandelt Druckausbreitung und Staub im Hangar. keelFlare prüft die Flugbahnen der glühenden Partikel gegen die bewegte Bruchkante der Korvette. Nach Änderungen an den Feuerquellen in Trailing10.inl oder Cast10.inl erzeugt python3 stageevents10.py den zugehörigen CUDA-Header. reflect prüft die Flächenlichter numerisch. Diese Rechenkerne dokumentieren die Herstellung der vorliegenden Daten. Rohmodelle, Simulationscaches, externe Bibliotheken und der komplette Blender-Produktionsbaum gehören zum laufenden Filmprojekt und sind hier ausgelassen.

Die Szene nutzt für den Hangar ein gedämpftes akustisches Feld. Die großen Wellen, die Belastung des Rumpfs und die Gischt werden aus vorberechneten Feldern und Kontaktpunkten rekonstruiert. Das ist eine für diesen Film entworfene Näherung. Die Programme berechnen beim Abspielen keine neue gekoppelte Strömungs- und Festkörperlösung.


- In Pulse10.h berechnet stackLight10 auf beiden GPUs den Schatten der Rauchfahnen auf dem Deck. Vier überlappende Volumen folgen der bewegten Quelle und der Krümmung der Fahne. Die Integration in Sonnenrichtung und ein breiterer Anteil für das Himmelslicht nähern die Abschattung im Nahbereich an. Selbstleuchtende Stellen bleiben hell. In action10.metal und scope/action10.cuh steuern Temperatur und Alter das Nachglühen der geborstenen Ringe und den Farbwechsel im Rauch.


## Die Glockenboje

Die Bewegung an der Wasserlinie lässt sich mit der Kamera S prüfen. Bild 2620 und Bild 2621 entsprechen den Zeitcodes 01:49:03 und 01:49:04. Die Nummern im Exportbefehl beginnen bei 1. Für einen direkten Vergleich der beiden Bilder genügt ein kurzer Export.

```sh
python3 film10_gpu.py S:2609-2632 --audio foley --width 1920 --aa 12 --steps 36 --shadow 4096 --rt 4 --output Wasserlinie.mp4
```

Die nasse Lackschicht steht in radiance10.metal und scope/world10.cuh. Die Abnutzung bewegt sich mit dem Modell. Die Welle verdeckt bei der Spiegelung auf der Wasseroberfläche den unteren Teil des Himmels. Die Suche nach der Wasseroberfläche reicht beim flachen Blick über das Wellental bis zur ankommenden Welle. Beim Eintauchen bleibt die Entfernung zum nächsten undurchsichtigen Körper erhalten. Whitewater10.h integriert die Luftblasen und den Schaum bis zu diesem Körper.

Die [seitliche Kamerafahrt an der Boje](SONDERKAMERA.md) lässt sich mit `nahaufnahme.py` in vierfacher Zeitlupe rendern. Die Referenzdaten stehen in `lens/bell23.bin`.


## Beim ersten Bild auf dem Mac

Beim ersten Start richtet Metal die Shader und die GPU-Pipelines ein. Auf einem stark ausgelasteten Rechner kann das eine Weile dauern. Bis das Bild bereit ist, zeigt die App ein Vorschaubild. Innerhalb derselben Sitzung verwendet sie die geladenen Shader und Pipelines beim Wechsel zwischen Kameraansichten und Auflösungen erneut. Die Raytracing-Ansicht braucht beim ersten Wechsel einen eigenen Satz. Die App prüft den vollständigen Shadertext, bevor sie eine bereits geladene Bibliothek verwendet.

Für die Diagnose protokolliert `BW10_LIBRARY_LOG=1` die Übersetzung und die Wiederverwendung einer Bibliothek. Mit `--proof` erzeugt das Programm stumm Testbilder aller 19 Kameras. Ein gewöhnlicher Programmstart braucht diese Option nicht.

