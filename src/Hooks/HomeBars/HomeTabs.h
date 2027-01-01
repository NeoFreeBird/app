#import <Foundation/Foundation.h>

@protocol NFBHomePager <NSObject>
@property (nonatomic, readonly) NSInteger selectedIndex;
@property (nonatomic, readonly) id selectedViewController;
- (void)reloadDataWithSelectingIndex:(NSInteger)index;
- (void)setSelectedIndex:(NSInteger)index animated:(BOOL)animated;
@end

@protocol NFBHomeSource <NSObject>
- (NSInteger)numberOfTabsIn:(id)pager;
- (id)segmentedViewController:(id)pager pageViewControllerAtIndex:(NSInteger)index;
- (id)activeContentViewController;
@end

// Capture the native data-source implementations before installing the hooks.
BOOL NFBPrepareHomeTabs(Class source, Class pager);

@interface NFBHomeTabs : NSObject
+ (instancetype)tabsForPager:(id)pager;
+ (void)attachToPager:(id<NFBHomePager>)pager source:(id<NFBHomeSource>)source preferFollowing:(BOOL)preferFollowing;
@property (nonatomic, readonly) BOOL filtering;
- (NSInteger)visibleCount:(NSInteger)count;
- (NSInteger)providerIndex:(NSInteger)index;
- (void)performNativeUpdate:(void (^)(void))update;
- (void)applyPinnedModels:(NSArray*)models update:(void (^)(void))update;
- (void)didSelectIndex:(NSInteger)index;
@end
