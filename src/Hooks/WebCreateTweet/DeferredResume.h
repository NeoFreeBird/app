#import <Foundation/Foundation.h>

// Lets a task be created right away and have its request rewritten later, when it's
// resumed. The rewrite runs on its own queue, then the task is started.
typedef NSURLRequest* (^BHTDeferredRewrite)(NSURLRequest* original);

void BHTDeferResume(NSURLSessionTask* task, BHTDeferredRewrite rewrite);

// From the resume/suspend hooks. YES means the call was handled and %orig shouldn't run.
BOOL BHTHandleDeferredResume(NSURLSessionTask* task, void (^resume)(void));
BOOL BHTHandleDeferredSuspend(NSURLSessionTask* task);

BOOL BHTReplaceTaskRequest(NSURLSessionTask* task, NSURLRequest* request);
