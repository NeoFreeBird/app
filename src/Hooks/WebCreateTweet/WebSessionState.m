#import "WebSessionState.h"

@interface BHTRejectedWebCookies ()
@property (nonatomic, strong) NSMutableDictionary<NSString*, NSMutableArray<NSString*>*>* pairs;
@end

@implementation BHTRejectedWebCookies
- (instancetype)initWithDictionary:(NSDictionary*)saved {
    if ((self = [super init])) {
        _pairs = [NSMutableDictionary dictionary];
        for (NSString* userID in saved) {
            if (![saved[userID] isKindOfClass:[NSArray class]]) continue;
            NSMutableArray* keys = [NSMutableArray array];
            for (id key in saved[userID]) {
                if ([key isKindOfClass:[NSString class]]) [keys addObject:key];
            }
            _pairs[userID] = keys;
        }
    }
    return self;
}

static NSString* cookiePairKey(NSDictionary* pair) {
    if (![pair[@"auth_token"] length] || ![pair[@"ct0"] length]) return nil;
    return [NSString stringWithFormat:@"%@\n%@", pair[@"auth_token"], pair[@"ct0"]];
}

- (BOOL)containsSnapshot:(NSDictionary*)snapshot forUserID:(NSString*)userID {
    NSString* key = cookiePairKey(snapshot);
    return key && [self.pairs[userID] containsObject:key];
}

- (void)rejectSnapshot:(NSDictionary*)snapshot forUserID:(NSString*)userID {
    NSString* key = cookiePairKey(snapshot);
    if (!key || !userID.length) return;
    NSMutableArray* keys = self.pairs[userID];
    if (!keys) self.pairs[userID] = keys = [NSMutableArray array];
    if (![keys containsObject:key]) [keys addObject:key];
    if (keys.count > 8) [keys removeObjectAtIndex:0];
}

- (void)resetForUserID:(NSString*)userID {
    [self.pairs removeObjectForKey:userID];
}

- (NSDictionary*)dictionaryRepresentation {
    NSMutableDictionary* result = [NSMutableDictionary dictionary];
    for (NSString* userID in self.pairs)
        result[userID] = [self.pairs[userID] copy];
    return result;
}
@end

static BOOL isSessionHost(NSString* host) {
    NSString* domain = host.lowercaseString;
    return [domain isEqualToString:@"x.com"] || [domain hasSuffix:@".x.com"] ||
           [domain isEqualToString:@"twitter.com"] || [domain hasSuffix:@".twitter.com"];
}

NSDictionary<NSString*, NSString*>* BHTCookieSnapshotForSite(NSArray<NSHTTPCookie*>* cookies, NSString* site) {
    NSMutableDictionary* snapshot = [NSMutableDictionary dictionary];
    NSString* domainCookieHost = [@"." stringByAppendingString:site];
    for (NSHTTPCookie* cookie in cookies) {
        NSString* domain = cookie.domain.lowercaseString;
        if ((![domain isEqualToString:site] && ![domain isEqualToString:domainCookieHost]) ||
            ![cookie.path isEqualToString:@"/"] || !cookie.value.length ||
            (cookie.expiresDate && [cookie.expiresDate timeIntervalSinceNow] <= 0)) continue;
        if (!snapshot[cookie.name] || [domain isEqualToString:domainCookieHost]) {
            snapshot[cookie.name] = cookie.value;
        }
    }
    return snapshot;
}

BOOL BHTCookieSnapshotMatchesRequest(NSDictionary* snapshot, NSURLRequest* request) {
    if (![snapshot[@"auth_token"] length] || ![snapshot[@"ct0"] length] ||
        ![snapshot[@"ct0"] isEqualToString:[request valueForHTTPHeaderField:@"x-csrf-token"]]) return NO;
    NSString* tokenCookie = [@"auth_token=" stringByAppendingString:snapshot[@"auth_token"]];
    for (NSString* component in [[request valueForHTTPHeaderField:@"Cookie"] componentsSeparatedByString:@";"]) {
        if ([[component stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]] isEqualToString:tokenCookie]) return YES;
    }
    return NO;
}

BOOL BHTWebResponseNeedsCredentialRefresh(NSURLResponse* response, NSData* data) {
    if (![response isKindOfClass:[NSHTTPURLResponse class]]) return NO;
    NSInteger status = [(NSHTTPURLResponse*)response statusCode];
    if (status == 401 || status == 403) return YES;
    if (status != 200 || !data.length) return NO;
    id root = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    id errors = [root isKindOfClass:[NSDictionary class]] ? root[@"errors"] : nil;
    if (![errors isKindOfClass:[NSArray class]]) return NO;
    for (id error in errors) {
        if (![error isKindOfClass:[NSDictionary class]]) continue;
        id code = error[@"code"];
        // Permission denial (37) and CSRF mismatch (353) can arrive with HTTP 200.
        if ([code isKindOfClass:[NSNumber class]] &&
            ([code integerValue] == 37 || [code integerValue] == 353)) return YES;
    }
    return NO;
}

NSDictionary* BHTCookieSnapshotAfterResponse(NSDictionary* snapshot, NSString* userID,
                                             NSURLRequest* request, NSHTTPURLResponse* response,
                                             BOOL rejected) {
    // Late failures and cookie rotations must never overwrite a newer login/session.
    if (!BHTCookieSnapshotMatchesRequest(snapshot, request)) return snapshot;
    NSMutableDictionary* updated = [snapshot mutableCopy];
    if (rejected) [updated removeObjectForKey:@"ct0"];
    if (!response || !isSessionHost(response.URL.host)) return updated;
    NSArray* cookies = [NSHTTPCookie cookiesWithResponseHeaderFields:response.allHeaderFields forURL:response.URL];
    NSString* site = [response.URL.host.lowercaseString hasSuffix:@"twitter.com"] ? @"twitter.com" : @"x.com";
    NSDictionary* values = BHTCookieSnapshotForSite(cookies, site);
    NSString* twid = [values[@"twid"] stringByRemovingPercentEncoding];
    twid = [twid stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"\""]];
    if (twid.length && ![twid isEqualToString:[@"u=" stringByAppendingString:userID]]) return updated;
    NSString* authToken = values[@"auth_token"];
    if (authToken.length && ![authToken isEqualToString:snapshot[@"auth_token"]]) {
        updated[@"auth_token"] = authToken;
        [updated removeObjectForKey:@"ct0"];
    }
    NSString* ct0 = values[@"ct0"];
    if (ct0.length && (!rejected || ![ct0 isEqualToString:snapshot[@"ct0"]])) updated[@"ct0"] = ct0;
    return updated;
}
