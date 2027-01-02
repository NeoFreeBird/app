#pragma once

#include <CoreGraphics/CoreGraphics.h>
#include <math.h>
#include <stdbool.h>

// Use window geometry, not orientation or a device-model name: a conventional
// phone in landscape is still narrow on its short edge; an unfolded Duo isn't.
static inline CGFloat BHTTimelineGutter(CGSize windowSize, CGFloat canvasWidth,
                                        CGFloat scale, bool phone) {
    if (!phone || fmin(windowSize.width, windowSize.height) < 600.0 || canvasWidth < 600.0) {
        return 0.0;
    }
    scale = fmax(scale, 1.0);
    return floor(canvasWidth * 0.07 * scale) / scale;
}
