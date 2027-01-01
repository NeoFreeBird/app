#import "Search.h"

typedef NS_ENUM(NSInteger, NFBSearchTab) {
    NFBSearchTabTop = 0,
    NFBSearchTabLatest = 1,
};

%hook T1SearchContainerViewControllerContext

- (id)makeSearchResultsViewControllerWithScribeContext:(id)context
                                      searchParameters:(TTSSearchResultsParameters*)parameters
                                            searchTerm:(id)term
                                           selectedTab:(NSInteger)tab
                                     tabScribeElements:(id)elements
                                        subtitleAction:(id)action
                                         onInitialLoad:(id)load {
    if (tab == NFBSearchTabTop && [BHTSettings boolForKey:@"default_latest_search"] &&
        !parameters.vertical.length && !parameters.communityId.length) {
        tab = NFBSearchTabLatest;
    }
    return %orig(context, parameters, term, tab, elements, action, load);
}

%end
