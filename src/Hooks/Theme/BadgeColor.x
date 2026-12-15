#import "../HookHelpers.h"

// Keeps the verified badge in X's own blue when a custom theme color is active.
//
// The badge is a pre-rendered image (TFNBadgesImageView, rendering mode
// original), not a tinted template, and the theme swaps X's accent blue inside
// it. Pixels that carry the custom color are therefore mapped back to the blue.

@interface TFNBadgesImageView : UIImageView
@end

// The blue of X's verification badge.
static const CGFloat kBadgeBlue[3] = {29.0 / 255.0, 155.0 / 255.0, 240.0 / 255.0};

static BOOL BHTBadgeCustomColor(CGFloat out[3]) {
    NSUserDefaults* defaults = NSUserDefaults.standardUserDefaults;
    if ([defaults integerForKey:@"bh_color_theme_selectedColor"] != -1) {
        return NO;
    }
    NSArray* components = [defaults arrayForKey:@"bh_color_theme_customColor"];
    if (components.count != 4) {
        return NO;
    }
    for (NSInteger i = 0; i < 3; i++) {
        out[i] = [components[i] doubleValue];
    }
    return YES;
}

static UIImage* BHTBadgeWithNativeBlue(UIImage* image) {
    if (!image || !image.CGImage || image.renderingMode == UIImageRenderingModeAlwaysTemplate ||
        ![BHTSettings boolForKey:@"keep_blue_verified"]) {
        return image;
    }
    CGFloat custom[3];
    if (!BHTBadgeCustomColor(custom)) {
        return image;
    }

    // Pixels are mixes of the custom color and white (the checkmark), so each
    // one is placed on the line white -> custom color and moved to white -> blue.
    CGFloat direction[3] = {custom[0] - 1.0, custom[1] - 1.0, custom[2] - 1.0};
    CGFloat lengthSquared = direction[0] * direction[0] + direction[1] * direction[1] +
                            direction[2] * direction[2];
    if (lengthSquared < 0.04) {
        return image; // custom color is (nearly) white, nothing to tell apart
    }

    CGImageRef source = image.CGImage;
    size_t width = CGImageGetWidth(source);
    size_t height = CGImageGetHeight(source);
    if (width == 0 || height == 0 || width > 256 || height > 256) {
        return image;
    }

    CGColorSpaceRef colorSpace = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef context = CGBitmapContextCreate(NULL, width, height, 8, width * 4, colorSpace,
                                                 kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(colorSpace);
    if (!context) {
        return image;
    }
    CGContextDrawImage(context, CGRectMake(0, 0, width, height), source);

    uint8_t* data = CGBitmapContextGetData(context);
    BOOL changed = NO;
    for (size_t i = 0; i < width * height; i++) {
        uint8_t* pixel = data + i * 4;
        CGFloat alpha = pixel[3] / 255.0;
        if (pixel[3] == 0) {
            continue;
        }
        CGFloat color[3] = {pixel[0] / 255.0 / alpha, pixel[1] / 255.0 / alpha,
                            pixel[2] / 255.0 / alpha};
        CGFloat t = ((color[0] - 1.0) * direction[0] + (color[1] - 1.0) * direction[1] +
                     (color[2] - 1.0) * direction[2]) /
                    lengthSquared;
        if (t < 0.05 || t > 1.1) {
            continue;
        }
        CGFloat residual = 0.0;
        for (int c = 0; c < 3; c++) {
            CGFloat difference = color[c] - (1.0 + t * direction[c]);
            residual += difference * difference;
        }
        // Edge pixels are noisier because of premultiplied rounding.
        CGFloat tolerance = pixel[3] < 64 ? 0.15 : 0.07;
        if (sqrt(residual) > tolerance) {
            continue;
        }
        for (int c = 0; c < 3; c++) {
            CGFloat value = 1.0 + t * (kBadgeBlue[c] - 1.0);
            pixel[c] = (uint8_t)lround(MAX(0.0, MIN(1.0, value)) * alpha * 255.0);
        }
        changed = YES;
    }

    UIImage* result = image;
    if (changed) {
        CGImageRef recolored = CGBitmapContextCreateImage(context);
        if (recolored) {
            result = [[UIImage imageWithCGImage:recolored
                                          scale:image.scale
                                    orientation:image.imageOrientation]
                imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
            CGImageRelease(recolored);
        }
    }
    CGContextRelease(context);
    return result;
}

%hook TFNBadgesImageView

- (void)setImage:(UIImage*)image {
    UIImage* badge = BHTBadgeWithNativeBlue(image);
    %orig(badge);
}

%end
