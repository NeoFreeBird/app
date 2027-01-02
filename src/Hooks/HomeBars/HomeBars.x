#import "HomeBars.h"
#import <dlfcn.h>
#import <stdatomic.h>
#import "HomeTabs.h"

static NSString* const kLastSelectedHomeTabKey =
    @"THFHomeTimelineContainerViewController.lastSelectedTimelineTabIdentifier";
static atomic_bool homeHasAppeared = false;
static atomic_bool savedTabIsFromLastTime = true;
static BOOL hideForYou;
static __weak UIViewController* activeHome;
static char repositoryKey;

@protocol NFBHomePinDelegate <NSObject>
- (void)pinnedTimelinesRepository:(id)repository didChangeWithPinnedTimelineModels:(NSArray*)models;
@end

// Refresh the tab container with the new setting.
void applyHideCustomTimelinesSetting(void) {
    id<NFBHomePinDelegate> home = (id)activeHome;
    id repository = objc_getAssociatedObject(home, &repositoryKey);
    if (!repository) return;
    if ([BHTSettings boolForKey:@"hide_custom_timelines"]) {
        [home pinnedTimelinesRepository:repository didChangeWithPinnedTimelineModels:@[]];
    } else if ([repository respondsToSelector:@selector(fetchPinnedTimelinesWithThrottleEnabled:)]) {
        ((void (*)(id, SEL, BOOL))objc_msgSend)(repository, @selector(fetchPinnedTimelinesWithThrottleEnabled:), NO);
    }
}

static id<NFBHomePager> HomePager(UIViewController* home) {
    for (UIViewController* child in home.childViewControllers) {
        if ([child isKindOfClass:%c(_TtC10TFNUISwift29LegacySegmentedViewController)] &&
            child.isViewLoaded && [(id)child dataSource] == home) return (id)child;
    }
    return nil;
}

static BOOL SupportsHomeTabs(Class home) {
    SEL required[] = {
        @selector(pinnedTimelinesRepository:didChangeWithPinnedTimelineModels:),
        @selector(segmentedViewController:descriptorAtIndex:),
        @selector(segmentedViewController:isPrewarmableTabAtIndex:),
        @selector(segmentedViewController:isUnreadIndicatorTabAtIndex:),
        @selector(segmentedViewController:menuForTabAtIndex:),
        @selector(segmentedViewController:shouldSelectViewControllerAtIndex:),
        @selector(segmentedViewController:didTapTabAtIndex:),
        @selector(segmentedViewController:didLongPressAtIndex:),
        @selector(segmentedViewController:willSelectViewController:atIndex:indexChanged:),
        @selector(segmentedViewController:didSelectViewController:atIndex:previousIndex:trigger:),
    };
    for (NSUInteger i = 0; i < sizeof(required) / sizeof(SEL); i++) {
        if (![home instancesRespondToSelector:required[i]]) return NO;
    }
    return NFBPrepareHomeTabs(home, %c(_TtC10TFNUISwift29LegacySegmentedViewController));
}

static void AttachHomeTabs(UIViewController* home) {
    if (!hideForYou) return;
    id pager = HomePager(home);
    if (pager && ![NFBHomeTabs tabsForPager:pager]) {
        [UIView performWithoutAnimation:^{
            BOOL preferFollowing = !atomic_load_explicit(&homeHasAppeared, memory_order_relaxed) &&
                                   [BHTSettings boolForKey:@"default_following"];
            [NFBHomeTabs attachToPager:pager source:(id)home preferFollowing:preferFollowing];
        }];
    }
}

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
    if (!hideForYou && !atomic_load_explicit(&homeHasAppeared, memory_order_relaxed) &&
        [self.dataSource isKindOfClass:%c(_TtC32TwitterHomeFeatureImplementation35HomeTimelineContainerViewController)] &&
        [BHTSettings boolForKey:@"default_following"] &&
        [self respondsToSelector:@selector(setSelectedIndex:animated:)]) {
        [self setSelectedIndex:1 animated:NO];
    }
    %orig;
}

