#import "LiquidGlass.h"
#import <objc/runtime.h>
#import "../Fonts/Fonts.h"
#import "../HookHelpers.h"
#import "ThemeColor/Palette.h"

// Nested UIKit calls during button configuration should see the native Dark colors.
static __thread NSUInteger BHTGlassButtonColorDepth;

void BHTBeginGlassButtonColors(void) { BHTGlassButtonColorDepth++; }
void BHTEndGlassButtonColors(void) {
    if (BHTGlassButtonColorDepth) BHTGlassButtonColorDepth--;
}
BOOL BHTGlassButtonUsesNativeColors(void) {
    return BHTGlassButtonColorDepth && NFBLiquidGlassEnabled() && BHTDimThemeEnabled();
}

static UIView* BHTGlassAncestorOfClass(UIView* view, Class ancestorClass) {
    for (UIView* ancestor = view.superview; ancestor; ancestor = ancestor.superview) {
        if ([ancestor isKindOfClass:ancestorClass]) return ancestor;
    }
    return nil;
}

@interface BHTDimGlassPlacement : NSObject
@property (nonatomic, weak) UIView* originalParent;
@property (nonatomic) NSUInteger originalIndex;
@property (nonatomic) UIViewAutoresizing originalAutoresizingMask;
@property (nonatomic, strong) UIView* toastTint;
@end
@implementation BHTDimGlassPlacement
@end

static char BHTDimGlassPlacementKey;

static BOOL BHTDimGlassIsInContainer(UIView* glass, NSString* className) {
    return BHTGlassAncestorOfClass(glass, NSClassFromString(className)) != nil;
}

static BOOL BHTDimGlassContainsForeground(UIView* host) {
    Class buttonClass = NSClassFromString(@"TFNButton");
    NSMutableArray<UIView*>* pending = [host.subviews mutableCopy];
    while (pending.count) {
        UIView* view = pending.lastObject;
        [pending removeLastObject];
        if ([view isKindOfClass:UILabel.class] || [view isKindOfClass:UIImageView.class] ||
            [view isKindOfClass:buttonClass]) return YES;
        [pending addObjectsFromArray:view.subviews];
    }
    return NO;
}

