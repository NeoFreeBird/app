#import "BHTDimPalette.h"
#import "../HookHelpers.h"
#import "../ImmersivePlayer/ImmersivePlayer.h"
#import "LiquidGlass.h"

BOOL BHTDimPaletteHasRendered(void) {
    return BHTDimPaletteDidRender;
}

static void BHTDimPaletteMarkRendered(void) {
    BHTDimPaletteDidRender = YES;
}

id<TAEColorPalette> BHTDimPaletteForRealPalette(id<TAEColorPalette> realPalette) {
    BHTDimPaletteMarkRendered();
    BHTDimPaletteProxy* proxy = objc_getAssociatedObject(realPalette, &BHTDimPaletteProxyKey);
    if (!proxy) {
        proxy = [BHTDimPaletteProxy proxyWithPalette:realPalette];
        objc_setAssociatedObject(realPalette, &BHTDimPaletteProxyKey, proxy,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return (id<TAEColorPalette>)proxy;
}

BOOL BHTDimThemeEnabled(void) {
    return [BHTSettings boolForKey:@"enable_dim_theme"];
}

UIColor* BHTDimBackgroundColor(void) {
    return BHTColorWithRGB(kBHTDimBackgroundRGB);
}
UIColor* BHTDimElevatedBackgroundColor(void) {
    return BHTColorWithRGB(kBHTDimElevatedBackgroundRGB);
}
UIColor* BHTDimHighlightBackgroundColor(void) {
    return BHTColorWithRGB(kBHTDimHighlightBackgroundRGB);
}

static BOOL BHTColorMatchesRGB(CGFloat red, CGFloat green, CGFloat blue, uint32_t rgb) {
    return fabs(red - ((rgb >> 16) & 0xFF) / 255.0) < 0.002 &&
           fabs(green - ((rgb >> 8) & 0xFF) / 255.0) < 0.002 &&
           fabs(blue - (rgb & 0xFF) / 255.0) < 0.002;
}

BHTDimShadeKind BHTDimShadeOfColor(UIColor* color) {
    CGFloat red = 0, green = 0, blue = 0, alpha = 0;
    if (![color getRed:&red green:&green blue:&blue alpha:&alpha] || alpha < 0.99) {
        return BHTDimShadeNone;
    }
    if (BHTColorMatchesRGB(red, green, blue, kBHTDimBackgroundRGB)) return BHTDimShadeBackground;
    if (BHTColorMatchesRGB(red, green, blue, kBHTDimElevatedBackgroundRGB)) return BHTDimShadeElevated;
    if (BHTColorMatchesRGB(red, green, blue, kBHTDimHighlightBackgroundRGB)) return BHTDimShadeHighlight;
    return BHTDimShadeNone;
}
UIColor* BHTDimSearchPillColor(void) {
    return BHTColorWithRGB(0x29333F);
}

static UIColor* BHTCurrentAccentColor(id<TAEColorPalette> palette) {
    NSUserDefaults* defaults = [NSUserDefaults standardUserDefaults];
    NSArray<NSNumber*>* custom = [defaults arrayForKey:@"bh_color_theme_customColor"];
    if ([defaults integerForKey:@"bh_color_theme_selectedColor"] == -1 && custom.count == 4) {
        return [UIColor colorWithRed:custom[0].doubleValue
                               green:custom[1].doubleValue
                                blue:custom[2].doubleValue
                               alpha:custom[3].doubleValue];
    }
    NSInteger option = 0; // Twitter's default blue option.

    if ([defaults objectForKey:@"bh_color_theme_selectedColor"]) {
        option = [defaults integerForKey:@"bh_color_theme_selectedColor"];
    } else if ([defaults objectForKey:@"T1ColorSettingsPrimaryColorOptionKey"]) {
        option = [defaults integerForKey:@"T1ColorSettingsPrimaryColorOptionKey"];
    }

    return [palette primaryColorForOption:option] ?: [UIColor systemBlueColor];
}

UIColor* _Nullable BHTDimReplacementForResolvedColor(UIColor* resolved) {
    if (BHTGlassButtonUsesNativeColors()) return nil;
    CGFloat red = 0, green = 0, blue = 0, alpha = 0;
    if (![resolved getRed:&red green:&green blue:&blue alpha:&alpha]) {
        return nil;
    }
    if (alpha < 0.99) {
        return nil;
    }

    CGFloat maxComponent = MAX(red, MAX(green, blue));
    CGFloat minComponent = MIN(red, MIN(green, blue));
    if (maxComponent - minComponent > 0.04) {
        return nil;
    }
    if (maxComponent > 0.22) {
        return nil;
    }

    if (maxComponent < 0.05) {
        return BHTDimBackgroundColor();
    }
    if (maxComponent < 0.14) {
        return BHTDimElevatedBackgroundColor();
    }
    return BHTDimHighlightBackgroundColor();
}

// Keeps white elements white
BOOL BHTColorIsCloseToWhite(UIColor* color) {
    if (!color) {
        return NO;
    }

    CGFloat red = 0, green = 0, blue = 0, alpha = 0;
    if (![color getRed:&red green:&green blue:&blue alpha:&alpha]) {
        CGFloat white = 0;
        if (![color getWhite:&white alpha:&alpha]) {
            return NO;
        }
        red = green = blue = white;
    }
    if (alpha < 0.99) {
        return NO;
    }

    CGFloat minComponent = MIN(red, MIN(green, blue));
    return minComponent > 0.9;
}

@interface UIColor (BHTDimDynamicColorIdentifier)
- (id)tfn_dynamicColorIdentifier;
+ (UIColor*)tfn_colorWithRed:(CGFloat)red
                       green:(CGFloat)green
                        blue:(CGFloat)blue
                       alpha:(CGFloat)alpha
      dynamicColorIdentifier:(id)identifier;
@end

UIColor* BHTDimColorPreservingIdentifier(UIColor* dim, UIColor* source) {
    if (![source respondsToSelector:@selector(tfn_dynamicColorIdentifier)] ||
        ![UIColor respondsToSelector:@selector(tfn_colorWithRed:green:blue:alpha:dynamicColorIdentifier:)]) {
        return dim;
    }

    id identifier = [source tfn_dynamicColorIdentifier];
    CGFloat red = 0, green = 0, blue = 0, alpha = 0;
    if (!identifier || ![dim getRed:&red green:&green blue:&blue alpha:&alpha]) {
        return dim;
    }
    UIColor* tagged = [UIColor tfn_colorWithRed:red
                                          green:green
                                           blue:blue
                                          alpha:alpha
                         dynamicColorIdentifier:identifier];
    return tagged ?: dim;
}

static UIColor* BHTDimShade(UIColor* real, UIColor* dim) {
    return BHTColorIsCloseToWhite(real) ? real : BHTDimColorPreservingIdentifier(dim, real);
}

@interface BHTDimPaletteProxy ()
@property (nonatomic, strong) id realPalette;
@end

@implementation BHTDimPaletteProxy

+ (instancetype)proxyWithPalette:(id)palette {
    BHTDimPaletteProxy* proxy = [BHTDimPaletteProxy alloc];
    proxy.realPalette = palette;
    return proxy;
}

#pragma mark - Forwarding

- (id)forwardingTargetForSelector:(SEL)selector {
    return self.realPalette;
}

- (BOOL)respondsToSelector:(SEL)selector {
    return [super respondsToSelector:selector] || [self.realPalette respondsToSelector:selector];
}

- (BOOL)conformsToProtocol:(Protocol*)protocol {
    return [self.realPalette conformsToProtocol:protocol];
}

- (BOOL)isKindOfClass:(Class)aClass {
    return [self.realPalette isKindOfClass:aClass];
}

- (BOOL)isMemberOfClass:(Class)aClass {
    return [self.realPalette isMemberOfClass:aClass];
}

- (Class)class {
    return [self.realPalette class];
}

- (NSMethodSignature*)methodSignatureForSelector:(SEL)selector {
    return [self.realPalette methodSignatureForSelector:selector];
}

- (void)forwardInvocation:(NSInvocation*)invocation {
    [invocation invokeWithTarget:self.realPalette];
}

#pragma mark - Identifier lookups

- (UIColor*)dynamicColorWithIdentifier:(id)identifier {
    if ([identifier isKindOfClass:NSString.class]) {
        SEL getter = NSSelectorFromString(identifier);
        if (getter && getter != _cmd && class_getInstanceMethod(object_getClass(self), getter) &&
            !class_getInstanceMethod(NSProxy.class, getter) &&
            [self.realPalette respondsToSelector:getter]) {
            return ((UIColor * (*)(id, SEL)) objc_msgSend)(self, getter);
        }
    }
    if (![self.realPalette respondsToSelector:_cmd]) {
        return nil;
    }
    UIColor* real = ((UIColor * (*)(id, SEL, id)) objc_msgSend)(self.realPalette, _cmd, identifier);
    UIColor* replacement = real ? BHTDimReplacementForResolvedColor(real) : nil;
    return replacement ? BHTDimColorPreservingIdentifier(replacement, real) : real;
}

#pragma mark - Overridden background family

- (UIColor*)backgroundColor {
    UIColor* real = [(id<TAEColorPalette>)self.realPalette backgroundColor];
    return BHTDimShade(real, BHTDimBackgroundColor());
}
- (UIColor*)backgroundPrimary {
    UIColor* real = [self.realPalette backgroundPrimary];
    return BHTDimShade(real, BHTDimBackgroundColor());
}
- (UIColor*)darkBackgroundColor {
    UIColor* real = [self.realPalette darkBackgroundColor];
    return BHTDimShade(real, BHTDimBackgroundColor());
}
- (UIColor*)cardHeaderBackgroundColor {
    UIColor* real = [self.realPalette cardHeaderBackgroundColor];
    return BHTDimShade(real, BHTDimBackgroundColor());
}
- (UIColor*)modalSheetBackgroundColor {
    UIColor* real = [self.realPalette modalSheetBackgroundColor];
    return BHTDimShade(real, BHTDimBackgroundColor());
}
- (UIColor*)messagingBackgroundColor {
    UIColor* real = [self.realPalette messagingBackgroundColor];
    return BHTDimShade(real, BHTDimBackgroundColor());
}

- (UIColor*)secondaryBackgroundColor {
    UIColor* real = [self.realPalette secondaryBackgroundColor];
    return BHTDimShade(real, BHTDimElevatedBackgroundColor());
}
- (UIColor*)faintBackgroundColor {
    UIColor* real = [self.realPalette faintBackgroundColor];
    return BHTDimShade(real, BHTDimElevatedBackgroundColor());
}
- (UIColor*)itemDarkBackgroundColor {
    UIColor* real = [self.realPalette itemDarkBackgroundColor];
    return BHTDimShade(real, BHTDimElevatedBackgroundColor());
}
- (UIColor*)elevatedBackgroundColor {
    UIColor* real = [self.realPalette elevatedBackgroundColor];
    return BHTDimShade(real, BHTDimElevatedBackgroundColor());
}
- (UIColor*)toastsBackgroundColor {
    UIColor* real = [self.realPalette toastsBackgroundColor];
    return BHTDimShade(real, BHTDimElevatedBackgroundColor());
}
- (UIColor*)tileBackgroundColor {
    UIColor* real = [self.realPalette tileBackgroundColor];
    return BHTDimShade(real, BHTDimElevatedBackgroundColor());
}
- (UIColor*)cardDetailsBackgroundColor {
    UIColor* real = [self.realPalette cardDetailsBackgroundColor];
    return BHTDimShade(real, BHTDimElevatedBackgroundColor());
}
- (UIColor*)premiumTiersCardBackgroundColor {
    UIColor* real = [self.realPalette premiumTiersCardBackgroundColor];
    return BHTDimShade(real, BHTDimElevatedBackgroundColor());
}
- (UIColor*)tweetConversationAdBackgroundColor {
    UIColor* real = [self.realPalette tweetConversationAdBackgroundColor];
    return BHTDimShade(real, BHTDimElevatedBackgroundColor());
}
- (UIColor*)chatTopicBackgroundColor {
    UIColor* real = [self.realPalette chatTopicBackgroundColor];
    return BHTDimShade(real, BHTDimElevatedBackgroundColor());
}
- (UIColor*)dmBubbleIncomingColor {
    UIColor* real = [self.realPalette dmBubbleIncomingColor];
    return BHTDimShade(real, BHTDimElevatedBackgroundColor());
}
// Twitter's current Dark palette makes the selected capsule/tab indicator
// white. Classic Dim used the account's selected accent color instead.
- (UIColor*)tabBarItemColor {
    UIColor* real = [self.realPalette tabBarItemColor];
    return BHTColorIsCloseToWhite(real) ? BHTCurrentAccentColor(self.realPalette) : real;
}

- (UIColor*)highlightBackgroundColor {
    UIColor* real = [self.realPalette highlightBackgroundColor];
    return BHTDimShade(real, BHTDimHighlightBackgroundColor());
}
- (UIColor*)unreadBackgroundColor {
    UIColor* real = [self.realPalette unreadBackgroundColor];
    return BHTDimShade(real, BHTDimHighlightBackgroundColor());
}
- (UIColor*)highlightedStatusBackgroundColor {
    UIColor* real = [self.realPalette highlightedStatusBackgroundColor];
    return BHTDimShade(real, BHTDimHighlightBackgroundColor());
}
- (UIColor*)statusCellOverlayColor {
    UIColor* real = [self.realPalette statusCellOverlayColor];
    return BHTDimShade(real, BHTDimHighlightBackgroundColor());
}
- (UIColor*)dmInboxCellSelectionBackgroundColor {
    UIColor* real = [self.realPalette dmInboxCellSelectionBackgroundColor];
    return BHTDimShade(real, BHTDimHighlightBackgroundColor());
}
- (UIColor*)pollBarsColor {
    UIColor* real = [(id<TAEColorPalette>)self.realPalette pollBarsColor];
    return BHTDimColorPreservingIdentifier(BHTColorWithRGB(0x38444D), real);
}

- (UIColor*)pollWinnerColor {
    UIColor* real = [(id<TAEColorPalette>)self.realPalette pollWinnerColor];
    return BHTDimColorPreservingIdentifier(BHTColorWithRGB(0x38444D), real);
}

@end

UIColor* BHTDimSystemBackground(UIColor* original, UIColor* dim) {
    if (BHTGlassButtonUsesNativeColors() || !BHTDimThemeEnabled()) return original;
    return [UIColor colorWithDynamicProvider:^UIColor*(UITraitCollection* traits) {
        return !BHTGlassButtonUsesNativeColors() && BHTDimThemeEnabled() &&
                       traits.userInterfaceStyle == UIUserInterfaceStyleDark
                   ? dim
                   : original;
    }];
}

UIColor* BHTDimResolvedBackground(UIColor* original, UITraitCollection* traits) {
    if (!BHTDimThemeEnabled() || traits.userInterfaceStyle != UIUserInterfaceStyleDark) {
        return original;
    }
    return BHTDimReplacementForResolvedColor(original) ?: original;
}

static UIView* BHTDimAncestorOfClass(UIView* view, Class ancestorClass) {
    for (UIView* ancestor = view.superview; ancestor; ancestor = ancestor.superview) {
        if ([ancestor isKindOfClass:ancestorClass]) return ancestor;
    }
    return nil;
}

// MARK: - Dim background recolor

BOOL BHTIsInsideScrollEdgeTreatment(UIView* view) {
    return BHTDimAncestorOfClass(view, NSClassFromString(@"_TtC13XDesignSystem19ScrollEdgeTreatment")) != nil;
}

static UIColor* BHTDimScrollEdgeColor(UIColor* color, UITraitCollection* traits) {
    if (!BHTDimThemeEnabled() ||
        traits.userInterfaceStyle != UIUserInterfaceStyleDark ||
        ![color isKindOfClass:UIColor.class]) return nil;

    UIColor* resolved = [color resolvedColorWithTraitCollection:traits];
    CGFloat red = 0, green = 0, blue = 0, alpha = 0;
    if (![resolved getRed:&red green:&green blue:&blue alpha:&alpha] ||
        alpha <= 0.01 ||
        MAX(red, MAX(green, blue)) > 0.25 ||
        MAX(red, MAX(green, blue)) - MIN(red, MIN(green, blue)) > 0.04) return nil;
    return [BHTDimBackgroundColor() colorWithAlphaComponent:alpha];
}

static BOOL BHTIsScrollEdgeBlurTintView(UIView* view) {
    Class blurClass = NSClassFromString(@"XDSBlur");
    for (UIView* parent = view.superview; parent; parent = parent.superview) {
        if (![parent isKindOfClass:blurClass]) continue;
        Ivar tintField = class_getInstanceVariable(object_getClass(parent), "tintView");
        return tintField && object_getIvar(parent, tintField) == view &&
               BHTIsInsideScrollEdgeTreatment(parent);
    }
    return NO;
}

// A flat Dim color pinned in Dark can't follow a live switch back to Light, so
// remember the color it replaced. NSNull stands for a nil background.
static char BHTDimOriginalBackgroundKey;

static void BHTSaveDimOriginalBackground(UIView* view, UIColor* original) {
    objc_setAssociatedObject(view, &BHTDimOriginalBackgroundKey, original ?: (id)NSNull.null,
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

void BHTApplyScrollEdgeBlur(XDSBlur* blur) {
    if (!BHTIsInsideScrollEdgeTreatment(blur)) return;
    Ivar tintField = class_getInstanceVariable(object_getClass(blur), "tintView");
    UIView* tintView = tintField ? object_getIvar(blur, tintField) : nil;
    if (![tintView isKindOfClass:UIView.class]) return;
    UIColor* original = tintView.backgroundColor;
    UIColor* dim = BHTDimScrollEdgeColor(original, blur.traitCollection);
    if (dim) {
        tintView.backgroundColor = dim;
        BHTSaveDimOriginalBackground(tintView, original);
    }
}

// Reads the CGColor directly: going through UIColor resolution would hit the
// Dim hooks, which turn opaque black into a navy this filter rejects.
// Transparent stops are recolored too, since their RGB still shows along the fade.
static UIColor* BHTDimFadeGradientColor(CGColorRef color, UITraitCollection* traits) {
    if (!BHTDimThemeEnabled() || traits.userInterfaceStyle != UIUserInterfaceStyleDark) {
        return nil;
    }

    size_t count = CGColorGetNumberOfComponents(color);
    const CGFloat* components = CGColorGetComponents(color);
    if (!components || (count != 2 && count != 4)) return nil;

    CGFloat red = components[0];
    CGFloat green = count == 4 ? components[1] : red;
    CGFloat blue = count == 4 ? components[2] : red;
    CGFloat alpha = components[count - 1];
    CGFloat maxComponent = MAX(red, MAX(green, blue));
    if (maxComponent > 0.25 || maxComponent - MIN(red, MIN(green, blue)) > 0.04) return nil;
    return [BHTDimBackgroundColor() colorWithAlphaComponent:alpha];
}

static NSArray* BHTDimFadeGradientColors(NSArray* colors, UITraitCollection* traits) {
    NSMutableArray* mapped = [NSMutableArray arrayWithCapacity:colors.count];
    BOOL changed = NO;
    for (id entry in colors) {
        UIColor* dim = BHTDimFadeGradientColor((__bridge CGColorRef)entry, traits);
        [mapped addObject:dim ? (__bridge id)dim.CGColor : entry];
        changed |= dim != nil;
    }
    return changed ? mapped : colors;
}

static BOOL BHTIsDimFadeView(UIView* view) {
    // TFNGradientView also darkens media overlays, so only match the composer's
    // button bar, where it fades the scrolling buttons into the background.
    Class gradientClass = NSClassFromString(@"TFNGradientView");
    Class buttonBarClass = NSClassFromString(@"TFNButtonBarView");
    if (gradientClass && buttonBarClass && [view isKindOfClass:gradientClass] &&
        [view.superview isKindOfClass:buttonBarClass]) return YES;

    Class fadeClass = NSClassFromString(@"_TtC13XDesignSystem18ScrollEdgeFadeView");
    return fadeClass && [view isKindOfClass:fadeClass] && BHTIsInsideScrollEdgeTreatment(view);
}

void BHTApplyScrollEdgeFade(UIView* fade) {
    if (!BHTIsDimFadeView(fade) || !BHTDimThemeEnabled() ||
        fade.traitCollection.userInterfaceStyle != UIUserInterfaceStyleDark) return;

    Ivar gradientField = class_getInstanceVariable(object_getClass(fade), "gradientLayer");
    CAGradientLayer* gradient = gradientField ? object_getIvar(fade, gradientField)
                                              : (CAGradientLayer*)fade.layer;
    if (![gradient isKindOfClass:CAGradientLayer.class]) return;

    NSArray* colors = gradient.colors;
    if (!colors.count) return;
    NSArray* mapped = BHTDimFadeGradientColors(colors, fade.traitCollection);
    if (mapped != colors) gradient.colors = mapped;
}

NSArray* BHTThemeGradientColors(CAGradientLayer* layer, NSArray* colors) {
    // TFNGradientView is backed by the gradient layer itself.
    UIView* owner = [(id)layer.delegate isKindOfClass:NSClassFromString(@"TFNGradientView")]
                        ? (UIView*)layer.delegate
                        : (UIView*)layer.superlayer.delegate;
    if (![owner isKindOfClass:UIView.class] || !BHTIsDimFadeView(owner) ||
        !BHTDimThemeEnabled() ||
        owner.traitCollection.userInterfaceStyle != UIUserInterfaceStyleDark) {
        return colors;
    }
    return BHTDimFadeGradientColors(colors, owner.traitCollection);
}

void BHTApplyDimScrollEdgeChildren(UIView* treatment) {
    Class blurClass = NSClassFromString(@"XDSBlur");
    Class fadeClass = NSClassFromString(@"_TtC13XDesignSystem18ScrollEdgeFadeView");
    NSMutableArray<UIView*>* pending = [treatment.subviews mutableCopy];
    while (pending.count) {
        UIView* view = pending.lastObject;
        [pending removeLastObject];
        if (blurClass && [view isKindOfClass:blurClass]) {
            BHTApplyScrollEdgeBlur((XDSBlur*)view);
        } else if (fadeClass && [view isKindOfClass:fadeClass]) {
            BHTApplyScrollEdgeFade(view);
        }
        [pending addObjectsFromArray:view.subviews];
    }
}

// Set once the Dim palette has been handed out, so the restore paths know
// there may be Dim colors to undo even after the setting is turned off.

static BOOL BHTColorIsDimShade(UIColor* color) {
    return BHTDimShadeOfColor(color) != BHTDimShadeNone;
}

// TFNButton keeps its own background color per state and never passes an
// assigned color to UIView: it stores it as the normal, highlighted and
// disabled colors, then reapplies them whenever the palette reloads. Its
// colors already come from the palette, so Dim reaches it through the proxy;
// recoloring it here would replace the button's own colors for good.
static BOOL BHTDimLeavesBackgroundAlone(UIView* view) {
    static Class buttonClass;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        buttonClass = NSClassFromString(@"TFNButton");
    });
    return buttonClass && [view isKindOfClass:buttonClass];
}

static UIColor* BHTDimNormalizedBackground(UIView* view, UIColor* color,
                                           UITraitCollection* traits) {
    if (!view || !color || !BHTDimThemeEnabled() ||
        traits.userInterfaceStyle != UIUserInterfaceStyleDark) {
        return color;
    }

    if (BHTIsScrollEdgeBlurTintView(view)) {
        UIColor* dimTint = BHTDimScrollEdgeColor(color, traits);
        if (dimTint) return dimTint;
    }

    UIColor* resolved = [color resolvedColorWithTraitCollection:traits];
    UIColor* replacement = BHTDimReplacementForResolvedColor(resolved);
    if (replacement) {
        return BHTDimColorPreservingIdentifier(replacement, color);
    }

    // The UIColor hooks may already have resolved a catalog background to a
    // Dim shade. Pin that resolved value on the view so later reuse cannot
    // fall back to the catalog's original pure-black dark variant.
    if (BHTColorIsDimShade(resolved)) {
        return resolved;
    }

    return color;
}

static UIColor* BHTCurrentPaletteColorForDimShade(BHTDimShadeKind shade);

// When the app is not rendering Dim -- Light, or Dark with Dim turned off --
// returns the palette color that stands in for a Dim shade; nil otherwise.
// The app switches its palette before every view reports the new appearance
// (thread replies still on screen can claim Dark once the app is Light), so
// this asks the palette, not the view. It runs on hot paths, so it answers from
// the palette's isDark flag: reading the Dark palette would build a Dim proxy
// on every call just to say no.
static UIColor* BHTPaletteReplacementForDimShade(UIColor* color) {
    BHTDimShadeKind shade = BHTDimShadeOfColor(color);
    if (shade == BHTDimShadeNone) return nil;
    TAETwitterColorPaletteSettingInfo* info =
        [[objc_getClass("TAEColorSettings") sharedSettings] currentColorPalette];
    if (!info || (info.isDark && BHTDimThemeEnabled())) return nil;
    return BHTCurrentPaletteColorForDimShade(shade);
}

// A dynamic color reads as whatever the current appearance resolves it to, so
// a Dim reading alone doesn't make it flat: it must be Dim in Light as well.
static BOOL BHTColorIsFlatDimShade(UIColor* color) {
    static UITraitCollection* light;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        light = [UITraitCollection traitCollectionWithUserInterfaceStyle:UIUserInterfaceStyleLight];
    });
    return BHTColorIsDimShade(color) &&
           BHTColorIsDimShade([color resolvedColorWithTraitCollection:light]);
}

