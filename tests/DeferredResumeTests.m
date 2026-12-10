#import <assert.h>
#import "Hooks/WebCreateTweet/DeferredResume.h"

static NSMutableArray<NSURLRequest*>* sent;

@interface RecordingProtocol : NSURLProtocol
@end

@implementation RecordingProtocol
+ (BOOL)canInitWithRequest:(NSURLRequest*)request {
    return YES;
}
+ (NSURLRequest*)canonicalRequestForRequest:(NSURLRequest*)request {
    return request;
}
- (void)startLoading {
    @synchronized(sent) {
        [sent addObject:self.request];
    }
    NSHTTPURLResponse* response = [[NSHTTPURLResponse alloc] initWithURL:self.request.URL statusCode:200 HTTPVersion:nil headerFields:nil];
    [self.client URLProtocol:self didReceiveResponse:response cacheStoragePolicy:NSURLCacheStorageNotAllowed];
    [self.client URLProtocolDidFinishLoading:self];
}
- (void)stopLoading {
}
@end

static NSURLRequest* slowRewrite(NSURLRequest* original) {
    [NSThread sleepForTimeInterval:1];
    NSMutableURLRequest* request = [original mutableCopy];
    [request setValue:@"xtid" forHTTPHeaderField:@"x-client-transaction-id"];
    return request;
}

static void waitFor(dispatch_semaphore_t semaphore) {
    assert(!dispatch_semaphore_wait(semaphore, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC)));
}

int main(void) {
    @autoreleasepool {
        sent = [NSMutableArray array];
        NSURLSessionConfiguration* config = [NSURLSessionConfiguration ephemeralSessionConfiguration];
        config.protocolClasses = @[[RecordingProtocol class]];
        NSURLSession* session = [NSURLSession sessionWithConfiguration:config];
        NSURL* url = [NSURL URLWithString:@"https://api.x.com/1.1/account/settings.json"];

        // The network queue stays free while the rewrite waits, and the rewritten request is the one sent.
        dispatch_queue_t networkQueue = dispatch_queue_create("network", DISPATCH_QUEUE_SERIAL);
        dispatch_semaphore_t done = dispatch_semaphore_create(0);
        CFAbsoluteTime start = CFAbsoluteTimeGetCurrent();
        dispatch_async(networkQueue, ^{
            NSURLSessionDataTask* task = [session dataTaskWithURL:url
                                                completionHandler:^(NSData* d, NSURLResponse* r, NSError* e) {
                                                    dispatch_semaphore_signal(done);
                                                }];
            BHTDeferResume(task, ^NSURLRequest*(NSURLRequest* original) { return slowRewrite(original); });
            assert(BHTHandleDeferredResume(task, ^{ [task resume]; }));
        });
        dispatch_sync(networkQueue, ^{});
        assert(CFAbsoluteTimeGetCurrent() - start < 0.2);
        waitFor(done);
        assert(sent.count == 1);
        assert([[sent[0] valueForHTTPHeaderField:@"x-client-transaction-id"] isEqualToString:@"xtid"]);

        // Cancelling while the rewrite waits means nothing is sent.
        NSURLSessionDataTask* cancelled = [session dataTaskWithURL:url
                                                 completionHandler:^(NSData* d, NSURLResponse* r, NSError* e) {
                                                     assert(e.code == NSURLErrorCancelled);
                                                     dispatch_semaphore_signal(done);
                                                 }];
        BHTDeferResume(cancelled, ^NSURLRequest*(NSURLRequest* original) { return slowRewrite(original); });
        BHTHandleDeferredResume(cancelled, ^{ [cancelled resume]; });
        [cancelled cancel];
        waitFor(done);
        [NSThread sleepForTimeInterval:1.2];
        assert(sent.count == 1);

        NSLog(@"Deferred resume regression checks passed");
    }
    return 0;
}
