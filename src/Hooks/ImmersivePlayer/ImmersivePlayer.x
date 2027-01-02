#import "ImmersivePlayer.h"

// MARK: - Immersive Player Timestamp

%hook _TtC14T1TwitterSwift17VideoControlsView

- (void)layoutSubviews {
    BHTRestoreVideoTimestamp((UIView*)self);
    %orig;
    BHTUpdateDimVideoControls((UIView*)self);
}

- (void)didMoveToSuperview {
    BHTRestoreVideoTimestamp((UIView*)self);
    %orig;
    BHTUpdateDimVideoControls((UIView*)self);
}

- (void)didMoveToWindow {
    BHTRestoreVideoTimestamp((UIView*)self);
    %orig;
    BHTUpdateDimVideoControls((UIView*)self);
}

- (void)traitCollectionDidChange:(UITraitCollection*)previousTraits {
    %orig;
    BHTUpdateDimVideoControls((UIView*)self);
}

%end

%hook _TtC14T1TwitterSwift24ImmersivePiPDropZoneView
- (void)didMoveToWindow {
    %orig;
    if ([BHTSettings boolForKey:@"disable_video_docking"]) {
        self.hidden = true;
        self.alpha = 0.0;
        self.userInteractionEnabled = false;
        for (UIView* subview in self.subviews) {
            subview.hidden = true;
            subview.alpha = 0.0;
            subview.userInteractionEnabled = false;
        }
    }
}

%end

%hook T1ImmersiveViewController

- (BOOL)isCurrentCardDockEligible {
    if ([BHTSettings boolForKey:@"disable_video_docking"]) {
        return NO;
    }

    return %orig;
}

%end

// MARK: - Start Muted

static char soundDecidedKey;

%hook T1ImmersiveFullscreenHandler

// X calls this only for a video that comes back from picture in picture, which
// should go on with or without sound as it did there.
- (void)setInitiallyMuted:(BOOL)muted {
    %orig;
    objc_setAssociatedObject(self, &soundDecidedKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

- (id)makeImmersiveViewController {
    if ([BHTSettings boolForKey:@"mute_fullscreen_videos"] &&
        !objc_getAssociatedObject(self, &soundDecidedKey) && !timelineVideosHaveSound()) {
        [self setInitiallyMuted:YES];
    }

    return %orig;
}

%end

// MARK: - Disable Immersive Feed Scrolling

%hook T1ImmersiveViewController

- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer*)gesture {
    if ([BHTSettings boolForKey:@"disable_immersive_scroll"] &&
        isImmersiveCardPan(self, gesture)) {
        if (isUpwardPan(gesture)) {
            return NO;
        }
        return YES;
    }

    return %orig;
}

- (BOOL)allowsUpwardSwipeToDismiss {
    if ([BHTSettings boolForKey:@"disable_immersive_scroll"]) {
        return NO;
    }

    return %orig;
}

- (void)handlePan:(UIPanGestureRecognizer*)pan {
    if ([BHTSettings boolForKey:@"disable_immersive_scroll"]) {
        CGPoint v = [pan velocityInView:self.view];
        if (v.y < 0.0) {
            return;
        }
    }

    %orig(pan);
}

%end

%hook T1ImmersiveViewControllerV2

- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer*)gesture {
    if ([BHTSettings boolForKey:@"disable_immersive_scroll"] &&
        isImmersiveCardPan(self, gesture)) {
        if (isUpwardPan(gesture)) {
            return NO;
        }
        return YES;
    }

    return %orig;
}

- (BOOL)allowsUpwardSwipeToDismiss {
    if ([BHTSettings boolForKey:@"disable_immersive_scroll"]) {
        return NO;
    }

    return %orig;
}

- (void)handlePan:(UIPanGestureRecognizer*)pan {
    if ([BHTSettings boolForKey:@"disable_immersive_scroll"]) {
        CGPoint v = [pan velocityInView:self.view];
        if (v.y < 0.0) {
            return;
        }
    }

    %orig(pan);
}

%end

// MARK: - Tap to Play/Pause

%hook _TtC14T1TwitterSwift17ImmersiveCardView

- (void)didMoveToWindow {
    %orig;

    if (!self.window || objc_getAssociatedObject(self, kBHTTwoFingerTapKey)) {
        return;
    }

    UITapGestureRecognizer* tap = [[UITapGestureRecognizer alloc]
        initWithTarget:self
                action:@selector(bht_handleTwoFingerTap:)];
    tap.numberOfTouchesRequired = 2;
    tap.numberOfTapsRequired = 1;
    [self addGestureRecognizer:tap];

    objc_setAssociatedObject(self, kBHTTwoFingerTapKey, tap,
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

%new
- (void)bht_handleTwoFingerTap:(UITapGestureRecognizer*)tap {
    if (![BHTSettings boolForKey:@"tap_to_pause"]) {
        return;
    }

    __block UIView* pageView = nil;
    EnumerateSubviewsRecursively(self, ^(UIView* view) {
        if (!pageView &&
            [view isKindOfClass:%c(_TtC14T1TwitterSwift22ImmersiveVideoPageView)]) {
            pageView = view;
        }
    });

    TAVPlayer* player = pageView ? immersivePagePlayer(pageView) : nil;
    if (!player) {
        return;
    }

    BOOL wasPlaying = player.playbackState.timeControlStatus != 0;
    togglePlayback(player);

    [self setPausedByUser:wasPlaying];
}

%end