static UIColor* BHTPaletteReloadedColor(UIColor* color);

// X reloads a view's palette colors only when its traits change, and a Dim
// toggle leaves the traits where they were, so views off screen at the time
// (another tab's list, cells waiting for reuse) would keep the old colors.
// Each toggle starts a new generation; a view from an older one has its
// background re-read from the palette when it is next refreshed.
static NSUInteger BHTDimGeneration;
static char BHTDimSeenGenerationKey;

static BOOL BHTDimMarkSeen(UIView* view) {
    if (!BHTDimGeneration) return NO;
    NSNumber* seen = objc_getAssociatedObject(view, &BHTDimSeenGenerationKey);
    if (seen.unsignedIntegerValue == BHTDimGeneration) return NO;
    objc_setAssociatedObject(view, &BHTDimSeenGenerationKey, @(BHTDimGeneration),
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return YES;
}

// Brings one view's background in line with the app's appearance: applies Dim
// while the app renders it, and otherwise puts back the color Dim replaced.
// Some surfaces, such as thread replies, hold a flat copy of the Dim color with
// nothing saved; they get the palette's color, whose identifier lets the app
// handle later switches. Views off screen during a switch (another tab's list)
// are caught here when they come back into a window.
// `traits` stands in for the view's own: during a switch a view can still
// report the previous appearance while the palette has already moved on.
static void BHTRefreshDimBackgroundAs(UIView* view, UITraitCollection* traits) {
    // Until Dim has rendered in this process, there is nothing to undo.
    if (!BHTDimThemeEnabled() && !BHTDimPaletteHasRendered()) return;
    if (BHTDimLeavesBackgroundAlone(view)) return;

    if (BHTDimMarkSeen(view)) {
        // A palette color from before the toggle: the setter hook then
        // applies or skips Dim for the reloaded value.
        UIColor* reloaded = BHTPaletteReloadedColor(view.backgroundColor);
        if (reloaded) view.backgroundColor = reloaded;
    }

    UIColor* current = view.backgroundColor;
    if (traits.userInterfaceStyle == UIUserInterfaceStyleDark) {
        UIColor* normalized = current ? BHTDimNormalizedBackground(view, current, traits) : nil;
        if (!BHTPaletteReplacementForDimShade(normalized)) {
            if (normalized != current) {
                // Assign the converted color itself: the setter hook would
                // normalize with the view's own traits, not with `traits`.
                if (!BHTColorIsFlatDimShade(current)) BHTSaveDimOriginalBackground(view, current);
                view.backgroundColor = normalized;
            }
            return;
        }
    }

    id saved = objc_getAssociatedObject(view, &BHTDimOriginalBackgroundKey);
    if (saved) {
        view.backgroundColor = [saved isKindOfClass:UIColor.class] ? saved : nil;
        objc_setAssociatedObject(view, &BHTDimOriginalBackgroundKey, nil,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return;
    }

    // During a switch the palette can still be the previous one; the delayed
    // refresh retries once it has settled. Only a flat copy of a Dim shade is
    // replaced: resolving with Dark traits would run any near-black color, such
    // as the Follow button's fill in Light, through Dim's own conversion.
    if (!BHTColorIsFlatDimShade(current)) return;
    UIColor* replacement = BHTPaletteReplacementForDimShade(current);
    if (replacement) view.backgroundColor = replacement;
}

// The palette is the authority in both directions. Once the app renders Dim,
// every view is refreshed as Dark, whatever it reports itself: a view entering
// a window, or a cell prepared off screen, can still carry Light or no traits.
// Mirrors the Light handling in BHTPaletteReplacementForDimShade.
static UITraitCollection* BHTDimAuthorityTraits(void) {
    if (!BHTDimThemeEnabled()) return nil;
    TAETwitterColorPaletteSettingInfo* info =
        [[objc_getClass("TAEColorSettings") sharedSettings] currentColorPalette];
    if (!info.isDark) return nil;
    static UITraitCollection* dark;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        dark = [UITraitCollection traitCollectionWithUserInterfaceStyle:UIUserInterfaceStyleDark];
    });
    return dark;
}

