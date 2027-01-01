#import "Ads.h"

%hook TFNTwitterStatus

- (_Bool)isCardHidden {
    return ([BHTSettings boolForKey:@"hide_promoted"] && [self isPromoted])
               ? true
               : %orig;
}

%end

// MARK: - Immersive video feed

// The vertical video feed keeps its own card list and never goes through
// TFNItemsDataViewController, so promoted cards are dropped from that list
// before they become pages.

%hook T1ImmersiveViewController

- (void)viewWillLayoutSubviews {
    RemovePromotedImmersiveCards(self);
    %orig;
}

- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer*)gesture {
    if ([gesture isKindOfClass:UIPanGestureRecognizer.class]) {
        RemovePromotedImmersiveCards(self);
    }
    return %orig;
}

%end

%hook _TtC14T1TwitterSwift28ImmersiveTimelineCoordinator

- (void)googleAdManagerDidCacheAdWithNotification:(NSNotification*)notification {
    if (![BHTSettings boolForKey:@"hide_promoted"]) {
        %orig;
    }
}

%end
