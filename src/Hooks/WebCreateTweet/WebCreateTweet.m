#import "DeferredResume.h"
#import "WebCreateTweetInternal.h"

static const void* WebPostingUIDKey = &WebPostingUIDKey;
static const void* CreateTweetWatcherKey = &CreateTweetWatcherKey;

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
    if (c && isCreateTweetURL(url)) {
        c.host = @"x.com";
        c.path = [url.path hasSuffix:@"/CreateNoteTweet"] ? BHTCreateNoteTweetPath()
                                                          : BHTCreateTweetPath();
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

// The native app posts {"variables":"<json string>","features":"<json string>"} (gzip).
// X's web endpoint now wants the web format: plain JSON with real objects and a queryId.
static NSData* nfbGunzip(NSData* data) {
    const unsigned char* b = (const unsigned char*)data.bytes;
    if (data.length > 18 && b[0] == 0x1f && b[1] == 0x8b && b[2] == 8 && b[3] == 0) {
        NSData* raw = [data subdataWithRange:NSMakeRange(10, data.length - 18)];
        if (@available(iOS 13.0, *)) {
            return [raw decompressedDataUsingAlgorithm:NSDataCompressionAlgorithmZlib error:nil];
        }
        return nil;
    }
    return data;
}

static void nfbNormalizeCreateTweetBody(NSMutableURLRequest* request) {
    NSData* body = request.HTTPBody;
    if (body.length == 0) return;
    NSData* plain = nfbGunzip(body);
    if (plain.length == 0) return;
    id parsed = [NSJSONSerialization JSONObjectWithData:plain options:0 error:nil];
    if (![parsed isKindOfClass:[NSDictionary class]]) return;
    NSMutableDictionary* dict = [(NSDictionary*)parsed mutableCopy];
    BOOL changed = plain != body;
    for (NSString* key in @[@"variables", @"features", @"fieldToggles"]) {
        id value = dict[key];
        if (![value isKindOfClass:[NSString class]]) continue;
        id inner = [NSJSONSerialization JSONObjectWithData:[(NSString*)value dataUsingEncoding:NSUTF8StringEncoding]
                                                   options:0
                                                     error:nil];
        if ([inner isKindOfClass:[NSDictionary class]]) {
            dict[key] = inner;
            changed = YES;
        }
    }
    // The web mutation declares Relay "provided variables" the native app never sends.
    id variables = dict[@"variables"];
    if ([variables isKindOfClass:[NSDictionary class]]) {
        NSMutableDictionary* merged = [(NSDictionary*)variables mutableCopy];
        for (NSString* name in @[@"__relay_internal__pv__xclientsfeaturesappviewerisloggedinrelayprovider"]) {
            if (!merged[name]) {
                merged[name] = @YES;
                changed = YES;
            }
        }
        // Provided variables X's web mutation currently declares; false switches the optional
        // extras off. More are learned at runtime (see the send diagnostic).
        for (NSString* suffix in @[@"xclientsfeaturestweetliveeventpostcontextliveeventpostcontextenabledrelayprovider",
                                   @"xclientsfeaturestweetcomponentspostctapostctafetchenabledrelayprovider",
                                   @"xclientsfeaturestweetsportspostcontextenabledrelayprovider",
                                   @"replydownvoteenabledrelayprovider",
                                   @"xclientsfeaturestweetcomponentsgrokanalyzepostrelayprovider",
                                   @"xclientsfeaturestranslationnoteautotranslationenabledrelayprovider",
                                   @"xclientsfeaturestranslationgroktranslatedpostenabledrelayprovider"]) {
            NSString* name = [@"__relay_internal__pv__" stringByAppendingString:suffix];
            if (!merged[name]) {
                merged[name] = @NO;
                changed = YES;
            }
        }
        // Names learned from earlier rejected posts (see the send diagnostic).
        for (NSString* name in [[NSUserDefaults standardUserDefaults] arrayForKey:@"nfb_relay_vars"] ?: @[]) {
            if ([name isKindOfClass:[NSString class]] && !merged[name]) {
                merged[name] = @NO;
                changed = YES;
            }
        }
        dict[@"variables"] = merged;
    }
    if (!dict[@"queryId"]) {
        NSArray<NSString*>* parts = request.URL.pathComponents;
        if (parts.count >= 2) {
            dict[@"queryId"] = parts[parts.count - 2];
            changed = YES;
        }
    }
    if (!changed) return;
    NSData* out = [NSJSONSerialization dataWithJSONObject:dict options:0 error:nil];
    if (out.length == 0) return;
    request.HTTPBody = out;
    [request setValue:nil forHTTPHeaderField:@"Content-Encoding"];
    [request setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    [request setValue:[NSString stringWithFormat:@"%lu", (unsigned long)out.length] forHTTPHeaderField:@"Content-Length"];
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

NSMutableURLRequest* BHTWebRequestFromNativeSend(NSURLRequest* request, BOOL* shouldWait) {
    if ([NSURLProtocol propertyForKey:@"NFBReplay" inRequest:request]) {
        return nil;
    }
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

    BHTHarvestSharedCookies();

    NSString *authToken = nil, *ct0 = nil;
    BOOL credentials = shouldWait ? BHTCachedWebCredentials(postingUserID, &authToken, &ct0, shouldWait)
                                  : BHTResolveWebCredentials(postingUserID, &authToken, &ct0);
    if (!credentials) {
        if (isCreateTweet && !(shouldWait && *shouldWait)) {
            BHTShowSendDiagnostic(@"No web credentials (cookies) found for this account.");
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
    if (isCreateTweet) {
        nfbNormalizeCreateTweetBody(outgoing);
    }

    // Web writes are routed to the web endpoint and carry a transaction id; reads
    // stay native and never need one.
    NSString* token = isWriteRequest(outgoing.URL) ? BHTTransactionIDForRequest(outgoing, shouldWait) : nil;
    if (shouldWait && *shouldWait) {
        return nil;
    }
    if (token.length) {
        [outgoing setValue:token forHTTPHeaderField:@"x-client-transaction-id"];
    } else if (isCreateTweet) {
        return nil;
    }

    if (isCreateTweet) {
        objc_setAssociatedObject(outgoing, WebPostingUIDKey, postingUserID,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return outgoing;
}

// MARK: - Diagnostics

static NSString* nfbClip(NSData* data, NSUInteger limit) {
    if (data.length == 0) return @"(empty)";
    NSString* prefix = @"";
    const unsigned char* b = (const unsigned char*)data.bytes;
    if (data.length > 18 && b[0] == 0x1f && b[1] == 0x8b && b[2] == 8 && b[3] == 0) {
        // gzip without optional header fields: strip header (10) and trailer (8), inflate the rest
        NSData* raw = [data subdataWithRange:NSMakeRange(10, data.length - 18)];
        NSData* plain = nil;
        if (@available(iOS 13.0, *)) {
            plain = [raw decompressedDataUsingAlgorithm:NSDataCompressionAlgorithmZlib error:nil];
        }
        if (plain.length) {
            data = plain;
            prefix = @"[gzip] ";
        }
    }
    NSData* part = data.length > limit ? [data subdataWithRange:NSMakeRange(0, limit)] : data;
    NSString* text = [[NSString alloc] initWithData:part encoding:NSUTF8StringEncoding];
    if (text) return [prefix stringByAppendingString:text];
    NSUInteger n = MIN(data.length, (NSUInteger)96);
    NSMutableString* hex = [NSMutableString string];
    const unsigned char* d = (const unsigned char*)data.bytes;
    for (NSUInteger i = 0; i < n; i++)
        [hex appendFormat:@"%02x", d[i]];
    return [NSString stringWithFormat:@"(%lu bytes, binary) %@", (unsigned long)data.length, hex];
}

static NSString* nfbHeaderSummary(NSURLRequest* request) {
    NSMutableArray* parts = [NSMutableArray array];
    for (NSString* name in @[@"Content-Type", @"Content-Encoding", @"Content-Length"]) {
        NSString* value = [request valueForHTTPHeaderField:name];
        if (value.length) [parts addObject:[NSString stringWithFormat:@"%@: %@", name, value]];
    }
    return parts.count ? [parts componentsJoinedByString:@"\n"] : @"(none)";
}

// Re-sends the rejected request to read X's error text. X's web mutation lists missing
// Relay "provided variables" one at a time, so each one it names is added (as false) and
// the request is sent again; the names are remembered for all later posts. Because the
// first attempt was rejected, a replay that is accepted is the post the user asked for.
static void nfbReplaySend(NSURLRequest* request, NSData* body, NSString* head, NSString* sent,
                          NSMutableArray<NSString*>* learned, int attempt) {
    NSMutableURLRequest* replay = [request mutableCopy];
    replay.HTTPBody = body;
    [replay setValue:[NSString stringWithFormat:@"%lu", (unsigned long)body.length] forHTTPHeaderField:@"Content-Length"];
    [NSURLProtocol setProperty:@YES forKey:@"NFBReplay" inRequest:replay];
    NSURLSessionConfiguration* config = [NSURLSessionConfiguration ephemeralSessionConfiguration];
    config.HTTPShouldSetCookies = NO;
    NSURLSession* session = [NSURLSession sessionWithConfiguration:config];
    [[session dataTaskWithRequest:replay
                completionHandler:^(NSData* data, NSURLResponse* response, NSError* error) {
                    [session finishTasksAndInvalidate];
                    NSInteger replayCode = [response isKindOfClass:[NSHTTPURLResponse class]]
                                               ? [(NSHTTPURLResponse*)response statusCode]
                                               : 0;
                    // Did X name another missing relay variable?
                    NSString* missing = nil;
                    if (replayCode == 422 && data.length) {
                        id json = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
                        NSArray* errors = [json isKindOfClass:[NSDictionary class]] ? json[@"errors"] : nil;
                        id first = [errors isKindOfClass:[NSArray class]] ? errors.firstObject : nil;
                        NSArray* errPath = [first isKindOfClass:[NSDictionary class]] ? first[@"path"] : nil;
                        NSString* name = [errPath isKindOfClass:[NSArray class]] && errPath.count > 1 ? errPath[1] : nil;
                        if ([name isKindOfClass:[NSString class]] && [name hasPrefix:@"__relay_internal__pv__"]) {
                            missing = name;
                        }
                    }
                    if (missing && attempt < 15) {
                        id parsed = [NSJSONSerialization JSONObjectWithData:body options:0 error:nil];
                        if ([parsed isKindOfClass:[NSDictionary class]] &&
                            [parsed[@"variables"] isKindOfClass:[NSDictionary class]]) {
                            NSMutableDictionary* dict = [(NSDictionary*)parsed mutableCopy];
                            NSMutableDictionary* vars = [(NSDictionary*)dict[@"variables"] mutableCopy];
                            vars[missing] = @NO;
                            dict[@"variables"] = vars;
                            NSData* next = [NSJSONSerialization dataWithJSONObject:dict options:0 error:nil];
                            if (next.length) {
                                [learned addObject:missing];
                                nfbReplaySend(request, next, head, sent, learned, attempt + 1);
                                return;
                            }
                        }
                    }
                    if (learned.count) {
                        NSUserDefaults* defaults = [NSUserDefaults standardUserDefaults];
                        NSMutableOrderedSet* all = [NSMutableOrderedSet orderedSetWithArray:[defaults arrayForKey:@"nfb_relay_vars"] ?: @[]];
                        [all addObjectsFromArray:learned];
                        [defaults setObject:all.array forKey:@"nfb_relay_vars"];
                    }
                    NSString* learnedText = learned.count ? [NSString stringWithFormat:@"\nLearned (%lu): %@\n", (unsigned long)learned.count, [learned componentsJoinedByString:@", "]] : @"";
                    if (replayCode >= 200 && replayCode < 300) {
                        BHTShowSendNotice([NSString stringWithFormat:@"The post was accepted on retry and has been sent. Please do NOT send it again.\n%@\nResponse (HTTP %ld):\n%@", learnedText, (long)replayCode, nfbClip(data, 400)]);
                        return;
                    }
                    NSString* answer = error ? error.localizedDescription : nfbClip(data, 1200);
                    BHTShowSendDiagnostic([head stringByAppendingFormat:@"%@\nResponse (HTTP %ld):\n%@\n\nSent:\n%@",
                                                                        learnedText, (long)replayCode, answer, sent]);
                }] resume];
}

static void BHTDiagnoseFailedSend(NSURLRequest* request, NSData* body, NSInteger code) {
    static CFAbsoluteTime lastReplay = 0;
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    if (now - lastReplay < 30) return;
    lastReplay = now;

    NSString* path = request.URL.path ?: @"-";
    NSString* sent = body.length ? nfbClip(body, 1200) : @"not readable (body is sent as a file/stream)";
    NSString* head = [NSString stringWithFormat:@"Server response to CreateTweet: HTTP %ld\nURL: %@\nHeaders:\n%@\n", (long)code, path, nfbHeaderSummary(request)];
    if (!request || body.length == 0) {
        BHTShowSendDiagnostic([head stringByAppendingFormat:@"\nSent: %@", sent]);
        return;
    }
    nfbReplaySend(request, body, head, sent, [NSMutableArray array], 0);
}

// MARK: - Task watcher

@interface CreateTweetWatcher : NSObject
@property (nonatomic, copy) NSString* userID;
@property (nonatomic, copy) NSData* sentBody;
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

    NSInteger code = [task.response isKindOfClass:[NSHTTPURLResponse class]]
                         ? [(NSHTTPURLResponse*)task.response statusCode]
                         : 0;
    // Only authentication failures invalidate CSRF. Rate limits and rejected tweet
    // contents should not force another session refresh. Ignore stale failures.
    if (code >= 400) {
        BHTDiagnoseFailedSend(task.originalRequest, keepAlive.sentBody ?: task.originalRequest.HTTPBody, code);
    }
    if ((code == 401 || code == 403) && keepAlive.userID.length) {
        BHTInvalidateWebCredentials(keepAlive.userID, task.originalRequest);
    }
}
@end

void BHTWatchCreateTweetTask(id task, NSURLRequest* request) {
    NSString* userID = objc_getAssociatedObject(request, WebPostingUIDKey);
    if (![task isKindOfClass:[NSURLSessionTask class]] || userID.length == 0) {
        return;
    }
    CreateTweetWatcher* watcher = [CreateTweetWatcher new];
    watcher.userID = userID;
    watcher.sentBody = request.HTTPBody;
    objc_setAssociatedObject(task, CreateTweetWatcherKey, watcher, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    @try {
        [task addObserver:watcher
               forKeyPath:@"state"
                  options:NSKeyValueObservingOptionNew
                  context:NULL];
    } @catch (__unused NSException* exception) {
    }
}

// Rewrites that would wait for a ct0 or transaction id run when the task is resumed
// instead, so creating the task never blocks the network queue.
void BHTDeferWebRewrite(NSURLSessionTask* task, NSURLRequest* request) {
    __weak NSURLSessionTask* weakTask = task;
    BHTDeferResume(task, ^NSURLRequest*(NSURLRequest* original) {
        NSMutableURLRequest* outgoing = BHTWebRequestFromNativeSend(original, NULL);
        BHTWatchCreateTweetTask(weakTask, outgoing);
        return outgoing;
    });
}

void BHTPrepareWebTaskForResume(NSURLSessionTask* task) {
    NSURLRequest* request = task.currentRequest ?: task.originalRequest;
    BOOL tonMediaDownload = isTonMediaDownload(request);
    BOOL grokOAuthRequest = isGrokURL(request.URL) && requestUsesNativeOAuth(request);
    if (task.state == NSURLSessionTaskStateSuspended && (tonMediaDownload || grokOAuthRequest)) {
        BOOL shouldWait = NO;
        NSMutableURLRequest* outgoing = BHTWebRequestFromNativeSend(request, &shouldWait);
        if (outgoing) {
            BHTReplaceTaskRequest(task, outgoing);
        } else if (shouldWait) {
            BHTDeferWebRewrite(task, request);
        }
    }
}