void BHTRefreshDimBackground(UIView* view) {
    BHTRefreshDimBackgroundAs(view, BHTDimAuthorityTraits() ?: view.traitCollection);
}

// X sometimes assigns backgroundPrimary (or a literal black color) to a view
// after the palette has already been resolved, which the palette proxy and the
// UIColor resolution hooks never see.
UIColor* BHTThemeViewBackground(UIView* view, UIColor* color) {
    if (BHTGlassButtonUsesNativeColors()) return color;
    if (BHTRestoringVideoControlsBackground()) return color;
    // Nothing to apply or undo until Dim has rendered in this process.
    if ((!BHTDimThemeEnabled() && !BHTDimPaletteHasRendered()) || BHTDimLeavesBackgroundAlone(view)) {
        return color;
    }
    UIColor* normalized = BHTDimNormalizedBackground(view, color, view.traitCollection);
    // The app is not rendering Dim, or the view still reports Dark after the
    // switch: a flat Dim color takes the palette's color, any other stays as
    // assigned. Reading a dynamic color's components resolves it with the
    // current traits, still Dark during a switch, which would run a near-black
    // color such as the Follow button's Light fill through Dim's conversion.
    UIColor* replacement = BHTPaletteReplacementForDimShade(normalized);
    if (replacement) normalized = BHTColorIsFlatDimShade(color) ? replacement : color;
    if (normalized != color) {
        // A color that's already Dim has nothing worth restoring in Light; a
        // dynamic one does, since it adapts to Light on its own.
        if (!BHTColorIsFlatDimShade(color)) {
            BHTSaveDimOriginalBackground(view, color);
        }
    } else if (objc_getAssociatedObject(view, &BHTDimOriginalBackgroundKey) &&
               !BHTColorIsFlatDimShade(color)) {
        // The app assigned a new color of its own, which supersedes the saved one.
        objc_setAssociatedObject(view, &BHTDimOriginalBackgroundKey, nil,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return normalized;
}

static char BHTDimOriginalSolidColorKey;

UIColor* BHTThemeSolidColor(UIView* view, UIColor* color) {
    if (!BHTDimThemeEnabled() && !BHTDimPaletteHasRendered()) return color;
    objc_setAssociatedObject(view, &BHTDimOriginalSolidColorKey, color ?: (id)NSNull.null,
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return BHTDimNormalizedBackground(view, color, BHTDimAuthorityTraits() ?: view.traitCollection);
}

void BHTApplyDimSolidColorView(UIView* view) {
    if (!BHTDimThemeEnabled() && !BHTDimPaletteHasRendered()) return;
    TFNSolidColorView* solid = (TFNSolidColorView*)view;
    id saved = objc_getAssociatedObject(view, &BHTDimOriginalSolidColorKey);
    UIColor* source = saved ? ([saved isKindOfClass:UIColor.class] ? saved : nil) : solid.color;
    solid.color = BHTPaletteReloadedColor(source) ?: source;
}

UIImage* BHTDimSearchPillImage(void) {
    static UIImage* image;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        const CGFloat diameter = 44.0;
        UIGraphicsImageRenderer* renderer =
            [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(diameter, diameter)];
        UIImage* base = [renderer imageWithActions:^(UIGraphicsImageRendererContext* context) {
            [BHTDimSearchPillColor() setFill];
            [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 0, diameter, diameter)
                                        cornerRadius:diameter / 2.0] fill];
        }];
        image = [base resizableImageWithCapInsets:UIEdgeInsetsMake(diameter / 2.0,
                                                                   diameter / 2.0,
                                                                   diameter / 2.0,
                                                                   diameter / 2.0)
                                     resizingMode:UIImageResizingModeStretch];
    });
    return image;
}

