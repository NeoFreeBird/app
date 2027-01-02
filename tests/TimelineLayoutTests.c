#include <assert.h>
#include <stdio.h>
#include "Hooks/Timeline/TimelineLayout.h"

int main(void) {
    // Both unfolded orientations leave symmetric, pixel-aligned gutters.
    CGFloat portrait = BHTTimelineGutter(CGSizeMake(669, 952), 669, 3, true);
    CGFloat landscape = BHTTimelineGutter(CGSizeMake(952, 669), 952, 3, true);
    assert(fabs(portrait - 140.0 / 3.0) < 0.001);
    assert(fabs(landscape - 199.0 / 3.0) < 0.001);
    assert(669 - 2 * portrait > 575 && 669 - 2 * portrait < 576);
    assert(952 - 2 * landscape > 819 && 952 - 2 * landscape < 820);

    // Folding, normal phone landscape and narrow detail columns keep native sizing.
    assert(BHTTimelineGutter(CGSizeMake(430, 932), 430, 3, true) == 0);
    assert(BHTTimelineGutter(CGSizeMake(932, 430), 932, 3, true) == 0);
    assert(BHTTimelineGutter(CGSizeMake(952, 669), 476, 3, true) == 0);
    // iPad already has its own margins, and an unattached window isn't measured yet.
    assert(BHTTimelineGutter(CGSizeMake(744, 1133), 744, 2, false) == 0);
    assert(BHTTimelineGutter(CGSizeZero, 669, 3, true) == 0);
    puts("All timeline layout regression checks passed.");
    return 0;
}
