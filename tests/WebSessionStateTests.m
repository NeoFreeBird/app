#import <Foundation/Foundation.h>
#import "Hooks/WebCreateTweet/WebSessionState.h"

static NSHTTPCookie* Cookie(NSString* domain, NSString* name, NSString* value) {
    return [NSHTTPCookie cookieWithProperties:@{
        NSHTTPCookieDomain: domain,
        NSHTTPCookiePath: @"/",
        NSHTTPCookieName: name,
        NSHTTPCookieValue: value,
    }];
}

static NSURLRequest* Request(NSString* token, NSString* ct0) {
    NSMutableURLRequest* request = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:@"https://x.com/i/api/graphql/query/CreateTweet"]];
    [request setValue:ct0 forHTTPHeaderField:@"x-csrf-token"];
    [request setValue:[NSString stringWithFormat:@"twid=u%%3D123;auth_token=%@; ct0=%@", token, ct0] forHTTPHeaderField:@"Cookie"];
    return request;
}

static NSHTTPURLResponse* Response(NSInteger status, NSString* cookie) {
    return [[NSHTTPURLResponse alloc] initWithURL:[NSURL URLWithString:@"https://x.com/i/api/graphql/query/CreateTweet"]
                                       statusCode:status
                                      HTTPVersion:@"HTTP/1.1"
                                     headerFields:cookie ? @{@"Set-Cookie": cookie} : @{}];
}

static void CheckSiteIsolation(void) {
    NSArray* cookies = @[
        Cookie(@".x.com", @"auth_token", @"x-token"),
        Cookie(@".twitter.com", @"ct0", @"twitter-csrf"),
        Cookie(@".twitter.com", @"twid", @"u%3D456"),
        Cookie(@".notx.com", @"ct0", @"untrusted"),
        Cookie(@".api.x.com", @"ct0", @"subdomain"),
    ];
    NSDictionary* x = BHTCookieSnapshotForSite(cookies, @"x.com");
    NSCAssert([x[@"auth_token"] isEqual:@"x-token"] && !x[@"ct0"] && !x[@"twid"], @"Must not assemble credentials across sites or unrelated domains");
    NSDictionary* twitter = BHTCookieSnapshotForSite(cookies, @"twitter.com");
    NSCAssert(!twitter[@"auth_token"] && [twitter[@"ct0"] isEqual:@"twitter-csrf"], @"Incomplete snapshots stay incomplete");
    NSDictionary* preferred = BHTCookieSnapshotForSite(@[Cookie(@".x.com", @"ct0", @"wide"), Cookie(@"x.com", @"ct0", @"host")], @"x.com");
    NSCAssert([preferred[@"ct0"] isEqual:@"wide"], @"Cookie order must not override the domain cookie");
}

static void CheckFailureRecovery(void) {
    NSDictionary* old = @{@"auth_token": @"token-a", @"ct0": @"old", @"twid": @"u=123"};
    NSURLRequest* request = Request(@"token-a", @"old");
    NSCAssert(BHTCookieSnapshotMatchesRequest(old, request), @"Cookie header whitespace is optional");
    NSDictionary* invalidated = BHTCookieSnapshotAfterResponse(old, @"123", request, Response(403, nil), YES);
    NSCAssert(!invalidated[@"ct0"] && [invalidated[@"auth_token"] isEqual:@"token-a"], @"Rejection requires a fresh CSRF cookie and keeps the account token");
    NSDictionary* fresh = BHTCookieSnapshotAfterResponse(old, @"123", request, Response(403, @"ct0=fresh; Domain=.x.com; Path=/; Secure"), YES);
    NSCAssert([fresh[@"ct0"] isEqual:@"fresh"], @"A failure's rotated cookie must be used for the next attempt");
    NSDictionary* repeated = BHTCookieSnapshotAfterResponse(old, @"123", request, Response(403, @"ct0=old; Domain=.x.com; Path=/"), YES);
    NSCAssert(!repeated[@"ct0"], @"A rejected cookie echoed back by X is not fresh");
    NSDictionary* rotated = BHTCookieSnapshotAfterResponse(old, @"123", request, Response(200, @"ct0=rotated; Domain=.x.com; Path=/"), NO);
    NSCAssert([rotated[@"ct0"] isEqual:@"rotated"], @"Successful responses can rotate cookies too");
    NSCAssert([BHTCookieSnapshotAfterResponse(rotated, @"123", request, Response(403, nil), YES) isEqual:rotated], @"Late failures cannot invalidate newer cookies");
    NSDictionary* otherAccount = @{@"auth_token": @"token-b", @"ct0": @"old", @"twid": @"u=456"};
    NSCAssert([BHTCookieSnapshotAfterResponse(otherAccount, @"456", request, Response(403, nil), YES) isEqual:otherAccount], @"Failure for account A must not clear account B");
    NSDictionary* newToken = BHTCookieSnapshotAfterResponse(old, @"123", request, Response(200, @"auth_token=token-new; Domain=.x.com; Path=/"), NO);
    NSCAssert([newToken[@"auth_token"] isEqual:@"token-new"] && !newToken[@"ct0"], @"A rotated auth token needs its own CSRF cookie");
}