%end

// X goes back to the tab it saved, but only once Home has appeared. Save Following
// in its place the first time X asks. A tap on a tab is saved too, and counts more.
%hook TFSAccountUserDefaults

- (id)objectForKey:(id)key {
    if ([kLastSelectedHomeTabKey isEqual:key] && atomic_exchange(&savedTabIsFromLastTime, false) &&
        [BHTSettings boolForKey:@"default_following"]) {
        [(id)self setObject:@"latest" forKey:key];
    }
    return %orig;
}

- (void)setObject:(id)object forKey:(id)key {
    if ([kLastSelectedHomeTabKey isEqual:key]) {
        atomic_store(&savedTabIsFromLastTime, false);
    }
    %orig;
}

%end

// MARK: - Hide custom timelines

// The repository publishes the pinned list through this single delegate call, so
// handing it an empty array hides the tabs without touching persisted state.
%hook _TtC32TwitterHomeFeatureImplementation35HomeTimelineContainerViewController

- (void)pinnedTimelinesRepository:(id)repository
    didChangeWithPinnedTimelineModels:(NSArray*)models {
    objc_setAssociatedObject(self, &repositoryKey, repository, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    BOOL hide = [BHTSettings boolForKey:@"hide_custom_timelines"];

    NSArray* displayed = hide ? @[] : models;
    NFBHomeTabs* tabs = hideForYou ? [NFBHomeTabs tabsForPager:HomePager((id)self)] : nil;
    if (tabs) {
        [UIView performWithoutAnimation:^{
            [tabs applyPinnedModels:displayed
                             update:^{
                                 %orig(repository, displayed);
                             }];
        }];
    } else {
        %orig(repository, displayed);
    }
    SyncHomeAddTabButton(self, hide);
}

- (id)tfn_navigationBarAccessoryView {
    id accessoryView = %orig;
    SyncHomeAddTabButton(self, [BHTSettings boolForKey:@"hide_custom_timelines"]);
    return accessoryView;
}

- (void)viewDidAppear:(BOOL)animated {
    %orig;
    activeHome = (id)self;
    AttachHomeTabs((id)self);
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
    if ([BHTSettings boolForKey:@"hide_custom_timelines"]) {
        return;
    }

    %orig;
}

%end

// MARK: - Hide For You

%group NFBHideForYou
%hook _TtC32TwitterHomeFeatureImplementation35HomeTimelineContainerViewController

- (void)viewDidLoad {
    // Finish native launch restoration before exposing a shorter list.
    %orig;
    AttachHomeTabs((id)self);
}

- (NSInteger)numberOfTabsIn:(id)pager {
    NSInteger count = %orig;
    NFBHomeTabs* tabs = [NFBHomeTabs tabsForPager:pager];
    return tabs ? [tabs visibleCount:count] : count;
}

- (id)segmentedViewController:(id)pager pageViewControllerAtIndex:(NSInteger)index {
    NFBHomeTabs* tabs = [NFBHomeTabs tabsForPager:pager];
    if (!tabs.filtering) return %orig;
    NSInteger real = [tabs providerIndex:index];
    if (real == NSNotFound) real = [tabs providerIndex:0];
    return real == NSNotFound ? nil : %orig(pager, real);
}

- (id)segmentedViewController:(id)pager descriptorAtIndex:(NSInteger)index {
    NFBHomeTabs* tabs = [NFBHomeTabs tabsForPager:pager];
    if (!tabs.filtering) return %orig;
    NSInteger real = [tabs providerIndex:index];
    if (real == NSNotFound) real = [tabs providerIndex:0];
    return real == NSNotFound ? nil : %orig(pager, real);
}

- (BOOL)segmentedViewController:(id)pager isPrewarmableTabAtIndex:(NSInteger)index {
    NFBHomeTabs* tabs = [NFBHomeTabs tabsForPager:pager];
    if (!tabs.filtering) return %orig;
    NSInteger real = [tabs providerIndex:index];
    if (real == NSNotFound) return NO;
    return %orig(pager, real);
}

- (BOOL)segmentedViewController:(id)pager isUnreadIndicatorTabAtIndex:(NSInteger)index {
    NFBHomeTabs* tabs = [NFBHomeTabs tabsForPager:pager];
    if (!tabs.filtering) return %orig;
    NSInteger real = [tabs providerIndex:index];
    if (real == NSNotFound) return NO;
    return %orig(pager, real);
}

- (id)segmentedViewController:(id)pager menuForTabAtIndex:(NSInteger)index {
    NFBHomeTabs* tabs = [NFBHomeTabs tabsForPager:pager];
    if (!tabs.filtering) return %orig;
    NSInteger real = [tabs providerIndex:index];
    return real == NSNotFound ? nil : %orig(pager, real);
}

- (BOOL)segmentedViewController:(id)pager shouldSelectViewControllerAtIndex:(NSInteger)index {
    NFBHomeTabs* tabs = [NFBHomeTabs tabsForPager:pager];
    if (!tabs.filtering) return %orig;
    NSInteger real = [tabs providerIndex:index];
    if (real == NSNotFound) return NO;
    return %orig(pager, real);
}

- (void)segmentedViewController:(id<NFBHomePager>)pager didTapTabAtIndex:(NSInteger)index {
    NFBHomeTabs* tabs = [NFBHomeTabs tabsForPager:pager];
    if (!tabs.filtering) {
        %orig;
        return;
    }
    NSInteger real = [tabs providerIndex:index];
    if (real == NSNotFound) return;
    // Stop the app from processing stale indices after a tap
    NSInteger selected = pager.selectedIndex;
    if (index != selected && real == selected) return;
    if (index == selected && real != selected) {
        [UIView performWithoutAnimation:^{
            [tabs performNativeUpdate:^{
                if (real == pager.selectedIndex) %orig(pager, real);
            }];
        }];
        return;
    }
    %orig(pager, real);
}

- (void)segmentedViewController:(id)pager didLongPressAtIndex:(NSInteger)index {
    NFBHomeTabs* tabs = [NFBHomeTabs tabsForPager:pager];
    if (!tabs.filtering) {
        %orig;
        return;
    }
    NSInteger real = [tabs providerIndex:index];
    if (real != NSNotFound) %orig(pager, real);
}

- (void)segmentedViewController:(id)pager willSelectViewController:(id)controller atIndex:(NSInteger)index indexChanged:(BOOL)changed {
    NFBHomeTabs* tabs = [NFBHomeTabs tabsForPager:pager];
    if (!tabs.filtering) {
        %orig;
        return;
    }
    NSInteger real = [tabs providerIndex:index];
    if (real != NSNotFound) %orig(pager, controller, real, changed);
}

- (void)segmentedViewController:(id)pager didSelectViewController:(id)controller atIndex:(NSInteger)index previousIndex:(NSInteger)previous trigger:(NSInteger)trigger {
    NFBHomeTabs* tabs = [NFBHomeTabs tabsForPager:pager];
    if (!tabs.filtering) {
        %orig;
        return;
    }
    NSInteger real = [tabs providerIndex:index];
    if (real == NSNotFound) return;
    NSInteger old = [tabs providerIndex:previous];
    %orig(pager, controller, real, old == NSNotFound ? real : old, trigger);
    [tabs didSelectIndex:index];
}

%end
%end

    %ctor {
    @autoreleasepool {
        hideForYou = [BHTSettings boolForKey:@"hide_for_you"] &&
                     SupportsHomeTabs(%c(_TtC32TwitterHomeFeatureImplementation35HomeTimelineContainerViewController));
        %init;
        if (hideForYou) {
            %init(NFBHideForYou);
        }
    }
}
