#import "WebCreateTweetInternal.h"

static const void* WebPostingUIDKey = &WebPostingUIDKey;
static const void* CreateTweetWatcherKey = &CreateTweetWatcherKey;
static const void* CreateTweetRequestKey = &CreateTweetRequestKey;
static const void* WebPreparationPendingKey = &WebPreparationPendingKey;

// MARK: - Request transform

static BOOL isCreateTweetURL(NSURL* url) {
    return url && ([url.path hasSuffix:@"/CreateTweet"] ||
                   [url.path hasSuffix:@"/CreateNoteTweet"]);
}

static BOOL isAccountURL(NSURL* url) { return url && ([url.path containsString:@"/1.1/account"] || [url.path containsString:@"/1.1/users/"]); }

static BOOL isPeriscopeAuthURL(NSURL* url) {
    NSString* path = url.path ?: @"";
    return [path hasSuffix:@"/oauth/authenticate_periscope"] ||
           [path hasSuffix:@"/oauth/authenticate_periscope.json"];
}

static BOOL isMuteURL(NSURL* url) { return url && [url.path containsString:@"/1.1/mutes"]; }

static BOOL isGrokURL(NSURL* url) { return url && [url.path containsString:@"/2/grok"]; }

static BOOL isTonMediaURL(NSURL* url) {
    return [url.host.lowercaseString isEqualToString:@"ton.x.com"] &&
           [url.path hasPrefix:@"/i/ton/data/xchat_media/"];
}

static BOOL isTonMediaDownload(NSURLRequest* request) {
    NSString* method = request.HTTPMethod.uppercaseString;
    return isTonMediaURL(request.URL) &&
           ([method isEqualToString:@"GET"] || [method isEqualToString:@"HEAD"]);
}

// These paths need to go through the web path, otherwise AppAttest kicks in
static BOOL isWriteRequest(NSURL* url) {
    return isCreateTweetURL(url) || isAccountURL(url) || isPeriscopeAuthURL(url) ||
           isMuteURL(url) || isGrokURL(url) || isTonMediaURL(url);
}

static NSURL* webEquivalentURL(NSURL* url) {
    if (!isWriteRequest(url)) {
        return url;
    }

    NSURLComponents* c = [NSURLComponents componentsWithURL:url resolvingAgainstBaseURL:NO];
    if (c && [url.path hasSuffix:@"/CreateNoteTweet"]) {
        c.host = @"x.com";
        c.path = BHTCreateNoteTweetPath();
        return c.URL ?: url;
    }
    if (c && isPeriscopeAuthURL(url)) {
        c.host = @"x.com";
        c.path = @"/i/api/1.1/oauth/authenticate_periscope.json";
        return c.URL ?: url;
    }
    if (c && isMuteURL(url)) {
        c.host = @"x.com";
        c.path = [@"/i/api" stringByAppendingString:[c.path substringFromIndex:[c.path rangeOfString:@"/1.1/mutes"].location]];
        return c.URL ?: url;
    }
    NSString* path = c.path ?: @"";
    if (c && [path containsString:@"/graphql/"]) {
        c.host = @"x.com";
        if (![path hasPrefix:@"/i/api/"]) {
            NSRange g = [path rangeOfString:@"/graphql/"];
            c.path = [@"/i/api" stringByAppendingString:[path substringFromIndex:g.location]];
        }
        return c.URL ?: url;
    }
    return url;
}

// The queryId sits in the request path: .../graphql/<queryId>/CreateTweet
static NSString* queryIDFromCreateTweetURL(NSURL* url) {
    NSArray<NSString*>* components = url.path.pathComponents;
    if (components.count >= 2 && [components.lastObject isEqualToString:@"CreateTweet"]) {
        return components[components.count - 2];
    }
    return nil;
}

// The native request signs with OAuth: oauth_token="<userID>-<secret>".
static NSString* postingUserIDFromRequest(NSURLRequest* request) {
    NSString* auth = [request valueForHTTPHeaderField:@"Authorization"];
    if (![auth isKindOfClass:[NSString class]]) {
        return nil;
    }
    NSRange marker = [auth rangeOfString:@"oauth_token=\""];
    if (marker.location == NSNotFound) {
        return nil;
    }
    NSString* rest = [auth substringFromIndex:NSMaxRange(marker)];
    NSRange endQuote = [rest rangeOfString:@"\""];
    if (endQuote.location == NSNotFound) {
        return nil;
    }
    NSString* token = [rest substringToIndex:endQuote.location];
    NSRange dash = [token rangeOfString:@"-"];
    return dash.location != NSNotFound ? [token substringToIndex:dash.location] : nil;
}

