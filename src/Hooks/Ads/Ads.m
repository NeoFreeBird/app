#import "Ads.h"

// Timeline items are removed from the section data before it reaches the data
// view controller, so no empty cells or gaps are left behind. This covers every
// timeline surface (home, profile, search, conversations) regardless of whether
// it renders through a table view or the newer diffable collection view path.

// Promoted trends and event summary heroes (the image ads at the top of
// explore) carry their promotion in the Swift-side `promotedContent` stored
// property, which isn't always reflected in the scribe item.
static BOOL ItemHasPromotedContent(id item) {
    Ivar promotedIvar =
        class_getInstanceVariable([item class], "promotedContent");
    return promotedIvar && object_getIvar(item, promotedIvar) != nil;
}

static BOOL ScribeItemIsPromoted(id item) {
    if (![item respondsToSelector:@selector(scribeItem)]) {
        return NO;
    }

    NSDictionary* scribeItem = [item performSelector:@selector(scribeItem)];
    return [scribeItem isKindOfClass:[NSDictionary class]] &&
           scribeItem[@"promoted_id"] != nil;
}

static BOOL ShouldHideItem(id item, NSString* location) {
    item = unwrapDataViewItem(item);
    NSString* className = NSStringFromClass([item classForCoder]);

    if ([BHTSettings boolForKey:@"hide_promoted"]) {
        // Treat the model's promotion flag as authoritative. The concrete
        // status-item class has changed across app versions, so don't gate
        // this check on a runtime class name.
        if (StatusItemIsPromoted(item)) {
            return YES;
        }

        BOOL isExplorePromotion =
            [className isEqualToString:@"TwitterURT.URTTimelineTrendViewModel"] ||
            [className
                isEqualToString:@"TwitterURT.URTTimelineEventSummaryViewModel"];
        if (isExplorePromotion &&
            (ScribeItemIsPromoted(item) || ItemHasPromotedContent(item))) {
            return YES;
        }

        if ([className
                isEqualToString:@"TwitterURT.URTTimelineGoogleNativeAdViewModel"]) {
            return YES;
        }
    }

    if ([BHTSettings boolForKey:@"hide_premium_offer"]) {
        if ([className
                isEqualToString:@"TwitterURT.URTTimelineMessageItemViewModel"]) {
            return YES;
        }
    }

    if ([BHTSettings boolForKey:@"hide_trend_videos"] &&
        [location isEqualToString:@"OTHER"]) {
        if ([className
                isEqualToString:@"T1TwitterSwift.URTTimelineCarouselViewModel"]) {
            return YES;
        }
    }

    return NO;
}

BOOL StatusItemIsPromoted(id item) {
    SEL isPromoted = @selector(isPromoted);
    if ([item respondsToSelector:isPromoted] && [item isPromoted]) {
        return YES;
    }

    Ivar statusIvar = class_getInstanceVariable([item class], "status");
    if (!statusIvar) {
        return NO;
    }

    TFNTwitterStatus* status = object_getIvar(item, statusIvar);
    return [status respondsToSelector:@selector(isPromoted)] && status.isPromoted;
}

NSArray* FilteredSections(TFNItemsDataViewController* dataViewController,
                          NSArray* sections) {
    if (!([BHTSettings boolForKey:@"hide_promoted"] ||
          [BHTSettings boolForKey:@"hide_premium_offer"] ||
          [BHTSettings boolForKey:@"hide_trend_videos"])) {
        return sections;
    }

    NSString* location =
        [dataViewController respondsToSelector:@selector(adDisplayLocation)]
            ? dataViewController.adDisplayLocation
            : nil;

    BOOL modified = NO;
    NSMutableArray* filteredSections =
        [NSMutableArray arrayWithCapacity:sections.count];

    for (id section in sections) {
        if (![section isKindOfClass:[NSArray class]]) {
            [filteredSections addObject:section];
            continue;
        }

        NSArray* items = section;
        NSUInteger count = items.count;
        NSMutableIndexSet* removed = [NSMutableIndexSet indexSet];

        for (NSUInteger i = 0; i < count; i++) {
            if (ShouldHideItem(items[i], location)) {
                [removed addIndex:i];
            }
        }

        if (removed.count == 0) {
            [filteredSections addObject:section];
            continue;
        }

        MarkEmptiedModuleChrome(items, removed);

        NSMutableArray* keptItems = [items mutableCopy];
        [keptItems removeObjectsAtIndexes:removed];
        modified = YES;

        if (keptItems.count > 0) {
            [filteredSections addObject:keptItems];
        }
    }

    return modified ? filteredSections : sections;
}

@protocol ImmersiveAdItem
- (BOOL)isAdsVideoCard;
- (id)promotedContent;
@end

BOOL ImmersiveCardIsPromoted(id card) {
    if ([card isKindOfClass:objc_getClass("_TtC14T1TwitterSwift36ImmersiveGoogleNativeAdCardViewModel")]) {
        return YES;
    }

    Ivar itemIvar =
        class_getInstanceVariable([card class], "statusItemViewModel");
    id item = itemIvar ? object_getIvar(card, itemIvar) : nil;
    if (!item) return NO;
    return StatusItemIsPromoted(item) || ScribeItemIsPromoted(item) ||
           ([item respondsToSelector:@selector(promotedContent)] &&
            [item promotedContent] != nil) ||
           ([item respondsToSelector:@selector(isAdsVideoCard)] &&
            [item isAdsVideoCard]);
}

void RemovePromotedImmersiveCards(id viewController) {
    if (![BHTSettings boolForKey:@"hide_promoted"]) return;

    Ivar coordinatorIvar =
        class_getInstanceVariable([viewController class], "timelineCoordinator");
    id coordinator =
        coordinatorIvar ? object_getIvar(viewController, coordinatorIvar) : nil;
    if (!coordinator) return;

    FilterImmersiveArray(coordinator, "feedItems", ImmersiveCardIsPromoted);
    FilterImmersiveArray(coordinator, "items", ImmersiveCardIsPromoted);
}
