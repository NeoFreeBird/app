#import "HomeTabs.h"
#import <objc/message.h>
#import <objc/runtime.h>

static NSInteger (*originalCount)(id, SEL, id);
static id (*originalPage)(id, SEL, id, NSInteger);
static char tabsKey;

BOOL NFBPrepareHomeTabs(Class source, Class pager) {
    Method count = class_getInstanceMethod(source, @selector(numberOfTabsIn:));
    Method page = class_getInstanceMethod(source, @selector(segmentedViewController:pageViewControllerAtIndex:));
    if (!count || !page || ![source instancesRespondToSelector:@selector(activeContentViewController)] ||
        ![pager instancesRespondToSelector:@selector(selectedIndex)] ||
        ![pager instancesRespondToSelector:@selector(selectedViewController)] ||
        ![pager instancesRespondToSelector:@selector(setSelectedIndex:animated:)] ||
        ![pager instancesRespondToSelector:@selector(reloadDataWithSelectingIndex:)]) return NO;

    originalCount = (void*)method_getImplementation(count);
    originalPage = (void*)method_getImplementation(page);
    return YES;
}

static id ReadObject(id object, SEL getter) {
    Method method = class_getInstanceMethod(object_getClass(object), getter);
    if (!method || method_getTypeEncoding(method)[0] != '@') return nil;
    return ((id (*)(id, SEL))objc_msgSend)(object, getter);
}

static NSString* PinID(id page) {
    id key = ReadObject(ReadObject(page, @selector(pinnedTimeline)), @selector(identifier));
    return [key isKindOfClass:NSString.class] && [key length] ? key : nil;
}

@implementation NFBHomeTabs {
    __weak id<NFBHomeSource> _source;
    __weak id<NFBHomePager> _pager;
    NSInteger _count;
    NSInteger _hidden;
    NSInteger _following;
    BOOL _updating;
    BOOL _refreshQueued;
    BOOL _checkingSelection;
    BOOL _preferFollowing;
    NSArray<NSString*>* _pinIDs;
}

+ (instancetype)tabsForPager:(id)pager {
    return objc_getAssociatedObject(pager, &tabsKey);
}

+ (void)attachToPager:(id<NFBHomePager>)pager source:(id<NFBHomeSource>)source preferFollowing:(BOOL)preferFollowing {
    if (!pager || !source || [self tabsForPager:pager]) return;
    NFBHomeTabs* tabs = [self new];
    tabs->_source = source;
    tabs->_pager = pager;
    tabs->_preferFollowing = preferFollowing;
    tabs->_hidden = NSNotFound;
    objc_setAssociatedObject(pager, &tabsKey, tabs, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [tabs performNativeUpdate:nil];
}

- (NSInteger)nativeCount {
    id source = _source;
    id pager = _pager;
    return source && pager ? originalCount(source, @selector(numberOfTabsIn:), pager) : 0;
}

- (id)pageAt:(NSInteger)index {
    id source = _source;
    id pager = _pager;
    if (!source || !pager || index < 0 || index >= self.nativeCount) return nil;
    return originalPage(source, @selector(segmentedViewController:pageViewControllerAtIndex:), pager, index);
}

- (BOOL)filtering {
    return _hidden != NSNotFound;
}

- (void)identifyTabs {
    NSInteger count = self.nativeCount;
    _count = count;
    if (count < 2) return;
    NSInteger hidden = NSNotFound, following = NSNotFound;
    id owner = nil;
    for (NSInteger i = 0; i < MIN(count, 4); i++) {
        id page = [self pageAt:i];
        if (PinID(page)) break;
        id timeline = ReadObject(page, @selector(timeline));
        id account = ReadObject(timeline, @selector(account));
        if (!account) continue;
        if (owner && owner != account) return;
        owner = account;
        if (timeline == ReadObject(account, @selector(homeTimeline)) ||
            timeline == ReadObject(account, @selector(homeTopicFilteredTimeline)) ||
            timeline == ReadObject(account, @selector(homeCountryFilteredTimeline))) {
            if (hidden != NSNotFound) return;
            hidden = i;
        }
        if (timeline == ReadObject(account, @selector(homeLatestTimeline)) ||
            timeline == ReadObject(account, @selector(homeRankedFollowingTimeline))) {
            if (following != NSNotFound) return;
            following = i;
        }
        if (hidden == following && hidden != NSNotFound) return;
    }
    if (hidden == NSNotFound || following == NSNotFound || self.nativeCount != count) return;
    _following = following;
    _hidden = hidden;
}

- (NSInteger)visibleIndex:(NSInteger)real {
    if (real < 0 || real >= _count || real == _hidden) return NSNotFound;
    return real - (real > _hidden);
}

// Make sure the home tab container doesn't go out of sync. This caused
// a lot of crashes when I tried to stop this previously, but based off my testing
// requiring restarts for "Hide Pinned Timelines" and "Hide For You" seems
// to properly tell X what the new tab count is.
- (void)queueRefresh {
    if (_refreshQueued || _updating) return;
    _refreshQueued = YES;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!self->_refreshQueued) return;
        self->_refreshQueued = NO;
        if (self->_pager && self.nativeCount != self->_count) {
            self->_pinIDs = nil;
            [self performNativeUpdate:nil];
        }
    });
}

