# Breakwater II

[![Die Breakwater kurz vor dem Aufschlag auf dem Meer](docs/aufschlag.jpg)](https://youtu.be/meL1PiRiRJI)

**[Regiefassung auf YouTube ansehen](https://youtu.be/meL1PiRiRJI)** · 2:43 min · 3.907 Bilder bei 24 fps · [Interaktive Szene herunterladen](https://github.com/LoggeL/Breakwater-II/releases/tag/v10.0)

Bei [0:28](https://youtu.be/meL1PiRiRJI?t=28) schlägt eine Granate in die Korvette ein. Ein paar Sekunden später fliegen drei Jäger durch die Lücke zwischen Bug und Heck. Wie entscheidet sich, welcher Splitter an der Bruchkante hängen bleibt und welcher durch die Öffnung fliegt?

## Was der Rechner macht

Für die Szene werden die Bahnen der Schiffe, die Verformungen und viele Trümmerbewegungen vorab berechnet. Dabei bewegt sich die Bruchkante selbst. Der [C++-Code für die Korvette](Flottenraum/engineRoom/keelFlare/sweep.cpp) prüft deshalb, wo sich ein Splitter und ein bewegtes Dreieck **zwischen** zwei Zeitschritten treffen. So lassen sich auch Kontakte erfassen, die auf keinem der beiden Einzelbilder zu sehen sind.

Alle Filmbilder entstehen direkt aus der 3D-Szene. Die Regiefassung auf YouTube wurde mit Blender Cycles gerendert. Ein generatives Videomodell kam danach nicht zum Einsatz. Die Musik ist *Iron Undertow* aus Lyria 4.

Der **Flottenraum** ist die interaktive Fassung. Er verwendet die vorberechneten Bewegungsdaten und berechnet Licht, Rauch, Gischt und Bewegungsunschärfe für den aktuellen Blickwinkel auf der GPU. Die Schnittzeiten stimmen mit dem Film überein. Die Kamera kann dabei woanders stehen.

| [Regiefassung bei 1:12](https://youtu.be/meL1PiRiRJI?t=72) · Blender Cycles | Gleicher Zeitpunkt im Flottenraum · Metal |
| --- | --- |
| ![Treffer von oben auf das Seitengeschütz](docs/cycles.jpg) | ![Treffer aus der Perspektive des Decks](docs/metal.jpg) |

## Einen Kontakt in C++ nachrechnen

Für diesen Versuch reichen ein C++17-Compiler und das Repo. [Das Beispiel](examples/bruchkante.cpp) ruft den originalen Rechenkern mit einem einfachen Testdreieck auf. Die Platte bewegt sich nach oben, zwei Splitter fliegen nach unten.

```sh
c++ -std=c++17 -O2 examples/bruchkante.cpp -o bruchkante
./bruchkante
```

Beide Splitter erreichen die Ebene der Platte genau nach der Hälfte des Schritts. Der erste trifft das Dreieck bei `t = 0.500`. Der zweite fliegt knapp an der Kante vorbei. Ändere bei ihm die beiden x-Koordinaten von 1,5 auf 0,25 und der Test meldet den zweiten Treffer als Abweichung.

## Durch die Szene fliegen

1. Lade [Flottenraum-Windows.zip](https://github.com/LoggeL/Breakwater-II/releases/download/v10.0/Flottenraum-Windows.zip) herunter und entpacke es außerhalb des Repos. Das Paket enthält die Szenendaten für beide Plattformen und die ausführbare Windows-Version.
2. **Windows mit NVIDIA** öffnet die Szene über `Flottenraum.exe`. **Auf dem Mac mit Apple Silicon** wechselst du im Repo nach `Flottenraum` und baust die App mit den Daten des entpackten Pakets. Du brauchst Python ab 3.11 und die Xcode Command Line Tools.

   ```sh
   cd Flottenraum
   python3 prepare10.py "/Pfad/zum/entpackten/Flottenraum"
   ./metal_build/Flottenraum --home .
   ```

3. Mit **S** siehst du den Filmschnitt. **U** folgt einem abgerissenen Geschützrohr, **Q** einem weiteren Trümmerteil. Mit **X** wählst du aus 19 Kameras. Die Pfeiltasten gehen jeweils ein Bild vor oder zurück.

Für eine Sekunde des Geschützturmtreffers genügen nach dem Bau diese 24 Bilder. Der Export braucht FFmpeg mit libx264 und ffprobe. Führe den Befehl im Quellordner `Flottenraum` aus.

```sh
python3 film10_gpu.py S:1721-1744 --width 960 --aa 3 --rt 0 --audio silent --output Treffer.mp4
```

## Szenen im Code

| Stelle im Film | Wo du im Quellcode anfangen kannst |
| --- | --- |
| [0:28 · Die Korvette bricht auf](https://youtu.be/meL1PiRiRJI?t=28) | [Bewegte Dreiecke und Splitter](Flottenraum/engineRoom/keelFlare/sweep.cpp) und [Spuren während der Belichtung](Flottenraum/Shards10.hpp) |
| [0:37 · Das Geschütz der Anvil](https://youtu.be/meL1PiRiRJI?t=37) | [Kontakt mit der Reling](Flottenraum/engineRoom/keelBlack/rail.cpp) und [Biegung](Flottenraum/engineRoom/keelBlack/beam.cpp) |
| [0:40 · Im Hangar](https://youtu.be/meL1PiRiRJI?t=40) | [Druckausbreitung](Flottenraum/engineRoom/pulseDeck/acoustic.hpp) und [Staubtransport](Flottenraum/engineRoom/pulseDeck/transport.hpp) |
| [1:45 · Die Welle erreicht die Boje](https://youtu.be/meL1PiRiRJI?t=105) | [Auftrieb](Flottenraum/heave10.py), [Schaum und Luftblasen](Flottenraum/Whitewater10.h) und [eine zweite Kamerafahrt](Flottenraum/SONDERKAMERA.md) |

Die [Bauanleitung](Flottenraum/ENGINE10.md) beschreibt Metal, CUDA, OptiX, den Ton und den Export. Die [Schnittliste](Flottenraum/meshtest/angles/list.json) enthält die Einstellungen mit nullbasierten Bildnummern. Der Export beginnt bei Bild 1.

Dieses Repo enthält den interaktiven Renderer, seine Shader und ausgewählte Simulationsprogramme. Die großen Szenendaten liegen im Release. Für den vollständigen Blender-Produktionsablauf wären zusätzlich die Rohmodelle, Simulationscaches und Schnittdateien nötig.
