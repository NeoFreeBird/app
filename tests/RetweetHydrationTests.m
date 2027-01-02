#import "Hooks/Retweets/RetweetHydration.h"
#import <assert.h>

@interface TestStatus : NSObject <NFBRetweetStatus, NFBCanonicalStatus>
@property (nonatomic) long long statusID;
@property (nonatomic) long long retweetedStatusID;
@property (nonatomic, strong) id<NFBRetweetStatus> retweetedStatus;
@end

@implementation TestStatus
- (id<NFBCanonicalStatus>)canonicalStatus { return self; }
@end

static TestStatus* Status(long long statusID, long long originalID) {
    TestStatus* status = [TestStatus new];
    status.statusID = statusID;
    status.retweetedStatusID = originalID;
    return status;
}

int main(void) {
    @autoreleasepool {
        TestStatus* original = Status(100, 0);
        TestStatus* complete = Status(101, 100);
        complete.retweetedStatus = original;
        NSArray* unaffected = @[original, complete, Status(102, 102), Status(103, -1)];
        assert(!NFBMissingOriginalIDs(unaffected).count);

        TestStatus* first = Status(201, 100);
        TestStatus* second = Status(202, 100);
        TestStatus* unavailable = Status(203, 300);
        TestStatus* concurrent = Status(204, 400);
        NSArray* batch = @[first, second, unavailable, concurrent];
        assert(([NFBMissingOriginalIDs(batch) isEqual:@[@100, @300, @400]]));
        NFBLinkOriginals(batch, nil);
        assert(!first.retweetedStatus);
        TestStatus* existing = Status(400, 0);
        concurrent.retweetedStatus = existing;
        NFBLinkOriginals(batch, @[Status(400, 0), original]);
        assert(first.retweetedStatus == original && second.retweetedStatus == original);
        assert(!unavailable.retweetedStatus);
        assert(concurrent.retweetedStatus == existing);
        assert([NFBMissingOriginalIDs(batch) isEqual:@[@300]]);
        puts("Retweet hydration tests passed.");
    }
}
