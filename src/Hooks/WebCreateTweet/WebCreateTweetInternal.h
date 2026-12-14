#import "../HookHelpers.h"
#import "WebCreateTweet.h"

extern NSString* const BHTWebSessionUserAgent;

// Module-private interfaces: session state and its locks stay in WebSession.m.
BOOL BHTNativeCreateTweetInterceptEnabled(void);
void BHTStoreWebCookies(NSArray<NSHTTPCookie*>* cookies);
void BHTHarvestSharedCookies(void);
NSDictionary* BHTCurrentWebSessionCookies(void);
NSDictionary* BHTCachedWebSessionForUserID(NSString* userID);
NSString* BHTCurrentWebUserID(void);
BOOL BHTResolveWebCredentials(NSString* userID, NSString** authToken, NSString** ct0);
BOOL BHTCachedWebCredentials(NSString* userID, NSString** authToken, NSString** ct0, BOOL* needsFetch);
void BHTInvalidateWebCredentials(NSString* userID, NSURLRequest* request);
NSString* BHTCreateTweetPath(void);
NSString* BHTCreateNoteTweetPath(void);

void BHTRefreshWebCookiesViaWebView(void);
void BHTSeedWebSessionCookies(WKHTTPCookieStore* store,
                              NSDictionary<NSString*, NSString*>* pairs,
                              void (^done)(void));
// With shouldWait set, never waits: returns nil and sets *shouldWait if it would have.
NSString* BHTTransactionIDForRequest(NSURLRequest* request, BOOL* shouldWait);
// Shows the reason a post could not be sent through the web path (at most once per 30 s).
void BHTShowSendDiagnostic(NSString* text);
// Always shown (e.g. a post that was sent by the automatic retry).
void BHTShowSendNotice(NSString* text);
