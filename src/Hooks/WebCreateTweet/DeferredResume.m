#import "DeferredResume.h"
#import <objc/runtime.h>

@interface BHTPendingResume : NSObject
@property (nonatomic, copy) BHTDeferredRewrite rewrite;
@property (nonatomic, copy) void (^resume)(void);
@property (nonatomic, assign) BOOL running;
@property (nonatomic, assign) BOOL done;
@property (nonatomic, assign) BOOL wantsResume;
@end

@implementation BHTPendingResume
@end

static const void* PendingResumeKey = &PendingResumeKey;

static dispatch_queue_t rewriteQueue(void) {
    static dispatch_queue_t queue;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        queue = dispatch_queue_create("com.nfb.deferred-rewrite", DISPATCH_QUEUE_SERIAL);
    });
    return queue;
}

void BHTDeferResume(NSURLSessionTask* task, BHTDeferredRewrite rewrite) {
    if (!task || !rewrite || objc_getAssociatedObject(task, PendingResumeKey)) {
        return;
    }
    BHTPendingResume* pending = [BHTPendingResume new];
    pending.rewrite = rewrite;
    objc_setAssociatedObject(task, PendingResumeKey, pending, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

BOOL BHTReplaceTaskRequest(NSURLSessionTask* task, NSURLRequest* request) {
    @try {
        [task setValue:request forKey:@"originalRequest"];
        [task setValue:request forKey:@"currentRequest"];
    } @catch (__unused NSException* exception) {
        return NO;
    }
    return task.currentRequest == request;
}

BOOL BHTHandleDeferredResume(NSURLSessionTask* task, void (^resume)(void)) {
    BHTPendingResume* pending = objc_getAssociatedObject(task, PendingResumeKey);
    if (!pending) {
        return NO;
    }
    BHTDeferredRewrite rewrite;
    @synchronized(pending) {
        if (pending.done) {
            return NO;
        }
        pending.wantsResume = YES;
        pending.resume = pending.resume ?: resume;
        if (pending.running) {
            return YES;
        }
        pending.running = YES;
        rewrite = pending.rewrite;
        pending.rewrite = nil;
    }

    dispatch_async(rewriteQueue(), ^{
        if (task.state == NSURLSessionTaskStateSuspended) {
            NSURLRequest* outgoing = rewrite(task.originalRequest);
            if (outgoing && task.state == NSURLSessionTaskStateSuspended) {
                BHTReplaceTaskRequest(task, outgoing);
            }
        }
        void (^start)(void);
        @synchronized(pending) {
            pending.done = YES;
            start = pending.wantsResume ? pending.resume : nil;
            pending.resume = nil;
        }
        // cancelled while we were waiting
        if (start && task.state == NSURLSessionTaskStateSuspended) {
            start();
        }
    });
    return YES;
}

BOOL BHTHandleDeferredSuspend(NSURLSessionTask* task) {
    BHTPendingResume* pending = objc_getAssociatedObject(task, PendingResumeKey);
    if (!pending) {
        return NO;
    }
    @synchronized(pending) {
        if (pending.done) {
            return NO;
        }
        // never actually resumed, so just forget the pending resume
        pending.wantsResume = NO;
        return YES;
    }
}
