# Die Glockenboje

Der Export in vierfacher Zeitlupe dauert 26,5 Sekunden. Die Stelle bei 1:49 im Film liegt hier bei 0:16. Die Kamera blickt tief über die Wasserfläche. Sie bewegt sich in einem flachen Bogen, hält den Horizont gerade und taucht mit der Welle unter.

Das [Datenpaket](https://github.com/LoggeL/Breakwater-II/releases/tag/v10.0) liefert die Geometrie, die Bewegungsdaten und die Tonspur. In der [Bauanleitung](ENGINE10.md) steht, wie du unter macOS oder Windows mit `prepare10.py` die Daten einliest und die Programme baust. Auf dem Mac heißt der Python-Befehl meist `python3`.

Nach dem Bauen kannst du im Ordner mit `nahaufnahme.py` die Einstellung exportieren.

```sh
python nahaufnahme.py --test
python nahaufnahme.py --tempo
python nahaufnahme.py
```

Der kurze Test umfasst die 68 Bilder, in denen die Welle die Kamera erreicht. Mit `--tempo` bekommst du 159 Bilder im Tempo des Films. Ohne die Option wird die Szene pro Filmbild viermal zu verschiedenen Zeitpunkten ausgewertet. Daraus entstehen 636 Bilder mit 24 Bildern pro Sekunde. Die Simulation verwendet weiter die Zeitkurve des Films. Damit entspricht die Zeitlupe vier Abtastungen pro Filmbild, die physikalische Zeit in der Szene läuft stellenweise schneller. Der Ton stammt aus der Effektspur und läuft entsprechend langsamer.

`--raster` wählt den Renderer ohne Raytracing. `--ziel MeineFahrt.mp4` setzt einen eigenen Dateinamen. Das Programm legt neben dem Film die Kameradaten, ein Protokoll und die Prüfdaten ab. Nimm bei einem weiteren Export einen freien Namen.

## In der Szene

- `nahaufnahme.py` berechnet die Position und die Optik der Kamera. Die Daten in `lens/bell23.bin` sind die beim Export benutzte Referenz. Die Filmpositionen sind im Kommandozeilenprogramm von 1 an nummeriert. Die Kamera verwendet intern die Bilder 2523 bis einschließlich 2681.
- `heave10.py` beschreibt Auftrieb, Strömung und Rückstellkraft der Verankerung. Der Renderer liest die Bewegungsdaten aus `heave.bin`.
- `sea10.metal` und `scope/water10.cuh` bewahren beim Eintauchen die Entfernung zum ersten undurchsichtigen Körper. Die Bewegung der Wasseroberfläche vor der Linse bestimmt, wie stark das Bild von unter Wasser durchscheint.
- `Whitewater10.h` berechnet auf beiden GPUs dasselbe Volumen mit Schaum, Lichtstreuung und Luftblasen. Die Welle hat ein Höhenfeld. Der Schaum ist ein optisches Modell, keine vollständige Simulation der Luft im Wasser.

Der veröffentlichte Filmschnitt und die App verwenden die weitere Einstellung. Die Sonderkamera und ihre Optik bleiben als eigener Versuch daneben erhalten.


Die Lackschicht sitzt in radiance10.metal und scope/world10.cuh. Ihre Textur bleibt auf der schwingenden Boje verankert. Der Wasserstand am jeweiligen Oberflächenpunkt bestimmt den Glanz der nassen Stellen. Die obere Kante der Welle verdeckt einen Teil des Himmels in der Spiegelung. Die Suche nach der Wasseroberfläche reicht beim flachen Blick über das Wellental bis zur ankommenden Welle.