static void setWebSessionCookies(NSMutableURLRequest* request, NSString* authToken,
                                 NSString* ct0, NSString* userID) {
    request.HTTPShouldHandleCookies = NO;
    NSMutableArray<NSString*>* cookiePairs = [NSMutableArray array];
    if (authToken.length) {
        [cookiePairs addObject:[NSString stringWithFormat:@"auth_token=%@", authToken]];
    }
    if (ct0.length) {
        [cookiePairs addObject:[NSString stringWithFormat:@"ct0=%@", ct0]];
    }
    if (userID.length) {
        [cookiePairs addObject:[NSString stringWithFormat:@"twid=u%%3D%@", userID]];
    }
    [request setValue:[cookiePairs componentsJoinedByString:@"; "] forHTTPHeaderField:@"Cookie"];
}

// Replace the (invalid, placeholder) native OAuth with the web session's cookie auth.
static void applyWebAuth(NSMutableURLRequest* request, NSString* authToken, NSString* ct0,
                         NSString* userID) {
    BOOL isWrite = isWriteRequest(request.URL);
    NSArray<NSString*>* headersToStrip = isWrite
                                             ? @[
                                                   @"Authorization", @"X-Twitter-Client-DeviceID", @"X-Twitter-Client-Version",
                                                   @"X-Twitter-Client", @"X-Twitter-API-Version", @"X-Twitter-Client-Limit-Ad-Tracking",
                                                   @"X-B3-TraceId", @"Timezone", @"kdt", @"X-Client-UUID", @"Host"
                                               ]
                                             : @[@"Authorization", @"X-B3-TraceId", @"Host"];
    for (NSString* header in headersToStrip) {
        [request setValue:nil forHTTPHeaderField:header];
    }

    // Reads present the app bearer (native timeline semantics); the write presents the
    // web bearer its transaction id is minted for.
    [request setValue:isWrite ? WebClientBearer : NativeClientBearer forHTTPHeaderField:@"authorization"];
    if (isWrite) {
        [request setValue:@"OAuth2Session" forHTTPHeaderField:@"x-twitter-auth-type"];
        [request setValue:@"yes" forHTTPHeaderField:@"x-twitter-active-user"];
        if ([request.URL.host isEqualToString:@"api.twitter.com"]) {
            NSURLComponents* c = [NSURLComponents componentsWithURL:request.URL resolvingAgainstBaseURL:NO];
            c.host = @"api.x.com";
            request.URL = c.URL;
        }
    }
    if (ct0.length) {
        [request setValue:ct0 forHTTPHeaderField:@"x-csrf-token"];
    }

    setWebSessionCookies(request, authToken, ct0, userID);
}

// Check if the request is using native OAuth, so that it can be replaced
static BOOL requestUsesNativeOAuth(NSURLRequest* request) {
    NSString* auth = [request valueForHTTPHeaderField:@"Authorization"]
                         ?: [request valueForHTTPHeaderField:@"authorization"];
    return [auth isKindOfClass:[NSString class]] && [auth containsString:@"oauth_token="];
}

// TON's web upload sends a binary body with session cookies
static NSMutableURLRequest* tonUploadRequestWithWebSession(NSURLRequest* request) {
    NSURL* url = request.URL;
    if (![url.scheme.lowercaseString isEqualToString:@"https"] ||
        (url.port && url.port.integerValue != 443) ||
        ![request.HTTPMethod.uppercaseString isEqualToString:@"POST"] ||
        !requestUsesNativeOAuth(request)) {
        return nil;
    }

    NSString* userID = postingUserIDFromRequest(request);
    NSDictionary* session = BHTCachedWebSessionForUserID(userID);
    if (!session) {
        return nil;
    }

    NSMutableURLRequest* outgoing = [request mutableCopy];
    [outgoing setValue:nil forHTTPHeaderField:@"Authorization"];
    [outgoing setValue:nil forHTTPHeaderField:@"x-twitter-auth-type"];
    [outgoing setValue:nil forHTTPHeaderField:@"x-csrf-token"];
    setWebSessionCookies(outgoing, session[@"auth_token"], session[@"ct0"], userID);
    return outgoing;
}

