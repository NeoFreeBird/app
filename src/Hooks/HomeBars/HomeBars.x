#import "HomeBars.h"
#import <dlfcn.h>
#import <stdatomic.h>

static NSString* const kLastSelectedHomeTabKey =
    @"THFHomeTimelineContainerViewController.lastSelectedTimelineTabIdentifier";
static atomic_bool homeHasAppeared = false;
static char HomeComposerSuppressedKey;
static char ComposerSlotNativeHiddenKey;

// XNavigation.ChromeControls stores two Swift weak references.
typedef struct {
    void* navigationController;
    void* viewController;
} HomeChromeControls;

typedef void (*HomeSetChromeCollapsed)(
    bool collapsed, uint8_t bars, bool animated,
    const HomeChromeControls* controls __attribute__((swift_context))) __attribute__((swiftcall));

static void CollapseHomeTabBar(UIViewController* controller) {
    static BOOL applyingCollapse;
    static Class navigationClass;
    static HomeSetChromeCollapsed setCollapsed;
    static void (*weakInit)(void*, void*);
    static void (*weakDestroy)(void*);
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        if (![NSBundle.mainBundle.infoDictionary[@"CFBundleShortVersionString"] isEqual:@"12.55"]) {
            return;
        }
        navigationClass = NSClassFromString(@"_TtC11XNavigation20NavigationController");
        setCollapsed = (HomeSetChromeCollapsed)dlsym(
            RTLD_DEFAULT, "$s11XNavigation14ChromeControlsV12setCollapsed_2of8animatedySb_AA0B4BarsOSbtF");
        weakInit = dlsym(RTLD_DEFAULT, "swift_unknownObjectWeakInit");
        weakDestroy = dlsym(RTLD_DEFAULT, "swift_unknownObjectWeakDestroy");
    });
    UINavigationController* navigation = controller.navigationController;
    if (applyingCollapse || !navigationClass || ![navigation isKindOfClass:navigationClass] ||
        !setCollapsed || !weakInit || !weakDestroy) {
        return;
    }
    HomeChromeControls chrome;
    weakInit(&chrome.navigationController, (__bridge void*)navigation);
    weakInit(&chrome.viewController, (__bridge void*)controller);
    const uint8_t tabBar = 2; // ChromeBars.tabBar in X 12.55
    applyingCollapse = YES;
    setCollapsed(true, tabBar, false, &chrome);
    applyingCollapse = NO;
    weakDestroy(&chrome.viewController);
    weakDestroy(&chrome.navigationController);
}

static BOOL IsHomeTimelineItemsController(UIViewController* controller) {
    Protocol* homeItems = NSProtocolFromString(@"THMHomeTimelineItemsViewControllerProtocol");
    return homeItems && [controller conformsToProtocol:homeItems];
}

static void CollapseTabBarForHomePan(UIViewController* controller, UIScrollView* scrollView) {
    if (![BHTSettings boolForKey:@"keep_home_tab_bar_compact"]) {
        return;
    }
    CGPoint pan = [scrollView.panGestureRecognizer translationInView:scrollView];
    if (fabs(pan.y) > MAX(4.0, fabs(pan.x))) {
        CollapseHomeTabBar(controller);
    }
}

static void UpdateComposerSlots(UIView* view, Class slotClass) {
    if ([view isKindOfClass:slotClass]) {
        NSNumber* nativeHidden = objc_getAssociatedObject(view, &ComposerSlotNativeHiddenKey);
        view.hidden = nativeHidden ? nativeHidden.boolValue : view.hidden;
        return;
    }
    for (UIView* subview in view.subviews) {
        UpdateComposerSlots(subview, slotClass);
    }
}