static char BHTDimSearchPillAppliedKey;

void BHTApplyDimSearchPill(UISearchBar* searchBar) {
    if (BHTDimThemeEnabled() &&
        searchBar.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark) {
        objc_setAssociatedObject(searchBar, &BHTDimSearchPillAppliedKey, @YES,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [searchBar setSearchFieldBackgroundImage:BHTDimSearchPillImage()
                                        forState:UIControlStateNormal];
    } else if (objc_getAssociatedObject(searchBar, &BHTDimSearchPillAppliedKey)) {
        objc_setAssociatedObject(searchBar, &BHTDimSearchPillAppliedKey, nil,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [searchBar setSearchFieldBackgroundImage:nil forState:UIControlStateNormal];
    }
}

BOOL BHTIsExploreSearchBackgroundView(UIView* view) {
    return BHTDimAncestorOfClass(view, objc_getClass("TFNSearchBar")) != nil;
}

@protocol BHTDimTextPalette <NSObject>
- (UIColor*)textColor;
- (UIColor*)textDetailsColor;
- (UIColor*)dynamicColorWithIdentifier:(id)identifier;
- (UIColor*)backgroundColor;
- (UIColor*)elevatedBackgroundColor;
- (UIColor*)highlightBackgroundColor;
@end

@interface _TtC10TFNUISwift25LegacySegmentedTabBarView (BHTDimRefresh)
- (void)reloadVisibleTabs;
@end

static UIColor* BHTCurrentPaletteColor(id<BHTDimTextPalette> palette, UIColor* color,
                                       UIColor* fallback) {
    id identifier = [color respondsToSelector:@selector(tfn_dynamicColorIdentifier)]
                        ? [color tfn_dynamicColorIdentifier]
                        : nil;
    UIColor* reloaded = identifier && [palette respondsToSelector:@selector(dynamicColorWithIdentifier:)]
                            ? [palette dynamicColorWithIdentifier:identifier]
                            : nil;
    return reloaded ?: fallback;
}

static id<BHTDimTextPalette> BHTCurrentTextPalette(void) {
    id info = [[objc_getClass("TAEColorSettings") sharedSettings] currentColorPalette];
    return info ? ((id (*)(id, SEL))objc_msgSend)(info, @selector(colorPalette)) : nil;
}

// The palette's current value for a color carrying a dynamic color identifier,
// nil for any other color.
static UIColor* BHTPaletteReloadedColor(UIColor* color) {
    return BHTCurrentPaletteColor(BHTCurrentTextPalette(), color, nil);
}

static UIColor* BHTCurrentPaletteColorForDimShade(BHTDimShadeKind shade) {
    id<BHTDimTextPalette> palette = BHTCurrentTextPalette();
    switch (shade) {
        case BHTDimShadeElevated:
            return palette.elevatedBackgroundColor;
        case BHTDimShadeHighlight:
            return palette.highlightBackgroundColor;
        default:
            return palette.backgroundColor;
    }
}

void BHTApplyDisabledBarButtonTextColor(UIViewController* controller) {
    UIColor* disabledColor = BHTDimThemeEnabled() ? BHTCurrentTextPalette().textDetailsColor : nil;
    if (!disabledColor) return;

    for (UIBarButtonItem* item in controller.navigationItem.rightBarButtonItems) {
        if (![[item titleTextAttributesForState:UIControlStateDisabled]
                    [NSForegroundColorAttributeName] isEqual:disabledColor]) {
            [item setTitleTextAttributes:@{NSForegroundColorAttributeName: disabledColor}
                                forState:UIControlStateDisabled];
        }
        if ([item.customView isKindOfClass:UIButton.class]) {
            UIButton* button = (UIButton*)item.customView;
            if (![[button titleColorForState:UIControlStateDisabled] isEqual:disabledColor]) {
                [button setTitleColor:disabledColor forState:UIControlStateDisabled];
            }
        }
    }
}

static char BHTSegmentedTabBarAppearanceKey;

void BHTRefreshSegmentedTabBarColors(_TtC10TFNUISwift25LegacySegmentedTabBarView* tabBar) {
    if (!BHTDimThemeEnabled() && !BHTDimPaletteHasRendered()) return;

    NSNumber* current = @(tabBar.traitCollection.userInterfaceStyle);
    NSNumber* previous = objc_getAssociatedObject(tabBar, &BHTSegmentedTabBarAppearanceKey);
    if ([previous isEqualToNumber:current]) return;
    objc_setAssociatedObject(tabBar, &BHTSegmentedTabBarAppearanceKey, current,
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (!previous) return;

    _TtC10TFNUISwift26LegacySegmentedTabBarStyle* style = tabBar.style;
    id<BHTDimTextPalette> palette = BHTCurrentTextPalette();
    if (!style || !palette) return;

    style.selectedTextColor =
        BHTCurrentPaletteColor(palette, style.selectedTextColor, palette.textColor);
    style.deselectedTextColor =
        BHTCurrentPaletteColor(palette, style.deselectedTextColor, palette.textDetailsColor);
    tabBar.style = style;
    if ([tabBar respondsToSelector:@selector(reloadVisibleTabs)]) {
        [tabBar reloadVisibleTabs];
    }
}

void BHTApplyDimBarBackground(UIView* bar) {
    if (!BHTDimThemeEnabled() || NFBLiquidGlassEnabled() ||
        bar.traitCollection.userInterfaceStyle != UIUserInterfaceStyleDark) {
        return;
    }
    UIColor* original = bar.backgroundColor;
    if (BHTColorIsDimShade(original)) return;
    bar.backgroundColor = BHTDimBackgroundColor();
    BHTSaveDimOriginalBackground(bar, original);
}

// MARK: - Live appearance changes

static void BHTRefreshDimView(UIView* view, UITraitCollection* traits) {
    static Class barClass, solidClass, searchBarClass, blurClass, fadeClass, tabBarClass,
        gradientClass;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        barClass = NSClassFromString(@"_UIBarBackground");
        solidClass = NSClassFromString(@"TFNSolidColorView");
        searchBarClass = NSClassFromString(@"TFNSearchBar");
        blurClass = NSClassFromString(@"XDSBlur");
        fadeClass = NSClassFromString(@"_TtC13XDesignSystem18ScrollEdgeFadeView");
        tabBarClass = NSClassFromString(@"_TtC10TFNUISwift25LegacySegmentedTabBarView");
        gradientClass = NSClassFromString(@"TFNGradientView");
    });

    BHTRefreshDimBackgroundAs(view, traits ?: view.traitCollection);
    Class videoControlsClass = NSClassFromString(@"_TtC14T1TwitterSwift17VideoControlsView");
    if (videoControlsClass && [view isKindOfClass:videoControlsClass]) {
        BHTUpdateDimVideoControls(view);
    }
    Class glassButtonClass = NSClassFromString(@"XDSButton");
    if (glassButtonClass && [view isKindOfClass:glassButtonClass]) {
        BHTRefreshDimGlassButtonLabels((UIControl*)view);
    }
    if (barClass && [view isKindOfClass:barClass]) {
        BHTApplyDimBarBackground(view);
    } else if (solidClass && [view isKindOfClass:solidClass]) {
        BHTApplyDimSolidColorView(view);
    } else if (searchBarClass && [view isKindOfClass:searchBarClass]) {
        BHTApplyDimSearchPill((UISearchBar*)view);
    } else if (blurClass && [view isKindOfClass:blurClass]) {
        BHTApplyScrollEdgeBlur((XDSBlur*)view);
    } else if ((fadeClass && [view isKindOfClass:fadeClass]) ||
               (gradientClass && [view isKindOfClass:gradientClass])) {
        BHTApplyScrollEdgeFade(view);
    } else if (tabBarClass && [view isKindOfClass:tabBarClass]) {
        BHTRefreshSegmentedTabBarColors((_TtC10TFNUISwift25LegacySegmentedTabBarView*)view);
    }
}

static void BHTRefreshDimInView(UIView* root, UITraitCollection* traits) {
    NSMutableArray<UIView*>* pending = [NSMutableArray arrayWithObject:root];
    while (pending.count) {
        UIView* view = pending.lastObject;
        [pending removeLastObject];
        BHTRefreshDimView(view, traits);
        [pending addObjectsFromArray:view.subviews];
    }
}

static void BHTRefreshDimInWindows(void) {
    UITraitCollection* traits = BHTDimAuthorityTraits();
    for (UIScene* scene in UIApplication.sharedApplication.connectedScenes) {
        if (![scene isKindOfClass:UIWindowScene.class]) continue;
        for (UIWindow* window in ((UIWindowScene*)scene).windows) {
            BHTRefreshDimInView(window, traits);
        }
    }
}

// The app reloads its colors as part of the switch
void BHTScheduleDimRefresh(void) {
    static BOOL scheduled = NO;
    if (scheduled || (!BHTDimThemeEnabled() && !BHTDimPaletteHasRendered())) return;
    scheduled = YES;

    dispatch_async(dispatch_get_main_queue(), ^{
        BHTRefreshDimInWindows();
    });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
                       scheduled = NO;
                       BHTRefreshDimInWindows();
                   });
}

