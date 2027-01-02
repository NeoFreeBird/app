#import "ImmersivePlayer.h"

void BHTRestoreVideoTimestamp(UIView* controls) {
    if (![BHTSettings boolForKey:@"restore_video_timestamp"]) return;

    Ivar modeIvar = class_getInstanceVariable([controls class], "progressLabelMode");
    if (!modeIvar) return;

    Ivar defaultAppliedIvar = class_getInstanceVariable([controls class], "hasAppliedDefaultProgressLabelMode");
    uint8_t* storage = (uint8_t*)(__bridge void*)controls;
    uint8_t* defaultApplied = defaultAppliedIvar ? storage + ivar_getOffset(defaultAppliedIvar) : NULL;
    static char restoredTimestampKey;

    if (objc_getAssociatedObject(controls, &restoredTimestampKey) &&
        (!defaultApplied || (*defaultApplied & 1))) {
        return;
    }

    storage[ivar_getOffset(modeIvar)] = ProgressLabelModeTotal;
    // Prevent the next state update from replacing our default.
    if (defaultApplied) *defaultApplied = 1;
    objc_setAssociatedObject(controls, &restoredTimestampKey, @YES,
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static const uint8_t* immersiveCardStateMetadata(void) {
    static const uint8_t* metadata;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        const void* (*getType)(const char*, size_t, const void*,
                               const void* const*) =
            dlsym(RTLD_DEFAULT, "swift_getTypeByMangledNameInEnvironment");
        if (getType) {
            const char* mangledName = "14T1TwitterSwift18ImmersiveCardStateV";
            metadata = getType(mangledName, strlen(mangledName), NULL, NULL);
        }
    });
    return metadata;
}

// Reads a Bool field through the struct's field offset vector, the same way the
// app's own compiled accesses do, so byte offsets never have to be hardcoded.
static BOOL cardStateBoolField(const uint8_t* state,
                               uint32_t fieldIndex,
                               BOOL* outValue) {
    const uint8_t* metadata = immersiveCardStateMetadata();
    if (!metadata) {
        return NO;
    }

    const uint8_t* descriptor = *(const uint8_t* const*)(metadata + 8);
    uint32_t numFields = *(const uint32_t*)(descriptor + 20);
    uint32_t offsetVectorOffset = *(const uint32_t*)(descriptor + 24);
    if (fieldIndex >= numFields || offsetVectorOffset == 0) {
        return NO;
    }

    const int32_t* fieldOffsets =
        (const int32_t*)(metadata + offsetVectorOffset * sizeof(void*));
    *outValue = state[fieldOffsets[fieldIndex]] & 1;
    return YES;
}

// Empty cases: regular = 0, repliesOpen = 1, repliesCompletelyOpen = 2,
// controlsHidden = 3, scrubbing = 4, statusExpanded = 5.
static BOOL progressLabelAlphaFromState(id pluginView, CGFloat* outAlpha) {
    Ivar stateIvar = class_getInstanceVariable([pluginView class], "state");
    if (!stateIvar) {
        return NO;
    }

    uint8_t* state =
        (uint8_t*)(__bridge void*)pluginView + ivar_getOffset(stateIvar);
    uint64_t displayModeCase = *(uint64_t*)state;
    uint8_t displayModeTag = state[8];

    BOOL visible =
        displayModeTag == 1 && (displayModeCase < 1 || displayModeCase > 3);

    if (visible) {
        BOOL panning = NO, chromeFaded = NO;
        if (cardStateBoolField(state, CardStateFieldIsPanningBetweenCards,
                               &panning) &&
            panning) {
            visible = NO;
        } else if (cardStateBoolField(state,
                                      CardStateFieldIsChromeFadedOutWhilePanning,
                                      &chromeFaded) &&
                   chromeFaded) {
            visible = NO;
        }
    }

    *outAlpha = visible ? 1.0 : 0.0;
    return YES;
}

BOOL isImmersiveCardPan(id viewController,
                        UIGestureRecognizer* gesture) {
    Ivar panIvar =
        class_getInstanceVariable([viewController class], "panRecognizer");
    return panIvar && object_getIvar(viewController, panIvar) == gesture;
}