static void SetHomeComposerSuppressed(UIWindow* window, BOOL suppressed) {
    if (!window || [objc_getAssociatedObject(window, &HomeComposerSuppressedKey) boolValue] == suppressed) {
        return;
    }
    objc_setAssociatedObject(window, &HomeComposerSuppressedKey, @(suppressed), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    Class slotClass = %c(_TtC13QuickComposer21QuickComposerSlotView);
    if (slotClass) {
        UpdateComposerSlots(window, slotClass);
    }
}

%hook _TtC13QuickComposer21QuickComposerSlotView

- (void)setHidden:(BOOL)hidden {
    objc_setAssociatedObject(self, &ComposerSlotNativeHiddenKey, @(hidden), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    BOOL suppress = [objc_getAssociatedObject(self.window, &HomeComposerSuppressedKey) boolValue];
    %orig(hidden || suppress || [BHTSettings boolForKey:@"hide_quick_compose"]);
}

- (void)didMoveToWindow {
    %orig;
    NSNumber* nativeHidden = objc_getAssociatedObject(self, &ComposerSlotNativeHiddenKey);
    self.hidden = nativeHidden ? nativeHidden.boolValue : self.hidden;
}

%end

%hook TFNItemsDataViewController

- (void)scrollViewDidScroll:(UIScrollView*)scrollView {
    %orig;
    if (!IsHomeTimelineItemsController(self)) {
        return;
    }
    SetHomeComposerSuppressed(scrollView.window, [BHTSettings boolForKey:@"hide_timeline_composer"]);
    if (scrollView.dragging || scrollView.decelerating) {
        CollapseTabBarForHomePan(self, scrollView);
    }
}

- (void)scrollViewDidEndDragging:(UIScrollView*)scrollView willDecelerate:(BOOL)decelerate {
    %orig;
    if (IsHomeTimelineItemsController(self)) {
        CollapseTabBarForHomePan(self, scrollView);
    }
}

%end

%hook _TtC10TFNUISwift29LegacySegmentedViewController

- (void)loadView {
    if (!atomic_load_explicit(&homeHasAppeared, memory_order_relaxed) &&
        [self.dataSource isKindOfClass:%c(_TtC32TwitterHomeFeatureImplementation35HomeTimelineContainerViewController)] &&
        [BHTSettings boolForKey:@"default_following"] &&
        [self respondsToSelector:@selector(setSelectedIndex:animated:)]) {
        [self setSelectedIndex:1 animated:NO];
    }
    %orig;
}

%end

%hook TFSAccountUserDefaults

- (id)objectForKey:(id)key {
    if ([kLastSelectedHomeTabKey isEqual:key] &&
        !atomic_load_explicit(&homeHasAppeared, memory_order_relaxed) &&
        [BHTSettings boolForKey:@"default_following"]) {
        return @"latest";
    }
    return %orig;
}

%end

// MARK: - Hide custom timelines

// The repository publishes the pinned list through this single delegate call, so
// handing it an empty array hides the tabs without touching persisted state.
%hook _TtC32TwitterHomeFeatureImplementation35HomeTimelineContainerViewController

- (void)pinnedTimelinesRepository:(id)repository
    didChangeWithPinnedTimelineModels:(NSArray*)models {
    PinnedTimelinesRepository = repository;
    if (models.count > 0) {
        LastPinnedTimelineModels = [models copy];
    }
    BOOL hide = [BHTSettings boolForKey:@"hide_custom_timelines"];

    %orig(repository, hide ? @[] : models);
    SyncHomeAddTabButton(self, hide);
}

- (id)tfn_navigationBarAccessoryView {
    id accessoryView = %orig;
    SyncHomeAddTabButton(self, [BHTSettings boolForKey:@"hide_custom_timelines"]);
    return accessoryView;
}

- (void)viewDidAppear:(BOOL)animated {
    %orig;
    atomic_store_explicit(&homeHasAppeared, true, memory_order_relaxed);
    SyncHomeAddTabButton(self, [BHTSettings boolForKey:@"hide_custom_timelines"]);
    attachNeoFreeBirdSettingsGesture((UIViewController*)self);
    SetHomeComposerSuppressed(((UIViewController*)self).viewIfLoaded.window,
                              [BHTSettings boolForKey:@"hide_timeline_composer"]);
}

- (void)viewWillDisappear:(BOOL)animated {
    SetHomeComposerSuppressed(((UIViewController*)self).viewIfLoaded.window, NO);
    %orig;
}

%end

// While hiding, the overridden pinned-tabs feature switches make the app compute
// an empty pinned list; freeze writes so it can't overwrite the real tabs.
%hook _TtC32TwitterHomeFeatureImplementation31CachedPinnedTimelinesRepository

- (void)updatePinnedTimelines:(id)timelines {
    if (!PinnedTimelinesWriteBypass && [BHTSettings boolForKey:@"hide_custom_timelines"]) {
        return;
    }

    %orig;
}

%end
