/* decks4all -- test helper (GPL-3.0-or-later, see LICENSE) */
/* Writes a test tone for the jog tests: a sine, stereo, 16-bit WAV. A sine has no
 * sharp edges, so any jump in what the deck plays shows up as a click in the test.
 *   cc -o build/tone test/tone.c -lm && build/tone build/test_tone.wav [seconds] [hz]  */
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#ifndef M_PI
#define M_PI 3.14159265358979323846
#endif

static void le(FILE *f, uint32_t v, int n) { for (int i = 0; i < n; i++) fputc((v >> (8 * i)) & 255, f); }

int main(int argc, char **argv) {
    if (argc < 2) { fprintf(stderr, "usage: tone out.wav [seconds] [hz]\n"); return 2; }
    const int rate = 44100;
    double secs = argc > 2 ? atof(argv[2]) : 30, hz = argc > 3 ? atof(argv[3]) : 110;
    uint32_t frames = (uint32_t)(secs * rate), data = frames * 4;
    FILE *f = fopen(argv[1], "wb");
    if (!f) { perror(argv[1]); return 1; }
    fputs("RIFF", f); le(f, 36 + data, 4); fputs("WAVEfmt ", f); le(f, 16, 4); le(f, 1, 2); le(f, 2, 2);
    le(f, rate, 4); le(f, rate * 4, 4); le(f, 4, 2); le(f, 16, 2); fputs("data", f); le(f, data, 4);
    for (uint32_t i = 0; i < frames; i++) {
        int16_t s = (int16_t)lrint(0.25 * 32767 * sin(2 * M_PI * hz * i / rate));   /* -12 dBFS */
        le(f, (uint16_t)s, 2); le(f, (uint16_t)s, 2);
    }
    return fclose(f) ? 1 : 0;
}