- (NSInteger)visibleCount:(NSInteger)count {
    // The first Home load can have no pages until the account is ready.
    if (count != _count) [self queueRefresh];
    if (!self.filtering) return count;
    if (!_updating && !_checkingSelection) {
        _checkingSelection = YES;
        dispatch_async(dispatch_get_main_queue(), ^{
            self->_checkingSelection = NO;
        });
    }
    return count > 1 && _hidden < count ? count - 1 : count;
}

- (NSInteger)providerIndex:(NSInteger)index {
    if (!self.filtering) return index;
    NSInteger count = self.nativeCount;
    if (count != _count) [self queueRefresh];
    if (index < 0 || index >= count) return NSNotFound;
    NSInteger real = index + (count > 1 && index >= _hidden);
    return real < count ? real : NSNotFound;
}

// Pin controllers and their models may be recreated during a reload.
- (NSInteger)indexOfPin:(NSString*)identifier {
    if (!identifier) return NSNotFound;
    NSUInteger offset = [_pinIDs indexOfObject:identifier];
    if (offset < _pinIDs.count && _pinIDs.count <= (NSUInteger)_count) {
        NSInteger candidate = _count - (NSInteger)_pinIDs.count + (NSInteger)offset;
        if ([identifier isEqual:PinID([self pageAt:candidate])]) return [self visibleIndex:candidate];
    }
    for (NSInteger i = 0; i < _count; i++) {
        if (i != _hidden && [identifier isEqual:PinID([self pageAt:i])]) return [self visibleIndex:i];
    }
    return NSNotFound;
}

- (BOOL)hasPinnedIDs:(NSArray<NSString*>*)keys {
    if (!keys || !self.filtering || _updating || self.nativeCount != _count) return NO;
    if (_pinIDs) return [_pinIDs isEqualToArray:keys];

    NSInteger start = MAX(_hidden, _following) + 1;
    if (_count - start != (NSInteger)keys.count) return NO;
    for (NSInteger i = start; i < _count; i++) {
        if (![keys[i - start] isEqual:PinID([self pageAt:i])]) return NO;
    }
    return YES;
}

- (void)applyPinnedModels:(NSArray*)models update:(void (^)(void))update {
    NSMutableArray* keys = [NSMutableArray arrayWithCapacity:models.count];
    for (id model in models) {
        id key = ReadObject(model, @selector(identifier));
        if (![key isKindOfClass:NSString.class] || ![key length]) {
            keys = nil;
            break;
        }
        [keys addObject:[key copy]];
    }
    BOOL unchanged = [self hasPinnedIDs:keys];
    _pinIDs = [keys copy];
    if (unchanged) {
        if (update) update();
        return;
    }
    [self performNativeUpdate:update];
}

// Feed the Swift pager everything it needs to know about the native tab container. 
// Prevents crashes since I no longer am trying to fight against the Swift container with Objective-C.
- (void)performNativeUpdate:(void (^)(void))update {
    id<NFBHomePager> pager = _pager;
    if (_updating || !pager) {
        if (update) update();
        return;
    }
    _updating = YES;
    _checkingSelection = NO;
    _refreshQueued = NO;
    NSInteger previous = [self providerIndex:pager.selectedIndex];
    NSInteger count = self.nativeCount;
    BOOL valid = previous >= 0 && previous < count;
    NSString* pin = valid && self.filtering ? [PinID(pager.selectedViewController) copy] : nil;
    if (self.filtering) {
        _hidden = NSNotFound;
        if (count > 0) {
            NSInteger fallback = _following < count ? _following : 0;
            [pager reloadDataWithSelectingIndex:valid ? previous : fallback];
        }
    }
    if (update) update();
    [self identifyTabs];
    if (self.filtering) {
        NSInteger target = [self visibleIndex:pager.selectedIndex];
        if (pin && ![pin isEqual:PinID([self pageAt:pager.selectedIndex])]) {
            target = [self indexOfPin:pin];
        }
        if (_preferFollowing || target == NSNotFound) target = [self visibleIndex:_following];
        _preferFollowing = NO;
        if (self.nativeCount == _count) {
            [pager reloadDataWithSelectingIndex:target];
        } else {
            _hidden = NSNotFound;
        }
    }
    _updating = NO;
}

- (void)didSelectIndex:(NSInteger)index {
    if (!_checkingSelection || !self.filtering || _updating || _refreshQueued) return;
    _checkingSelection = NO;
    id page = [_source activeContentViewController];
    NSString* pin = PinID(page);
    NSInteger target = NSNotFound;
    if (pin) {
        target = [self indexOfPin:pin];
    } else {
        id timeline = ReadObject(page, @selector(timeline));
        if (timeline && timeline == ReadObject([self pageAt:_following], @selector(timeline))) {
            target = [self visibleIndex:_following];
        }
    }
    if (target != NSNotFound && target != index && self.nativeCount == _count) {
        _updating = YES;
        [_pager setSelectedIndex:target animated:NO];
        _updating = NO;
    }
}

@end