static void CheckGraphQLErrors(void) {
    for (NSNumber* code in @[@37, @353]) {
        NSData* data = [NSJSONSerialization dataWithJSONObject:@{@"data": @{},
                                                                 @"errors": @[@{@"code": code}]}
                                                       options:0
                                                         error:nil];
        NSCAssert(BHTWebResponseNeedsCredentialRefresh(Response(200, nil), data), @"HTTP 200 can carry an authentication failure");
    }
    NSCAssert(BHTWebResponseNeedsCredentialRefresh(Response(401, nil), nil), @"HTTP authentication failures still recover");
    NSCAssert(!BHTWebResponseNeedsCredentialRefresh(Response(429, nil), nil), @"Rate limits must not invalidate sessions");
    for (NSString* json in @[@"{\"data\":{\"create_tweet\":{}}}", @"{\"errors\":[{\"code\":187}]}", @"{\"errors\":{\"code\":37}}", @"[]", @"not json"]) {
        NSCAssert(!BHTWebResponseNeedsCredentialRefresh(Response(200, nil), [json dataUsingEncoding:NSUTF8StringEncoding]), @"Successful posts, duplicate posts and malformed responses must not invalidate sessions");
    }
}

static void CheckRejectedCookiePersistence(void) {
    NSDictionary* failed = @{@"auth_token": @"token-a", @"ct0": @"failed", @"twid": @"u=123"};
    BHTRejectedWebCookies* rejected = [[BHTRejectedWebCookies alloc] initWithDictionary:nil];
    [rejected rejectSnapshot:failed forUserID:@"123"];
    NSCAssert([rejected containsSnapshot:failed forUserID:@"123"], @"Harvesting the old jar must not restore a failed cookie pair");
    NSDictionary* saved = [rejected dictionaryRepresentation];
    BHTRejectedWebCookies* relaunched = [[BHTRejectedWebCookies alloc] initWithDictionary:saved];
    NSCAssert([relaunched containsSnapshot:failed forUserID:@"123"], @"Restarting must not restore the rejected pair");
    NSCAssert(![relaunched containsSnapshot:failed forUserID:@"456"], @"Rejection is per account");
    NSDictionary* fresh = @{@"auth_token": @"token-a", @"ct0": @"fresh"};
    NSDictionary* newLogin = @{@"auth_token": @"token-b", @"ct0": @"failed"};
    NSCAssert(![relaunched containsSnapshot:fresh forUserID:@"123"], @"Fresh CSRF cookies remain usable");
    NSCAssert(![relaunched containsSnapshot:newLogin forUserID:@"123"], @"A new login token is a different session");
    [relaunched resetForUserID:@"123"];
    NSCAssert(![relaunched containsSnapshot:failed forUserID:@"123"], @"Explicit login can reauthorize a reused cookie pair");
    NSCAssert([saved[@"123"] count] == 1, @"The persisted representation is an independent snapshot");
}

int main(void) {
    @autoreleasepool {
        CheckSiteIsolation();
        CheckFailureRecovery();
        CheckGraphQLErrors();
        CheckRejectedCookiePersistence();
        NSLog(@"All web session recovery regression checks passed");
    }
    return 0;
}
