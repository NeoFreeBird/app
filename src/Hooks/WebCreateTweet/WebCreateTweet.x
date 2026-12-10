#import "WebCreateTweet.h"
#import "../HookHelpers.h"
#import "DeferredResume.h"
#import "TweetResponse.h"

%hook T1WebViewController
- (id)initWithRootURL:(NSURL*)rootURL
                      account:(id)account
           shouldAuthenticate:(BOOL)shouldAuthenticate
    shouldPresentAsNativePage:(BOOL)shouldPresentAsNativePage
                 sourceStatus:(id)sourceStatus
              scribeComponent:(id)scribeComponent
             scribeParameters:(id)scribeParameters {
    NSDictionary* session = shouldAuthenticate ? BHTCachedWebSessionForAccount(account) : nil;
    if (!session) {
        return %orig;
    }

    self = %orig(rootURL, account, NO, shouldPresentAsNativePage, sourceStatus, scribeComponent,
                     scribeParameters);
    if (self) {
        BHTRememberWebViewSession(self, session);
    }
    return self;
}

// Every web view goes through here, store web cookies so that we don't have a miss
- (void)_t1_sharedInitWithRootURL:(id)rootURL
                          account:(id)account
                     sourceStatus:(id)sourceStatus
                  scribeComponent:(id)scribeComponent
                 scribeParameters:(id)scribeParameters {
    %orig;
    BHTCaptureWebViewSession(self, account);
}

// Called from -loadView with the configuration the webview is about to be created with.
- (id)updateConfiguration:(id)configuration {
    id result = %orig;
    BHTSeedCookieLoginConfiguration(self, configuration, result);
    return result;
}

%end

%hook _TtC14T1TwitterSwift26PreloadedWebviewController
- (id)updateConfiguration:(id)configuration {
    id result = %orig;
    BHTSeedCookieLoginConfiguration(self, configuration, result);
    return result;
}
%end

%hook WKWebView
- (WKNavigation*)loadRequest:(NSURLRequest*)request {
    NSURLRequest* effective = BHTPrepareCookieLoginLoad(self, request);
    return effective ? %orig(effective) : nil;
}
%end

// Adapt web mutation responses before TNL hands them to the native GraphQL decoder.
%hook TNLResponseInfo

- (instancetype)initWithFinalURLRequest:(NSURLRequest*)request
                            URLResponse:(NSURLResponse*)response
                                 source:(NSInteger)source
                                   data:(NSData*)data
                     temporarySavedFile:(id)temporarySavedFile {
    return %orig(request, response, source, BHTAdaptWebTweetResponse(data, request.URL), temporarySavedFile);
}

%end

%hook NSURLSessionTask
- (void)resume {
    BHTPrepareWebTaskForResume(self);
    if (!BHTHandleDeferredResume(self, ^{ %orig; })) {
        %orig;
    }
}

- (void)suspend {
    if (!BHTHandleDeferredSuspend(self)) {
        %orig;
    }
}
%end

%hook NSURLSession

- (NSURLSessionDataTask*)dataTaskWithRequest:(NSURLRequest*)request {
    BOOL shouldWait = NO;
    NSMutableURLRequest* outgoing = BHTWebRequestFromNativeSend(request, &shouldWait);
    NSURLSessionDataTask* task = %orig(outgoing ?: request);
    if (shouldWait) {
        BHTDeferWebRewrite(task, request);
    }
    BHTWatchCreateTweetTask(task, outgoing);
    return task;
}

- (NSURLSessionDataTask*)dataTaskWithRequest:(NSURLRequest*)request
                           completionHandler:(id)completionHandler {
    BOOL shouldWait = NO;
    NSMutableURLRequest* outgoing = BHTWebRequestFromNativeSend(request, &shouldWait);
    NSURLSessionDataTask* task = %orig(outgoing ?: request, completionHandler);
    if (shouldWait) {
        BHTDeferWebRewrite(task, request);
    }
    BHTWatchCreateTweetTask(task, outgoing);
    return task;
}

- (NSURLSessionDataTask*)dataTaskWithRequest:(NSURLRequest*)request
                                    delegate:(id)delegate {
    BOOL shouldWait = NO;
    NSMutableURLRequest* outgoing = BHTWebRequestFromNativeSend(request, &shouldWait);
    NSURLSessionDataTask* task = %orig(outgoing ?: request, delegate);
    if (shouldWait) {
        BHTDeferWebRewrite(task, request);
    }
    BHTWatchCreateTweetTask(task, outgoing);
    return task;
}

- (NSURLSessionDataTask*)dataTaskWithRequest:(NSURLRequest*)request
                                    delegate:(id)delegate
                               delegateQueue:(NSOperationQueue*)delegateQueue {
    BOOL shouldWait = NO;
    NSMutableURLRequest* outgoing = BHTWebRequestFromNativeSend(request, &shouldWait);
    NSURLSessionDataTask* task = %orig(outgoing ?: request, delegate, delegateQueue);
    if (shouldWait) {
        BHTDeferWebRewrite(task, request);
    }
    BHTWatchCreateTweetTask(task, outgoing);
    return task;
}

- (NSURLSessionUploadTask*)uploadTaskWithRequest:(NSURLRequest*)request fromData:(NSData*)bodyData {
    BOOL shouldWait = NO;
    NSMutableURLRequest* outgoing = BHTWebRequestFromNativeSend(request, &shouldWait);
    NSURLSessionUploadTask* task = %orig(outgoing ?: request, bodyData);
    if (shouldWait) {
        BHTDeferWebRewrite(task, request);
    }
    BHTWatchCreateTweetTask(task, outgoing);
    return task;
}

- (NSURLSessionUploadTask*)uploadTaskWithRequest:(NSURLRequest*)request fromFile:(NSURL*)fileURL {
    BOOL shouldWait = NO;
    NSMutableURLRequest* outgoing = BHTWebRequestFromNativeSend(request, &shouldWait);
    NSURLSessionUploadTask* task = %orig(outgoing ?: request, fileURL);
    if (shouldWait) {
        BHTDeferWebRewrite(task, request);
    }
    BHTWatchCreateTweetTask(task, outgoing);
    return task;
}

- (NSURLSessionUploadTask*)uploadTaskWithStreamedRequest:(NSURLRequest*)request {
    BOOL shouldWait = NO;
    NSMutableURLRequest* outgoing = BHTWebRequestFromNativeSend(request, &shouldWait);
    NSURLSessionUploadTask* task = %orig(outgoing ?: request);
    if (shouldWait) {
        BHTDeferWebRewrite(task, request);
    }
    BHTWatchCreateTweetTask(task, outgoing);
    return task;
}

%end