BOOL isUpwardPan(UIGestureRecognizer* gesture) {
    if (![gesture isKindOfClass:[UIPanGestureRecognizer class]]) return NO;
    UIPanGestureRecognizer* pan = (UIPanGestureRecognizer*)gesture;
    CGPoint v = [pan velocityInView:gesture.view];
    return v.y < 0.0;
}

TAVPlayer* immersivePagePlayer(UIView* pageView) {
    Ivar playerIvar = class_getInstanceVariable([pageView class], "player");
    return playerIvar ? object_getIvar(pageView, playerIvar) : nil;
}

// timeControlStatus follows AVPlayer: 0 paused, 1 waiting to play, 2 playing.
void togglePlayback(TAVPlayer* player) {
    if (player.playbackState.timeControlStatus != 0) {
        [player pause];
    } else {
        [player playOrReplay]; // replays instead of no-oping at end of video
    }
}

// X keeps this while the sound of the videos in the timeline is on, and forgets it
// when the app goes to the background.
BOOL timelineVideosHaveSound(void) {
    Class settingsClass = objc_getClass("T1MediaAutoplaySettings");
    if (![settingsClass respondsToSelector:@selector(sharedSettings)]) {
        return NO;
    }

    id settings = ObjectForSelector(settingsClass, @selector(sharedSettings));
    SEL soundSelector = @selector(isAutoplayAudioEnabled);
    return [settings respondsToSelector:soundSelector] &&
           ((BOOL (*)(id, SEL))objc_msgSend)(settings, soundSelector);
}

// The app owns the controls' container and may replace or reparent it.
@interface BHTVideoControlsBackground : NSObject
@property (nonatomic, weak) UIView* container;
@property (nonatomic, strong) UIColor* originalColor;
@property (nonatomic, strong) UIColor* appliedColor;
@end
@implementation BHTVideoControlsBackground
@end

static char BHTVideoControlsBackgroundKey;
static __thread BOOL BHTRestoringVideoBackground;

BOOL BHTRestoringVideoControlsBackground(void) {
    return BHTRestoringVideoBackground;
}

static void BHTRestoreVideoControlsBackground(BHTVideoControlsBackground* state) {
    UIView* container = state.container;
    if (!container || ![container.backgroundColor isEqual:state.appliedColor]) return;
    BHTRestoringVideoBackground = YES;
    container.backgroundColor = state.originalColor;
    BHTRestoringVideoBackground = NO;
}

void BHTUpdateDimVideoControls(UIView* controls) {
    BHTVideoControlsBackground* state = objc_getAssociatedObject(controls, &BHTVideoControlsBackgroundKey);
    UIView* container = controls.superview;
    Class bottomBarClass = NSClassFromString(@"_TtC14T1TwitterSwift17BottomBarControls");
    BOOL inBottomBar = NO;
    if (bottomBarClass) {
        for (UIView* parent = container; parent; parent = parent.superview) {
            if ([parent isKindOfClass:bottomBarClass]) {
                inBottomBar = YES;
                break;
            }
        }
    }
    BOOL enabled = controls.window && inBottomBar && BHTDimThemeEnabled() &&
                   controls.window.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark &&
                   controls.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
    if (state && (!enabled || state.container != container)) {
        BHTRestoreVideoControlsBackground(state);
        objc_setAssociatedObject(controls, &BHTVideoControlsBackgroundKey, nil,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        state = nil;
    }
    if (!enabled || !container) return;
    if (!state) {
        state = [BHTVideoControlsBackground new];
        state.container = container;
        state.originalColor = container.backgroundColor;
        objc_setAssociatedObject(controls, &BHTVideoControlsBackgroundKey, state,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    } else if (state.appliedColor && ![container.backgroundColor isEqual:state.appliedColor]) {
        // Preserve a new app-supplied color if the player reconfigures the bar.
        state.originalColor = container.backgroundColor;
    }
    UIColor* dim = BHTDimElevatedBackgroundColor();
    if (![container.backgroundColor isEqual:dim]) container.backgroundColor = dim;
    state.appliedColor = container.backgroundColor;
}
