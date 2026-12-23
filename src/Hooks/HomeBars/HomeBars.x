#import "HomeBars.h"
#import "HomeTabs.h"
#import <stdatomic.h>

static NSString* const kLastSelectedHomeTabKey =
    @"THFHomeTimelineContainerViewController.lastSelectedTimelineTabIdentifier";
static atomic_bool homeHasAppeared = false;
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
