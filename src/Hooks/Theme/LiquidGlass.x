#import "LiquidGlass.h"
#import "../HookHelpers.h"

%group GlassIconForeground

%hook UIImageView

- (UIColor*)_baseMultiplyColorWithImage:(UIImage*)image
                    symbolConfiguration:(UIImageSymbolConfiguration*)configuration
             shouldResolveDynamicColors:(BOOL)resolve {
    UIColor* color = %orig;
    UITraitCollection* traits = self.window.traitCollection;
    if (!color || image.renderingMode != UIImageRenderingModeAlwaysTemplate ||
        traits.userInterfaceStyle != UIUserInterfaceStyleDark ||
        self.tintAdjustmentMode == UIViewTintAdjustmentModeDimmed ||
        !NFBLiquidGlassEnabled() || !BHTDimThemeEnabled() || !BHTIsGlassIcon(self)) {
        return color;
    }

    return BHTColorIsCloseToWhite([color resolvedColorWithTraitCollection:traits])
               ? UIColor.whiteColor
               : color;
}

%end

%end

    %hook XDSGlass

- (void)layoutSubviews {
    %orig;
    BHTUpdateDimGlass((UIView*)self);
}

- (void)didMoveToWindow {
    %orig;
    BHTUpdateDimGlass((UIView*)self);
}

- (void)traitCollectionDidChange:(UITraitCollection*)previousTraits {
    %orig;
    BHTUpdateDimGlass((UIView*)self);
}

%end

// X can configure a slot label after the button's layout pass.
%hook UILabel

- (void)setTextColor:(UIColor*)color {
    %orig(color);
    BHTRefreshDimGlassLabelForConfiguration(self);
}

- (void)setAttributedText:(NSAttributedString*)text {
    %orig(text);
    BHTRefreshDimGlassLabelForConfiguration(self);
}

%end

%hook XDSButton

- (id)initWithFrame:(CGRect)frame {
    BHTBeginGlassButtonColors();
    id result;
    @try {
        result = %orig(frame);
    }
    @finally {
        BHTEndGlassButtonColors();
    }
    return result;
}

- (id)initWithCoder:(NSCoder*)coder {
    BHTBeginGlassButtonColors();
    id result;
    @try {
        result = %orig(coder);
    }
    @finally {
        BHTEndGlassButtonColors();
    }
    return result;
}

- (void)applyConfiguration:(id)configuration animated:(BOOL)animated completion:(id)completion {
    BHTBeginGlassButtonColors();
    @try {
        %orig(configuration, animated, completion);
    }
    @finally {
        BHTEndGlassButtonColors();
    }
    BHTRefreshDimGlassButtonLabels((UIControl*)self);
}

- (void)layoutSubviews {
    BHTBeginGlassButtonColors();
    @try {
        %orig;
    }
    @finally {
        BHTEndGlassButtonColors();
    }
    BHTUpdateNavigationGlassButton((UIView*)self);
    BHTRefreshDimGlassButtonLabels((UIControl*)self);
}

- (void)didMoveToWindow {
    %orig;
    BHTUpdateNavigationGlassButton((UIView*)self);
    BHTRefreshDimGlassButtonLabels((UIControl*)self);
}

- (void)traitCollectionDidChange:(UITraitCollection*)previousTraits {
    %orig;
    BHTUpdateNavigationGlassButton((UIView*)self);
    BHTRefreshDimGlassButtonLabels((UIControl*)self);
}

- (void)setEnabled:(BOOL)enabled {
    %orig(enabled);
    BHTRefreshDimGlassButtonLabels((UIControl*)self);
}

%end

%hook T1TabBarViewController

// The scroll-driven hide only reaches the tab bar as a collapse ratio, so
// clamping it spares the deliberate hides (fullscreen media, immersive player).
- (void)setTabBarCollapseRatio:(double)ratio {
    if ([BHTSettings boolForKey:@"no_tab_bar_hiding"] || NFBLiquidGlassEnabled()) {
        %orig(0.0);
    } else {
        %orig(ratio);
    }
}

%end

%hook _TtC11XNavigation16TabBarController

- (void)viewDidLoad {
    %orig;
    [NSNotificationCenter.defaultCenter addObserver:self
                                           selector:@selector(nfb_glassTabBarDidBecomeActive:)
                                               name:UIApplicationDidBecomeActiveNotification
                                             object:nil];
}

%new
- (void)nfb_glassTabBarDidBecomeActive:(NSNotification*)notification {
    if (!NFBLiquidGlassEnabled()) return;
    __weak UIViewController* weakController = (UIViewController*)self;
    dispatch_async(dispatch_get_main_queue(), ^{
        UIView* view = weakController.viewIfLoaded;
        UIWindow* window = view.window;
        if (!NFBLiquidGlassEnabled() || !window ||
            window.windowScene.activationState != UISceneActivationStateForegroundActive) return;

        for (UIView* ancestor = view; ancestor; ancestor = ancestor.superview) {
            [ancestor setNeedsLayout];
        }
        [window layoutIfNeeded];
    });
}

%end

%hook _TtC11XNavigation10TabBarView

- (void)layoutSubviews {
    %orig;
    BHTApplyGlassTabLabels((UIView*)self);
}

%new
- (void)nfb_refreshGlassTabLabels {
    BHTApplyGlassTabLabels((UIView*)self);
}

%end

%hook _TtC11XNavigation14TabBarItemView

- (void)layoutSubviews {
    %orig;
    BHTApplyGlassTabAccent((UIView*)self);
    BHTLayoutGlassTabItem((UIView*)self);
}

// Hiding or fading an item doesn't always trigger a layout pass.
- (void)setAlpha:(CGFloat)alpha {
    %orig(alpha);
    BHTLayoutGlassTabItem((UIView*)self);
}

- (void)setHidden:(BOOL)hidden {
    %orig(hidden);
    BHTLayoutGlassTabItem((UIView*)self);
}

%new
- (void)nfb_applyGlassTabAccent {
    BHTApplyGlassTabAccent((UIView*)self);
}

%end

%ctor {
    %init;
    if (@available(iOS 26.0, *)) {
        SEL selector = @selector(_baseMultiplyColorWithImage:symbolConfiguration:shouldResolveDynamicColors:);
        if (class_getInstanceMethod(UIImageView.class, selector)) {
            %init(GlassIconForeground);
        }
    }
}