void BHTUpdateDimGlass(UIView* glass) {
    SEL selector = @selector(contentView);
    if (![glass respondsToSelector:selector]) return;
    UIView* host = ((id (*)(id, SEL))objc_msgSend)(glass, selector);
    if (![host isKindOfClass:UIView.class]) return;

    BHTDimGlassPlacement* placement = objc_getAssociatedObject(glass, &BHTDimGlassPlacementKey);
    BOOL toast = BHTDimGlassIsInContainer(glass, @"XDSToastContainerView");
    BOOL enabled = NFBLiquidGlassEnabled() && BHTDimThemeEnabled() &&
                   glass.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark &&
                   (toast || BHTDimGlassIsInContainer(glass, @"XDSButton") ||
                    BHTDimGlassContainsForeground(host));
    if (!enabled) {
        [placement.toastTint removeFromSuperview];
        UIView* parent = placement.originalParent;
        if (parent && host.superview == glass) {
            CGRect frame = [glass convertRect:host.frame toView:parent];
            [parent insertSubview:host atIndex:MIN(placement.originalIndex, parent.subviews.count)];
            host.frame = frame;
            host.autoresizingMask = placement.originalAutoresizingMask;
        }
        objc_setAssociatedObject(glass, &BHTDimGlassPlacementKey, nil,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return;
    }

    if (!placement) {
        UIView* parent = host.superview;
        UIVisualEffectView* effect = [parent.superview isKindOfClass:UIVisualEffectView.class]
                                         ? (UIVisualEffectView*)parent.superview
                                         : nil;
        if (!effect || parent != effect.contentView ||
            ![effect.effect isKindOfClass:NSClassFromString(@"UIGlassEffect")] ||
            !host.translatesAutoresizingMaskIntoConstraints) return;
        for (NSLayoutConstraint* constraint in parent.constraints) {
            if (constraint.active && (constraint.firstItem == host || constraint.secondItem == host)) return;
        }
        placement = [BHTDimGlassPlacement new];
        placement.originalParent = parent;
        placement.originalIndex = [parent.subviews indexOfObjectIdenticalTo:host];
        placement.originalAutoresizingMask = host.autoresizingMask;
        CGRect frame = [parent convertRect:host.frame toView:glass];
        objc_setAssociatedObject(glass, &BHTDimGlassPlacementKey, placement,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [glass addSubview:host];
        host.frame = frame;
        host.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    }

    if (!toast && placement.toastTint.superview) {
        [placement.toastTint removeFromSuperview];
    } else if (toast && host.superview == glass) {
        if (!placement.toastTint) {
            UIView* tint = [[UIView alloc] initWithFrame:host.bounds];
            tint.userInteractionEnabled = NO;
            tint.isAccessibilityElement = NO;
            tint.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
            tint.backgroundColor = [BHTDimElevatedBackgroundColor() colorWithAlphaComponent:0.75];
            placement.toastTint = tint;
        }
        if (placement.toastTint.superview != host) [host insertSubview:placement.toastTint atIndex:0];
        if (host.subviews.firstObject != placement.toastTint) [host sendSubviewToBack:placement.toastTint];
        placement.toastTint.frame = host.bounds;
    }
    if (host.superview == glass && glass.subviews.lastObject != host) [glass bringSubviewToFront:host];
}

static UILabel* BHTCreateGlassTabLabel(void) {
    UILabel* label = [[UILabel alloc] initWithFrame:CGRectZero];
    label.font =
        BHTReplaceFont([UIFont systemFontOfSize:9.0 weight:UIFontWeightMedium], NO);
    label.textAlignment = NSTextAlignmentCenter;
    label.adjustsFontSizeToFitWidth = YES;
    label.minimumScaleFactor = 0.7;
    label.lineBreakMode = NSLineBreakByTruncatingTail;
    label.isAccessibilityElement = NO;
    label.userInteractionEnabled = NO;
    return label;
}

static char BHTGlassTabOriginalTintKey;
static char BHTGlassTabLabelKey;
static char BHTGlassTabOverlayKey;

static void BHTCollectGlassTabItems(UIView* view, Class itemClass,
                                    NSMutableArray<UIView*>* items) {
    for (UIView* subview in view.subviews) {
        if ([subview isKindOfClass:itemClass]) {
            [items addObject:subview];
        } else {
            BHTCollectGlassTabItems(subview, itemClass, items);
        }
    }
}

static NSString* BHTGlassTabItemTitle(UIView* item, UIView* bar) {
    // Reuse the accessibility label
    for (UIView* view = item; view && view != bar; view = view.superview) {
        NSString* title = view.accessibilityLabel;
        if (title.length) return title;
    }
    return nil;
}

// The labels live in an overlay above the bar, not inside the items, so they
// don't inherit the item's visibility. When the glass bar minimizes while
// scrolling, X hides or clips the tab items; mirror that onto the label.
static CGFloat BHTGlassTabItemVisibleAlpha(UIView* item, UIView* bar) {
    CGFloat alpha = 1.0;
    for (UIView* view = item; view && view != bar; view = view.superview) {
        if (view.hidden) return 0.0;
        alpha *= view.alpha;
        if (alpha < 0.01) return 0.0;
        if (view != item && (view.clipsToBounds || view.layer.mask)) {
            CGRect visible = CGRectIntersection([item convertRect:item.bounds toView:view], view.bounds);
            // Treat a mostly clipped item as hidden.
            if (CGRectIsNull(visible) ||
                CGRectGetWidth(visible) < CGRectGetWidth(item.bounds) * 0.5) return 0.0;
        }
    }
    return alpha;
}

void BHTLayoutGlassTabItem(UIView* item) {
    UILabel* label = objc_getAssociatedObject(item, &BHTGlassTabLabelKey);
    if (!label) return;

    BOOL showLabel = [BHTSettings boolForKey:@"restore_tab_labels"] && label.text.length;
    CGFloat height = CGRectGetHeight(item.bounds);
    CGFloat width = CGRectGetWidth(item.bounds);
    UIView* overlay = label.superview;
    if (overlay.superview && [item isDescendantOfView:overlay.superview]) {
        CGRect frame = CGRectMake(-6.0, height - 13.0, width + 12.0, 11.0);
        label.frame = [item convertRect:frame toView:overlay];
        CGFloat alpha = BHTGlassTabItemVisibleAlpha(item, overlay.superview);
        if (alpha < 0.01) showLabel = NO;
        label.alpha = alpha;
    } else {
        showLabel = NO;
    }
    label.hidden = !showLabel;

    Ivar imageField = class_getInstanceVariable(object_getClass(item), "imageView");
    UIImageView* imageView = imageField ? object_getIvar(item, imageField) : nil;
    if (![imageView isKindOfClass:UIImageView.class]) return;

    UIView* glyph = imageView.superview == item ? imageView : imageView.superview;
    if (glyph.superview != item) return;
    glyph.center = CGPointMake(width / 2.0,
                               height / 2.0 - (showLabel && height >= 34.0 ? 5.0 : 0.0));
}

void BHTApplyGlassTabLabels(UIView* bar) {
    Class itemClass = NSClassFromString(@"_TtC11XNavigation14TabBarItemView");
    if (!itemClass) return;

    Ivar rowField = class_getInstanceVariable(object_getClass(bar), "itemRow");
    UIView* row = rowField ? object_getIvar(bar, rowField) : nil;
    UIView* container = [row isKindOfClass:UIView.class] ? row : bar;
    NSMutableArray<UIView*>* items = [NSMutableArray new];
    BHTCollectGlassTabItems(container, itemClass, items);
    [items sortUsingComparator:^NSComparisonResult(UIView* first, UIView* second) {
        CGFloat firstX = CGRectGetMidX([first convertRect:first.bounds toView:bar]);
        CGFloat secondX = CGRectGetMidX([second convertRect:second.bounds toView:bar]);
        return firstX < secondX ? NSOrderedAscending
                                : (firstX > secondX ? NSOrderedDescending : NSOrderedSame);
    }];

    NSInteger selectedIndex = NSNotFound;
    Ivar selectedField = class_getInstanceVariable(object_getClass(bar), "selectedIndex");
    if (selectedField) {
        // Swift.Int is pointer-sized on this arm64-only target.
        selectedIndex = *(NSInteger*)((uint8_t*)(__bridge void*)bar +
                                      ivar_getOffset(selectedField));
    }

    BOOL enabled = [BHTSettings boolForKey:@"restore_tab_labels"];
    UIView* overlay = objc_getAssociatedObject(bar, &BHTGlassTabOverlayKey);
    if (!overlay && enabled) {
        overlay = [[UIView alloc] initWithFrame:bar.bounds];
        overlay.userInteractionEnabled = NO;
        overlay.clipsToBounds = NO;
        objc_setAssociatedObject(bar, &BHTGlassTabOverlayKey, overlay,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (overlay && enabled) {
        // The selection pill can cover itemRow; render text above that sibling.
        if (overlay.superview != bar) [bar addSubview:overlay];
        overlay.frame = bar.bounds;
        if (bar.subviews.lastObject != overlay) [bar bringSubviewToFront:overlay];
    }

    NSMutableSet<UIView*>* activeLabels = [NSMutableSet new];
    for (NSUInteger index = 0; index < items.count; index++) {
        UIView* item = items[index];
        UILabel* label = objc_getAssociatedObject(item, &BHTGlassTabLabelKey);
        NSString* title = enabled ? BHTGlassTabItemTitle(item, bar) : nil;
        if (!label && title.length) {
            label = BHTCreateGlassTabLabel();
            objc_setAssociatedObject(item, &BHTGlassTabLabelKey, label,
                                     OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        if (!label) continue;
        label.text = title;
        label.textColor = (NSInteger)index == selectedIndex
                              ? (CurrentAccentColor() ?: [UIColor labelColor])
                              : [UIColor secondaryLabelColor];
        if (enabled && title.length) {
            if (label.superview != overlay) [overlay addSubview:label];
            [activeLabels addObject:label];
        }
        BHTLayoutGlassTabItem(item);
    }
    for (UIView* subview in [overlay.subviews copy]) {
        if (![activeLabels containsObject:subview]) [subview removeFromSuperview];
    }
    if (!enabled) [overlay removeFromSuperview];
}

void BHTApplyGlassTabAccent(UIView* item) {
    if (item.isAccessibilityElement) return;

    Ivar field = class_getInstanceVariable(object_getClass(item), "imageView");
    UIImageView* imageView = field ? object_getIvar(item, field) : nil;
    if (![imageView isKindOfClass:UIImageView.class]) return;

    id originalTint = objc_getAssociatedObject(imageView, &BHTGlassTabOriginalTintKey);
    UIColor* tint;
    if ([BHTSettings boolForKey:@"tab_bar_theming"]) {
        if (!originalTint) {
            objc_setAssociatedObject(imageView, &BHTGlassTabOriginalTintKey,
                                     imageView.tintColor ?: (id)NSNull.null,
                                     OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        tint = CurrentAccentColor();
    } else {
        if (!originalTint) return;
        tint = originalTint == NSNull.null ? nil : originalTint;
        objc_setAssociatedObject(imageView, &BHTGlassTabOriginalTintKey, nil,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (![imageView.tintColor isEqual:tint]) imageView.tintColor = tint;
}

static UIView* BHTGlassButtonSlots(UIView* button) {
    Class glassClass = NSClassFromString(@"XDSGlass");
    if (!glassClass) return nil;
    UIView* glass = objectIvar(button, "glassView");
    if (![glass isKindOfClass:glassClass]) {
        glass = BHTGlassAncestorOfClass(button, glassClass);
    }
    if (!glass) return nil;
    UIView* slots = objectIvar(button, "slotsContainer");
    return [slots isKindOfClass:UIView.class] && [slots isDescendantOfView:button] ? slots : nil;
}

static BOOL BHTDimGlassCanBrightenLabel(UILabel* label) {
    return label.enabled && label.tintAdjustmentMode != UIViewTintAdjustmentModeDimmed;
}

static BOOL BHTGlassLabelHasUniformColor(UILabel* label, UIColor* color) {
    NSAttributedString* text = label.attributedText;
    if (!text.length) return YES;
    NSRange range;
    UIColor* attribute = [text attribute:NSForegroundColorAttributeName
                                 atIndex:0
                   longestEffectiveRange:&range
                                 inRange:NSMakeRange(0, text.length)];
    return range.length == text.length && (!attribute || [attribute isEqual:color]);
}

static char BHTGlassButtonLabelColorsKey;

void BHTRefreshDimGlassButtonLabels(UIControl* button) {
    if (!NSClassFromString(@"UIGlassEffect")) return;

    NSMapTable<UILabel*, UIColor*>* originals = objc_getAssociatedObject(button, &BHTGlassButtonLabelColorsKey);
    UITraitCollection* traits = button.window.traitCollection;
    BOOL enabled = traits.userInterfaceStyle == UIUserInterfaceStyleDark && button.enabled &&
                   NFBLiquidGlassEnabled() && BHTDimThemeEnabled();
    UIView* slots = enabled ? BHTGlassButtonSlots(button) : nil;
    if (!slots && !originals.count) return;

    UIColor* white = UIColor.whiteColor;

    // Restore labels when a button changes material or the app replaces its slots.
    for (UILabel* label in originals.keyEnumerator.allObjects) {
        if (slots && [label isDescendantOfView:slots] && BHTDimGlassCanBrightenLabel(label)) continue;
        if (label.textColor == white && BHTGlassLabelHasUniformColor(label, white)) {
            label.textColor = [originals objectForKey:label];
        }
        [originals removeObjectForKey:label];
    }

    NSMutableArray<UIView*>* pending = [slots.subviews mutableCopy];
    while (pending.count) {
        UIView* view = pending.lastObject;
        [pending removeLastObject];
        if ([view isKindOfClass:UIControl.class]) continue;
        if (![view isKindOfClass:UILabel.class]) {
            [pending addObjectsFromArray:view.subviews];
            continue;
        }

        UILabel* label = (UILabel*)view;
        UIColor* color = label.textColor;
        if (color == white || !BHTDimGlassCanBrightenLabel(label)) continue;
        [originals removeObjectForKey:label];
        if (!BHTColorIsCloseToWhite([color resolvedColorWithTraitCollection:traits]) ||
            !BHTGlassLabelHasUniformColor(label, color)) continue;

        if (!originals) {
            originals = [NSMapTable weakToStrongObjectsMapTable];
            objc_setAssociatedObject(button, &BHTGlassButtonLabelColorsKey, originals,
                                     OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        [originals setObject:color forKey:label];
        label.textColor = white;
    }
}

void BHTRefreshDimGlassLabelForConfiguration(UILabel* label) {
    static __thread BOOL refreshing;
    if (refreshing || !label.window ||
        label.window.traitCollection.userInterfaceStyle != UIUserInterfaceStyleDark) return;

    Class buttonClass = NSClassFromString(@"XDSButton");
    if (!buttonClass) return;
    for (UIView* parent = label.superview; parent; parent = parent.superview) {
        if ([parent isKindOfClass:UIControl.class] && ![parent isKindOfClass:buttonClass]) return;
        if (![parent isKindOfClass:buttonClass]) continue;
        UIView* slots = BHTGlassButtonSlots(parent);
        if (slots && [label isDescendantOfView:slots] && BHTDimThemeEnabled() &&
            NFBLiquidGlassEnabled()) {
            refreshing = YES;
            BHTRefreshDimGlassButtonLabels((UIControl*)parent);
            refreshing = NO;
        }
        return;
    }
}

BOOL BHTIsGlassIcon(UIImageView* icon) {
    Class glassClass = NSClassFromString(@"XDSGlass");
    Class containerClass = NSClassFromString(@"XDSGlassContainer");
    Class buttonClass = NSClassFromString(@"XDSButton");
    for (UIView* parent = icon.superview; parent; parent = parent.superview) {
        if ([parent isKindOfClass:glassClass] || [parent isKindOfClass:containerClass]) return YES;
        if ([parent isKindOfClass:buttonClass]) {
            UIView* slots = BHTGlassButtonSlots(parent);
            if (slots && [icon isDescendantOfView:slots]) return YES;
        }
    }
    return NO;
}

void BHTRefreshLiquidGlassForView(UIView* view) {
    if ([view isKindOfClass:UILabel.class]) {
        BHTRefreshDimGlassLabelForConfiguration((UILabel*)view);
    }
    if (!view.window || !NFBLiquidGlassEnabled() || !BHTDimThemeEnabled() ||
        (![view isKindOfClass:UILabel.class] && ![view isKindOfClass:UIImageView.class] &&
         ![view isKindOfClass:NSClassFromString(@"TFNButton")])) return;
    Class glassClass = NSClassFromString(@"XDSGlass");
    for (UIView* parent = view.superview; parent; parent = parent.superview) {
        if ([parent isKindOfClass:glassClass]) {
            BHTUpdateDimGlass(parent);
            break;
        }
    }
}

// Keep the app's glass configuration so it can be restored after a theme change.
@interface BHTNavigationGlassEffect : NSObject
@property (nonatomic, weak) UIVisualEffectView* view;
@property (nonatomic, strong) UIVisualEffect* original;
@property (nonatomic, strong) UIVisualEffect* applied;
@end
@implementation BHTNavigationGlassEffect
@end

static char BHTNavigationGlassEffectKey;

static BOOL BHTGlassButtonInNavigation(UIView* button) {
    Class containerClass = NSClassFromString(@"XDSGlassContainer");
    Class navigationClass = NSClassFromString(@"XNAVNavigationController");
    if (!containerClass || !navigationClass) return NO;
    BOOL containerFound = NO;
    BOOL navigationFound = NO;
    for (UIResponder* responder = button; responder; responder = responder.nextResponder) {
        if ([responder isKindOfClass:containerClass]) containerFound = YES;
        if ([responder isKindOfClass:navigationClass]) navigationFound = YES;
    }
    return containerFound && navigationFound;
}

void BHTUpdateNavigationGlassButton(UIView* button) {
    BHTNavigationGlassEffect* state = objc_getAssociatedObject(button, &BHTNavigationGlassEffectKey);
    UIView* glass = objectIvar(button, "glassView");
    Class glassClass = NSClassFromString(@"XDSGlass");
    BOOL enabled = button.window && [glass isKindOfClass:glassClass] &&
                   NFBLiquidGlassEnabled() && BHTDimThemeEnabled() &&
                   button.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark &&
                   BHTGlassButtonInNavigation(button);
    UIVisualEffectView* effectView = nil;
    if (enabled && [glass respondsToSelector:@selector(contentView)]) {
        UIView* host = ((id (*)(id, SEL))objc_msgSend)(glass, @selector(contentView));
        UIView* parent = host.superview;
        // The existing foreground fix can move the host out of the effect view.
        if (parent == glass) {
            BHTDimGlassPlacement* placement = objc_getAssociatedObject(glass, &BHTDimGlassPlacementKey);
            parent = placement.originalParent;
        }
        if ([parent.superview isKindOfClass:UIVisualEffectView.class]) {
            UIVisualEffectView* candidate = (UIVisualEffectView*)parent.superview;
            if (parent == candidate.contentView &&
                [candidate.effect isKindOfClass:NSClassFromString(@"UIGlassEffect")]) effectView = candidate;
        }
    }
    if (state && (!effectView || state.view != effectView || ![state.view.effect isEqual:state.applied])) {
        if (state.view && [state.view.effect isEqual:state.applied]) state.view.effect = state.original;
        objc_setAssociatedObject(button, &BHTNavigationGlassEffectKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        state = nil;
    }
    if (!effectView || state) return;
    if (@available(iOS 26.0, *)) {
        UIGlassEffect* original = (UIGlassEffect*)effectView.effect;
        UIGlassEffect* adjusted = [original copy];
        UIColor* tint = original.tintColor;
        CGFloat r = 0, g = 0, b = 0, a = 0;
        UIColor* resolved = [tint resolvedColorWithTraitCollection:button.traitCollection];
        if (resolved && ![resolved getRed:&r green:&g blue:&b alpha:&a]) return;
        // Keep the hue of app-provided tints while lowering their brightness.
        adjusted.tintColor = tint ? [UIColor colorWithRed:r * 0.72
                                                    green:g * 0.72
                                                     blue:b * 0.72
                                                    alpha:a]
                                  : [UIColor colorWithWhite:0 alpha:0.28];
        state = [BHTNavigationGlassEffect new];
        state.view = effectView;
        state.original = original;
        effectView.effect = adjusted;
        state.applied = effectView.effect;
        objc_setAssociatedObject(button, &BHTNavigationGlassEffectKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}
