// The ink TabBarInk.h picks, over every color: 3.7:1 or more on the bar and in the darker bubble of the open tab, black on
// white, white on black, and white on the row's red, where a rule that looks at the bar alone picks black (3.7:1 there
// and 3.1:1 at its worst). Then the artists' line, 82% white, on the mini player's darker color: 4.5:1 or more. Exits 1 when
// one is under.
#include <stdio.h>
#include "TabBarInk.h"

static double artistsLine(long rgb) {
    long under = SGRDarkEnough(rgb), text = 0;
    for (int shift = 0; shift <= 16; shift += 8) text |= (long)(0.82 * 255 + 0.18 * (under >> shift & 0xFF)) << shift;
    return (SGRLuminance(text) + 0.05) / (SGRLuminance(under) + 0.05);
}

int main(void) {
    double worst = 21, line = 21;
    long at = 0, lineAt = 0;
    for (long rgb = 0; rgb <= 0xFFFFFF; rgb++) {
        double bar = SGRLuminance(rgb), bubble = 0.6 * bar;
        double contrast = SGRBlackReadsBetter(rgb) ? (bubble + 0.05) / 0.05 : 1.05 / (bar + 0.05);
        if (contrast < worst) { worst = contrast; at = rgb; }
        if (SGRBlackReadsBetter(rgb)) continue;
        double small = artistsLine(rgb);
        if (small < line) { line = small; lineAt = rgb; }
    }
    int ends = SGRBlackReadsBetter(0xFFFFFF) && !SGRBlackReadsBetter(0) && !SGRBlackReadsBetter(0xFA2D48);
    printf("lowest contrast %.2f:1, on #%06lX; black on white, white on black and on red: %s\n", worst, at, ends ? "yes" : "NO");
    printf("the artists' line: %.2f:1 at the lowest, on #%06lX\n", line, lineAt);
    return worst >= 3.7 && line >= 4.5 && ends ? 0 : 1;
}