void BHTDimSettingDidChange(BOOL enabled) {
    BHTDimRequestedEnabled = enabled;
    if (BHTDimRoundTripInFlight) {
        [NSUserDefaults.standardUserDefaults setBool:YES forKey:@"enable_dim_theme"];
        return;
    }

    TAETwitterColorPaletteSettingInfo* info =
        [[objc_getClass("TAEColorSettings") sharedSettings] currentColorPalette];
    if (!info.isDark) return; // Dim is picked on the way into Dark.

    BHTDimRoundTripInFlight = YES;
    [NSUserDefaults.standardUserDefaults setBool:YES forKey:@"enable_dim_theme"];

    NSMutableArray<UIWindow*>* windows = [NSMutableArray array];
    NSMutableArray<NSNumber*>* styles = [NSMutableArray array];
    for (UIScene* scene in UIApplication.sharedApplication.connectedScenes) {
        if (![scene isKindOfClass:UIWindowScene.class]) continue;
        for (UIWindow* window in ((UIWindowScene*)scene).windows) {
            [windows addObject:window];
            [styles addObject:@(window.overrideUserInterfaceStyle)];
            window.overrideUserInterfaceStyle = UIUserInterfaceStyleLight;
        }
    }
    [objc_getClass("T1ColorSettings") transitionToDarkMode:NO animated:NO];
    BHTScheduleDimRefresh();

    // Past the delayed refresh pass, so the Light pass has finished its work.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.7 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
                       BHTDimRoundTripInFlight = NO;
                       [NSUserDefaults.standardUserDefaults setBool:BHTDimRequestedEnabled
                                                             forKey:@"enable_dim_theme"];
                       [windows enumerateObjectsUsingBlock:^(UIWindow* window, NSUInteger index,
                                                             BOOL* stop) {
                           window.overrideUserInterfaceStyle = styles[index].integerValue;
                       }];
                       UIWindow* keyWindow = windows.firstObject;
                       for (UIWindow* window in windows) {
                           if (window.isKeyWindow) keyWindow = window;
                       }
                       BOOL dark = keyWindow.traitCollection.userInterfaceStyle ==
                                   UIUserInterfaceStyleDark;
                       [objc_getClass("T1ColorSettings") transitionToDarkMode:dark animated:NO];
                       BHTDimGeneration++;
                       BHTScheduleDimRefresh();
                   });
}