NSMutableURLRequest* BHTWebRequestFromNativeSend(NSURLRequest* request) {
    NSURL* url = request.URL;
    if (!url) {
        return nil;
    }
    if (isTonMediaURL(url) && !isTonMediaDownload(request)) {
        return tonUploadRequestWithWebSession(request);
    }

    BOOL isCreateTweet = isCreateTweetURL(url);
    BOOL createTweetReroute = isCreateTweet && BHTNativeCreateTweetInterceptEnabled();

    NSString* postingUserID = postingUserIDFromRequest(request);
    BOOL tonCredentialInjection = isTonMediaURL(url);
    BOOL nativeOAuth = requestUsesNativeOAuth(request);
    if (postingUserID.length == 0 && (nativeOAuth || tonCredentialInjection)) {
        postingUserID = BHTCurrentWebUserID();
    }
    BOOL cookieReplication = nativeOAuth && isCookieLoginUserID(postingUserID);

    if (!createTweetReroute && !cookieReplication && !tonCredentialInjection) {
        return nil;
    }
    if (postingUserID.length == 0) {
        return nil;
    }

    if (isCreateTweet) {
        NSString* queryID = queryIDFromCreateTweetURL(url);
        BHTUpdateCreateTweetQueryID(queryID);
    }

    BHTHarvestSharedCookies();

    NSString *authToken = nil, *ct0 = nil;
    if (!BHTResolveWebCredentials(postingUserID, &authToken, &ct0)) {
        if (isCreateTweet && ![NSThread isMainThread]) {
            NSLog(@"[NeoFreeBird] CreateTweet web preparation failed: session cookies unavailable; sign in again if retrying does not help.");
        }
        return nil;
    }

    NSMutableURLRequest* outgoing = [request mutableCopy];

    outgoing.URL = webEquivalentURL(outgoing.URL);
    if (isPeriscopeAuthURL(outgoing.URL)) {
        outgoing.HTTPMethod = @"GET";
        outgoing.HTTPBody = nil;
    }
    applyWebAuth(outgoing, authToken, ct0, postingUserID);

    // Web writes are routed to the web endpoint and carry a transaction id; reads
    // stay native and never need one.
    NSString* token = isWriteRequest(outgoing.URL) ? BHTTransactionIDForRequest(outgoing) : nil;
    if (token.length) {
        [outgoing setValue:token forHTTPHeaderField:@"x-client-transaction-id"];
    } else if (isCreateTweet) {
        if (![NSThread isMainThread]) {
            NSLog(@"[NeoFreeBird] CreateTweet web preparation failed: transaction ID helper is not ready.");
            BHTResetWebSessionHelper();
        }
        return nil;
    }

    if (isCreateTweet) {
        objc_setAssociatedObject(outgoing, WebPostingUIDKey, postingUserID,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return outgoing;
}

// MARK: - Task watcher

// Native clients can use delegate delivery instead of completion blocks. Observe
// just this task's response while forwarding every callback to its original owner.
@interface CreateTweetResponseDelegate : NSObject <NSURLSessionDataDelegate>
@property (nonatomic, strong) id originalDelegate;
@property (nonatomic, weak) id sessionDelegate;
@property (nonatomic, strong) NSMutableData* responseData;
@property (nonatomic, assign) BOOL responseTooLarge;
@end

@implementation CreateTweetResponseDelegate
- (BOOL)respondsToSelector:(SEL)selector {
    return [super respondsToSelector:selector] || [self.originalDelegate respondsToSelector:selector];
}

- (id)forwardingTargetForSelector:(SEL)selector {
    return [self.originalDelegate respondsToSelector:selector] ? self.originalDelegate : [super forwardingTargetForSelector:selector];
}

- (void)URLSession:(NSURLSession*)session dataTask:(NSURLSessionDataTask*)task didReceiveData:(NSData*)data {
    if (!self.responseTooLarge) {
        if (!self.responseData) self.responseData = [NSMutableData data];
        if (self.responseData.length + data.length <= 1024 * 1024) {
            [self.responseData appendData:data];
        } else {
            self.responseTooLarge = YES;
            self.responseData = nil;
        }
    }
    SEL selector = @selector(URLSession:dataTask:didReceiveData:);
    id<NSURLSessionDataDelegate> target = [self.originalDelegate respondsToSelector:selector] ? self.originalDelegate : self.sessionDelegate;
    if ([target respondsToSelector:selector]) [target URLSession:session dataTask:task didReceiveData:data];
}

- (void)URLSession:(NSURLSession*)session task:(NSURLSessionTask*)task didCompleteWithError:(NSError*)error {
    BHTProcessWebTaskResult(task, self.responseData, task.response);
    self.responseData = nil;
    SEL selector = @selector(URLSession:task:didCompleteWithError:);
    id<NSURLSessionTaskDelegate> target = [self.originalDelegate respondsToSelector:selector] ? self.originalDelegate : self.sessionDelegate;
    if ([target respondsToSelector:selector]) [target URLSession:session task:task didCompleteWithError:error];
}
@end

@interface CreateTweetWatcher : NSObject
@property (nonatomic, copy) NSString* userID;
@property (nonatomic, copy) NSURLRequest* request;
@end

@implementation CreateTweetWatcher
- (void)observeValueForKeyPath:(NSString*)keyPath
                      ofObject:(id)object
                        change:(__unused NSDictionary*)change
                       context:(__unused void*)context {
    NSURLSessionTask* task = object;
    if (![keyPath isEqualToString:@"state"] || task.state != NSURLSessionTaskStateCompleted) {
        return;
    }

    CreateTweetWatcher* keepAlive = self; // survive detaching our own retainer below
    @try {
        [task removeObserver:self forKeyPath:@"state"];
    } @catch (__unused NSException* exception) {
    }
    objc_setAssociatedObject(task, CreateTweetWatcherKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);

    BHTProcessWebResponse(keepAlive.userID, keepAlive.request, task.response, nil);
}
@end

void BHTWatchCreateTweetTask(id task, NSURLRequest* request, id sessionDelegate) {
    if (![task isKindOfClass:[NSURLSessionTask class]]) return;
    NSURLSessionTask* sessionTask = task;
    if (isCreateTweetURL(sessionTask.originalRequest.URL) && ![sessionTask.delegate isKindOfClass:[CreateTweetResponseDelegate class]]) {
        CreateTweetResponseDelegate* observer = [CreateTweetResponseDelegate new];
        observer.originalDelegate = sessionTask.delegate;
        observer.sessionDelegate = sessionDelegate;
        sessionTask.delegate = observer;
    }
    NSString* userID = objc_getAssociatedObject(request, WebPostingUIDKey);
    if (userID.length == 0) {
        return;
    }
    CreateTweetWatcher* watcher = [CreateTweetWatcher new];
    watcher.userID = userID;
    watcher.request = request;
    objc_setAssociatedObject(task, CreateTweetRequestKey, request, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(task, CreateTweetWatcherKey, watcher, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    @try {
        [task addObserver:watcher
               forKeyPath:@"state"
                  options:NSKeyValueObservingOptionNew
                  context:NULL];
    } @catch (__unused NSException* exception) {
    }
}

void BHTProcessWebTaskResult(NSURLSessionTask* task, NSData* data, NSURLResponse* response) {
    NSURLRequest* request = objc_getAssociatedObject(task, CreateTweetRequestKey);
    NSString* userID = objc_getAssociatedObject(request, WebPostingUIDKey);
    if (userID.length) BHTProcessWebResponse(userID, request, response, data);
}

static BOOL replaceTaskRequest(NSURLSessionTask* task, NSURLRequest* request) {
    @try {
        [task setValue:request forKey:@"originalRequest"];
        [task setValue:request forKey:@"currentRequest"];
    } @catch (__unused NSException* exception) {
        return NO;
    }
    return task.currentRequest == request;
}

BOOL BHTPrepareWebTaskForResume(NSURLSessionTask* task) {
    NSURLRequest* request = task.currentRequest ?: task.originalRequest;
    NSString* userID = postingUserIDFromRequest(request);
    BOOL needsWebPost = isCreateTweetURL(request.URL) && requestUsesNativeOAuth(request) &&
                        (BHTNativeCreateTweetInterceptEnabled() || isCookieLoginUserID(userID));
    if (task.state == NSURLSessionTaskStateSuspended && needsWebPost) {
        @synchronized(task) {
            if (objc_getAssociatedObject(task, WebPreparationPendingKey)) return NO;
            objc_setAssociatedObject(task, WebPreparationPendingKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        // Main-thread task creation cannot wait for WebKit or a fresh ct0. Finish
        // preparation off-thread before allowing this task to reach the network.
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            NSMutableURLRequest* outgoing = BHTWebRequestFromNativeSend(request);
            if (task.state != NSURLSessionTaskStateSuspended) return;
            if (outgoing && replaceTaskRequest(task, outgoing)) {
                BHTWatchCreateTweetTask(task, outgoing, nil);
            } else {
                NSLog(@"[NeoFreeBird] Cancelled unprepared CreateTweet instead of sending native OAuth. Retry after the web session is ready.");
                [task cancel];
            }
            objc_setAssociatedObject(task, WebPreparationPendingKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            [task resume];
        });
        return NO;
    }
    BOOL tonMediaDownload = isTonMediaDownload(request);
    BOOL grokOAuthRequest = isGrokURL(request.URL) && requestUsesNativeOAuth(request);
    if (task.state == NSURLSessionTaskStateSuspended && (tonMediaDownload || grokOAuthRequest)) {
        NSMutableURLRequest* outgoing = BHTWebRequestFromNativeSend(request);
        if (outgoing) {
            replaceTaskRequest(task, outgoing);
        }
    }
    return YES;
}
