#import <stdatomic.h>
#import "HomeBars.h"

static NSString* const kLastSelectedHomeTabKey =
    @"THFHomeTimelineContainerViewController.lastSelectedTimelineTabIdentifier";
static atomic_bool homeHasAppeared = false;
static __thread BOOL restoringHomeAtLaunch;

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
        (restoringHomeAtLaunch || !atomic_load_explicit(&homeHasAppeared, memory_order_relaxed)) &&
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

- (void)twitterDidFinishStarting:(id)notification {
    restoringHomeAtLaunch = YES;
    @try {
        %orig;
    } @finally {
        restoringHomeAtLaunch = NO;
    }
}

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
