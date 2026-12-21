#import <Foundation/Foundation.h>

@protocol NFBCanonicalStatus <NSObject>
@property (nonatomic, readonly) long long retweetedStatusID;
@end

@protocol NFBRetweetStatus <NSObject>
@property (nonatomic, readonly) long long statusID;
@property (nonatomic, readonly) id<NFBCanonicalStatus> canonicalStatus;
@property (nonatomic, strong) id<NFBRetweetStatus> retweetedStatus;
@end

// A wrapper can have a canonical original ID before isRetweet becomes true.
static long long NFBMissingOriginalID(id<NFBRetweetStatus> status) {
    if (status.retweetedStatus) return 0;
    long long originalID = status.canonicalStatus.retweetedStatusID;
    return originalID > 0 && originalID != status.statusID ? originalID : 0;
}

static NSArray<NSNumber*>* NFBMissingOriginalIDs(NSArray<id<NFBRetweetStatus>>* statuses) {
    NSMutableOrderedSet* ids = nil;
    for (id<NFBRetweetStatus> status in statuses) {
        long long originalID = NFBMissingOriginalID(status);
        if (!originalID) continue;
        if (!ids) ids = [NSMutableOrderedSet orderedSet];
        [ids addObject:@(originalID)];
    }
    return ids.array;
}

static void NFBLinkOriginals(NSArray<id<NFBRetweetStatus>>* statuses,
                             NSArray<id<NFBRetweetStatus>>* originals) {
    if (!originals.count) return;
    NSMutableDictionary* byID = [NSMutableDictionary dictionary];
    for (id<NFBRetweetStatus> original in originals) {
        byID[@(original.statusID)] = original;
    }
    for (id<NFBRetweetStatus> status in statuses) {
        long long originalID = NFBMissingOriginalID(status);
        if (!originalID) continue;
        id original = byID[@(originalID)];
        if (original) status.retweetedStatus = original;
    }
}
