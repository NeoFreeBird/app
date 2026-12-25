#import "Headers/T1Headers.h"
#import "RetweetHydration.h"

@protocol NFBStatusLookupResult <NSObject>
@property (nonatomic, readonly) NSArray* first;
@property (nonatomic, readonly) NSArray* second;
@end

@interface TFNTwitterAccountModel (NFBRetweets)
- (void)_lookupLegacyStatusesForIDs:(NSArray*)ids
                         enforceQoS:(BOOL)enforceQoS
                         completion:(void (^)(id<NFBStatusLookupResult>))completion;
@end

%hook TFNTwitterAccountModel

- (void)_hydrateAdditionalTweetReferences:(NSArray*)statuses
                               enforceQoS:(BOOL)enforceQoS
                               completion:(void (^)(NSArray*))completion {
    NSArray* ids = NFBMissingOriginalIDs(statuses);
    if (!ids.count || !completion ||
        ![self respondsToSelector:@selector(_lookupLegacyStatusesForIDs:enforceQoS:completion:)]) {
        %orig;
        return;
    }

    // Use the same nonrecursive batch lookup as native quote hydration. Link
    // originals first so the native pass can also resolve quotes inside them.
    TFNTwitterAccountModel* model = self;
    [model _lookupLegacyStatusesForIDs:ids
                            enforceQoS:enforceQoS
                            completion:^(id<NFBStatusLookupResult> result) {
                                NFBLinkOriginals(statuses, result.first);
                                NSArray* transactions = result.second;
                                void (^finish)(NSArray*) = ^(NSArray* nativeTransactions) {
                                    completion(transactions.count ? [transactions arrayByAddingObjectsFromArray:nativeTransactions ?: @[]]
                                                                  : nativeTransactions);
                                };
                                (&%orig)(model, _cmd, statuses, enforceQoS, finish);
                            }];
}

%end

// TFNTwitterAccount's fetchStatusWithID:source:responseBlock: uses source 0
// for local then remote, 1 for local only, and 2 to bypass the local model.
typedef NS_ENUM(NSUInteger, NFBStatusSource) {
    NFBStatusSourceLocalThenRemote = 0,
    NFBStatusSourceRemote = 2,
};

%hook TFNTwitterAccount

- (void)lookUpStatusForID:(long long)statusID
                   source:(NSUInteger)source
          completionBlock:(void (^)(id<NFBRetweetStatus>))completion {
    if (!completion || source != NFBStatusSourceLocalThenRemote) {
        %orig;
        return;
    }

    TFNTwitterAccount* account = self;
    void (^resolve)(id<NFBRetweetStatus>) = ^(id<NFBRetweetStatus> status) {
        long long originalID = NFBMissingOriginalID(status);
        if (!originalID) {
            completion(status);
            return;
        }

        void (^finish)(id<NFBRetweetStatus>) = ^(id<NFBRetweetStatus> original) {
            if (original.statusID == originalID && NFBMissingOriginalID(status) == originalID) {
                status.retweetedStatus = original;
            }
            completion(status);
        };
        (&%orig)(account, _cmd, originalID, NFBStatusSourceRemote, finish);
    };
    %orig(statusID, source, resolve);
}

%end
