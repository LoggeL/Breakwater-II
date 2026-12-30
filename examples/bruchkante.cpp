// Kleiner Test des originalen Kontaktmodells mit einer künstlichen Rumpfplatte.
// Der Rechenkern definiert seine Typen in einem anonymen Namensraum.
#include "../Flottenraum/engineRoom/keelFlare/sweep.cpp"
#include <cstdio>

int main() {
    // Das Dreieck bewegt sich innerhalb eines Zeitschritts von z = 0 nach z = 1.
    const V vorher[] = {{0, 0, 0}, {2, 0, 0}, {0, 2, 0}};
    const V nachher[] = {{0, 0, 1}, {2, 0, 1}, {0, 2, 1}};
    const Face platte[] = {{0, 1, 2}};
    const Seg splitter[] = {
        {{0.5f, 0.5f, 2}, {0.5f, 0.5f, -1}, 0, 1},
        {{1.5f, 1.5f, 2}, {1.5f, 1.5f, -1}, 0, 1},
    };
    float zeit[] = {1, 1};
    int flaeche[] = {-1, -1};
    block(1, platte, vorher, nachher, 2, splitter, zeit, flaeche);

    // Beide Bahnen schneiden die Ebene bei 2 - 3t = t. Nur die erste
    // liegt innerhalb der Platte, denn dort gilt x + y <= 2.
    if (flaeche[0] != 0 || std::abs(zeit[0] - 0.5f) > 1e-5f ||
        flaeche[1] != -1 || zeit[1] != 1) {
        std::fputs("Unerwartetes Ergebnis der Kontaktpruefung.\n", stderr);
        return 1;
    }
    std::printf("Splitter 1 trifft die Platte bei t = %.3f.\n", zeit[0]);
    std::puts("Splitter 2 fliegt an der Kante vorbei.");
    return 0;
}
