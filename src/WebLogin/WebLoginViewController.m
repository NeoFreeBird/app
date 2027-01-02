#import "WebLoginViewController.h"
#import <WebKit/WebKit.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import "Core/BHTBundle.h"
#import "Hooks/WebCreateTweet/WebCreateTweet.h"

static NSString* const kWebLoginUserAgent =
    @"Mozilla/5.0 (iPhone; CPU iPhone OS 18_6 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.2 Mobile/15E148 Safari/604.1";

static NSString* loginSiteForHost(NSString* host) {
    NSString* domain = host.lowercaseString;
    if ([domain isEqualToString:@"x.com"] || [domain hasSuffix:@".x.com"]) {
        return @"x.com";
    }
    if ([domain isEqualToString:@"twitter.com"] || [domain hasSuffix:@".twitter.com"]) {
        return @"twitter.com";
    }
    return nil;
}

static NSDictionary<NSString*, NSString*>* loginCookiesForSite(
    NSArray<NSHTTPCookie*>* cookies, NSString* site) {
    NSMutableDictionary<NSString*, NSString*>* values = [NSMutableDictionary dictionary];
    NSString* domainCookieHost = [@"." stringByAppendingString:site];
    for (NSHTTPCookie* cookie in cookies) {
        NSString* domain = cookie.domain.lowercaseString;
        if ((![domain isEqualToString:site] && ![domain isEqualToString:domainCookieHost]) ||
            ![cookie.path isEqualToString:@"/"] || !cookie.value.length) {
            continue;
        }
        // Prefer the site-wide cookie when both it and a host-only cookie are present.
        if (!values[cookie.name] || [domain isEqualToString:domainCookieHost]) {
            values[cookie.name] = cookie.value;
        }
    }
    return values;
}

static NSString* userIDFromTwid(NSString* twid) {
    NSString* decoded = [twid stringByRemovingPercentEncoding] ?: twid;
    if (decoded.length >= 2 && [decoded hasPrefix:@"\""] && [decoded hasSuffix:@"\""]) {
        decoded = [decoded substringWithRange:NSMakeRange(1, decoded.length - 2)];
    }
    if (![decoded hasPrefix:@"u="] || decoded.length <= 2) {
        return nil;
    }
    NSString* userID = [decoded substringFromIndex:2];
    NSCharacterSet* digits = [NSCharacterSet characterSetWithCharactersInString:@"0123456789"];
    return [userID rangeOfCharacterFromSet:digits.invertedSet].location == NSNotFound ? userID : nil;
}

static id performShared(id target, SEL selector) {
    if (!target || ![target respondsToSelector:selector]) {
        return nil;
    }
    return ((id (*)(id, SEL))objc_msgSend)(target, selector);
}

static NSString* stringOrEmpty(NSString* value) { return value ?: @""; }

static NSString* webLoginLocalizedString(NSString* key) {
    BHTBundle* bundle = [BHTBundle sharedBundle];
    NSString* localized = [bundle localizedStringForKey:key];
    if (![localized isEqualToString:key]) {
        return localized;
    }
    // New login messages remain readable until the selected language is translated.
    NSString* path = [bundle.mainBundle pathForResource:@"en" ofType:@"lproj"];
    return [[NSBundle bundleWithPath:path] localizedStringForKey:key value:key table:nil] ?: key;
}

static BOOL getAccountUserID(id account, long long* userID) {
    if (!account || !userID || ![account respondsToSelector:@selector(userID)]) {
        return NO;
    }

    Method method = class_getInstanceMethod([account class], @selector(userID));
    const char* returnType = method ? method_copyReturnType(method) : NULL;
    BOOL isObject = returnType && returnType[0] == '@';
    long long value = 0;
    if (isObject) {
        id objectValue = ((id (*)(id, SEL))objc_msgSend)(account, @selector(userID));
        if ([objectValue respondsToSelector:@selector(longLongValue)]) {
            value = [objectValue longLongValue];
        } else {
            if (returnType) free((void*)returnType);
            return NO;
        }
    } else if (returnType && (returnType[0] == 'q' || returnType[0] == 'Q' ||
                              returnType[0] == 'l' || returnType[0] == 'L')) {
        value = ((long long (*)(id, SEL))objc_msgSend)(account, @selector(userID));
    } else {
        if (returnType) free((void*)returnType);
        return NO;
    }
    if (returnType) free((void*)returnType);
    *userID = value;
    return YES;
}

// Objects are cleaner and don't crash like using raw selectors
@protocol WebLoginObjectUserIDAccount <NSObject>
- (instancetype)initWithUsername:(NSString*)username userID:(id)userID;
@end

@protocol WebLoginIntegerUserIDAccount <NSObject>
- (instancetype)initWithUsername:(NSString*)username userID:(long long)userID;
@end

static id accountWithUsernameAndUserID(Class accountClass, NSString* username,
                                       long long userID) {
    SEL selector = @selector(initWithUsername:userID:);
    Method method = class_getInstanceMethod(accountClass, selector);
    if (!method) {
        return nil;
    }

    const char* argumentType = method_copyArgumentType(method, 3);
    id account = nil;
    if (argumentType && argumentType[0] == '@') {
        account = [(id<WebLoginObjectUserIDAccount>)[accountClass alloc]
            initWithUsername:username
                      userID:@(userID)];
    } else if (argumentType && (argumentType[0] == 'q' || argumentType[0] == 'Q' ||
                                argumentType[0] == 'l' || argumentType[0] == 'L')) {
        account = [(id<WebLoginIntegerUserIDAccount>)[accountClass alloc]
            initWithUsername:username
                      userID:userID];
    }
    if (argumentType) free((void*)argumentType);
    return account;
}

@interface WebLoginViewController () <WKNavigationDelegate, WKHTTPCookieStoreObserver>
@property (nonatomic, strong) WKWebView* webView;
@property (nonatomic, strong) NSTimer* pollTimer;
@property (nonatomic, strong) WKHTTPCookieStore* observedCookieStore;
@property (nonatomic, assign) BOOL asRootScreen;
@property (nonatomic, assign) BOOL finished;
@property (nonatomic, assign) BOOL sessionCheckInFlight;
@property (nonatomic, copy) NSString* accountLookup;
@property (nonatomic, assign) NSUInteger sessionRevision;
@end

@implementation WebLoginViewController

#pragma mark - Presentation

+ (BOOL)bht_isOurs:(UIViewController*)vc {
    if ([vc isKindOfClass:[WebLoginViewController class]]) {
        return YES;
    }
    if ([vc isKindOfClass:[UINavigationController class]]) {
        id root = ((UINavigationController*)vc).viewControllers.firstObject;
        return [root isKindOfClass:[WebLoginViewController class]];
    }
    return NO;
}

+ (void)presentLoginFrom:(UIViewController*)presenter {
    if (!presenter) {
        return;
    }
    for (UIViewController* vc = presenter; vc; vc = vc.presentedViewController) {
        if ([self bht_isOurs:vc]) {
            return;
        }
    }
    while (presenter.presentedViewController) {
        presenter = presenter.presentedViewController;
    }

    WebLoginViewController* login = [[WebLoginViewController alloc] init];
    UINavigationController* nav = [[UINavigationController alloc] initWithRootViewController:login];
    nav.modalPresentationStyle = UIModalPresentationFullScreen;
    [presenter presentViewController:nav animated:YES completion:nil];
}

+ (UINavigationController*)loginRootNavigationController {
    WebLoginViewController* login = [[WebLoginViewController alloc] init];
    login.asRootScreen = YES;
    return [[UINavigationController alloc] initWithRootViewController:login];
}

#pragma mark - View lifecycle

- (void)viewDidLoad {
    [super viewDidLoad];

    self.view.backgroundColor = [UIColor systemBackgroundColor];
    self.title = [[BHTBundle sharedBundle] localizedStringForKey:@"LOG_IN_TITLE"];

    self.navigationItem.rightBarButtonItem =
        [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemRefresh
                                                      target:self
                                                      action:@selector(reloadTapped)];

    if (!self.asRootScreen) {
        self.navigationItem.leftBarButtonItem =
            [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemCancel
                                                          target:self
                                                          action:@selector(cancelTapped)];
    }

    WKWebViewConfiguration* cfg = [[WKWebViewConfiguration alloc] init];
    // Make sure the webview is always logged out, otherwise it'll duplicate the existing session
    cfg.websiteDataStore = [WKWebsiteDataStore nonPersistentDataStore];
    cfg.defaultWebpagePreferences.preferredContentMode = WKContentModeMobile;
    self.webView = [[WKWebView alloc] initWithFrame:CGRectZero configuration:cfg];
    self.webView.navigationDelegate = self;
    self.webView.customUserAgent = kWebLoginUserAgent;
    self.webView.allowsBackForwardNavigationGestures = YES;
    if (@available(iOS 16.4, *)) {
        self.webView.inspectable = YES;
    }
    // Keep the web header below the navigation bar, including after rotation.
    self.webView.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:self.webView];
    UILayoutGuide* area = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [self.webView.topAnchor constraintEqualToAnchor:area.topAnchor],
        [self.webView.bottomAnchor constraintEqualToAnchor:area.bottomAnchor],
        [self.webView.leadingAnchor constraintEqualToAnchor:area.leadingAnchor],
        [self.webView.trailingAnchor constraintEqualToAnchor:area.trailingAnchor],
    ]];

    NSURL* scriptURL = [[BHTBundle sharedBundle] pathForFile:@"WebLogin.js"];
    if (scriptURL) {
        self.accountLookup = [NSString stringWithContentsOfURL:scriptURL encoding:NSUTF8StringEncoding error:nil];
    }

    NSURL* url = [NSURL URLWithString:@"https://x.com/login"];
    [self.webView loadRequest:[NSURLRequest requestWithURL:url]];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (self.finished || self.pollTimer) return;
    __weak typeof(self) weakSelf = self;
    self.observedCookieStore = self.webView.configuration.websiteDataStore.httpCookieStore;
    [self.observedCookieStore addObserver:self];
    self.pollTimer = [NSTimer timerWithTimeInterval:1.5
                                            repeats:YES
                                              block:^(__unused NSTimer* timer) {
                                                  [weakSelf checkForSession];
                                              }];
    [[NSRunLoop mainRunLoop] addTimer:self.pollTimer forMode:NSRunLoopCommonModes];
    [self checkForSession];
}

- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    [self stopSessionMonitoring];
}

- (void)dealloc {
    [_observedCookieStore removeObserver:self];
    [_pollTimer invalidate];
}

- (void)stopSessionMonitoring {
    self.sessionRevision++;
    [self.pollTimer invalidate];
    self.pollTimer = nil;
    [self.observedCookieStore removeObserver:self];
    self.observedCookieStore = nil;
}

- (void)reloadTapped {
    if (self.finished) return;
    self.navigationItem.prompt = nil;
    self.sessionRevision++;
    [self.webView reload];
}

- (void)cancelTapped {
    self.finished = YES;
    [self stopSessionMonitoring];
    [self.webView stopLoading];
    [self dismissViewControllerAnimated:YES completion:nil];
}

#pragma mark - Navigation delegate

- (void)webView:(WKWebView*)webView didFinishNavigation:(WKNavigation*)navigation {
    [self checkForSession];
}

#pragma mark - Session capture

- (void)cookiesDidChangeInCookieStore:(WKHTTPCookieStore*)cookieStore {
    if (cookieStore == self.observedCookieStore) {
        self.sessionRevision++;
        [self checkForSession];
    }
}

- (void)checkForSession {
    if (self.finished || self.sessionCheckInFlight || !self.observedCookieStore || !self.accountLookup.length ||
        !self.view.window || self.presentedViewController) {
        return;
    }
    self.sessionCheckInFlight = YES;
    NSUInteger revision = self.sessionRevision;

    [self.observedCookieStore getAllCookies:^(NSArray<NSHTTPCookie*>* cookies) {
        if (self.finished || !self.observedCookieStore || !self.view.window) {
            self.sessionCheckInFlight = NO;
            return;
        }

        WKWebView* webView = self.webView;
        NSURL* pageURL = webView.URL;
        NSString* pageSite = loginSiteForHost(pageURL.host);
        NSString* host = pageURL.host.lowercaseString;
        if (!pageSite || ![pageURL.scheme.lowercaseString isEqualToString:@"https"] ||
            (![host isEqualToString:pageSite] && ![host isEqualToString:[@"www." stringByAppendingString:pageSite]] &&
             ![host isEqualToString:[@"mobile." stringByAppendingString:pageSite]])) {
            self.sessionCheckInFlight = NO;
            return;
        }
        NSString* otherSite = [pageSite isEqualToString:@"x.com"] ? @"twitter.com" : @"x.com";
        for (NSString* site in @[pageSite, otherSite]) {
            NSDictionary<NSString*, NSString*>* values = loginCookiesForSite(cookies, site);
            NSString* authToken = values[@"auth_token"];
            NSString* ct0 = values[@"ct0"];
            NSString* twid = values[@"twid"];
            NSString* userID = userIDFromTwid(twid);
            // Cookies can arrive separately. Read the complete session from the same site's snapshot.
            if (!authToken.length || !ct0.length || !userID.length) {
                continue;
            }

            [webView callAsyncJavaScript:self.accountLookup
                arguments:@{
                    @"uid": userID,
                    @"allowLegacyProfile": @([site isEqualToString:pageSite]),
                }
                inFrame:nil
                inContentWorld:WKContentWorld.pageWorld
                completionHandler:^(id result, NSError* error) {
                    self.sessionCheckInFlight = NO;
                    if (error || revision != self.sessionRevision || self.finished || !self.observedCookieStore || !self.view.window ||
                        self.presentedViewController || ![webView.URL isEqual:pageURL]) {
                        return;
                    }
                    // The page can finish loading before X publishes the viewer.
                    // A cookie change or the next poll will retry in place.
                    if (![result isKindOfClass:NSString.class]) return;
                    NSString* username = result;
                    id existing = [self existingAccountForUserID:userID.longLongValue];
                    if (!username.length && !existing) return;
                    [self syncCookies:cookies forSite:site];
                    [self finishWithUserID:userID
                                  username:username
                                 authToken:authToken
                                       ct0:ct0
                                      twid:twid
                                 authMulti:values[@"auth_multi"]
                           existingAccount:existing];
                }];
            return;
        }
        self.sessionCheckInFlight = NO;
    }];
}

// Share the selected site's cookies with the app's NSURLSession stack.
- (void)syncCookies:(NSArray<NSHTTPCookie*>*)cookies forSite:(NSString*)site {
    NSHTTPCookieStorage* storage = [NSHTTPCookieStorage sharedHTTPCookieStorage];
    for (NSHTTPCookie* cookie in cookies) {
        if ([loginSiteForHost(cookie.domain) isEqualToString:site]) {
            [storage setCookie:cookie];
        }
    }
}

- (void)finishWithUserID:(NSString*)userID
                username:(NSString*)username
               authToken:(NSString*)authToken
                     ct0:(NSString*)ct0
                    twid:(NSString*)twid
               authMulti:(NSString*)authMulti
         existingAccount:(id)existingAccount {
    if (self.finished) {
        return;
    }
    NSMutableDictionary<NSString*, NSString*>* pairs = [NSMutableDictionary dictionary];
    pairs[@"auth_token"] = authToken;
    pairs[@"ct0"] = ct0;
    pairs[@"twid"] = twid;
    if (authMulti.length) {
        pairs[@"auth_multi"] = authMulti;
    }

    // Hand the session to WebCreateTweet.x
    webLoginDidCaptureCookies(userID, username, pairs);

    id account = existingAccount ?: [self registerNativeAccountForUserID:userID
                                                                username:username
                                                               authToken:authToken];
    if (!account) {
        self.navigationItem.prompt = webLoginLocalizedString(@"WEB_LOGIN_RETRY");
        return;
    }

    self.finished = YES;
    [self stopSessionMonitoring];
    if (self.presentingViewController) {
        [self dismissViewControllerAnimated:YES
                                 completion:^{
                                     [self switchToAccount:account];
                                 }];
    } else {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self switchToAccount:account];
        });
    }
}

#pragma mark - Native account registration

// Register a dummy OAuth1 account in the native store so any code that reads the account's oauth token still recovers the correct userID.
- (id)registerNativeAccountForUserID:(NSString*)userID
                            username:(NSString*)username
                           authToken:(NSString*)authToken {
    Class accountCls = objc_getClass("TFNTwitterAccount");
    if (!accountCls) {
        return nil;
    }

    long long uid = userID.longLongValue;

    id account = accountWithUsernameAndUserID(accountCls, username, uid);
    if (!account) {
        return nil;
    }

    // Stamp a placeholder credential in the native "<userID>-<token>" shape so any code
    // that parses the account's oauth token still recovers the correct userID.
    if ([account respondsToSelector:@selector(updateUserInfoAndCredentialsWithToken:secret:username:)]) {
        NSString* placeholderToken = [NSString stringWithFormat:@"%@-%@", userID, authToken ?: @""];
        @try {
            ((void (*)(id, SEL, id, id, id))objc_msgSend)(
                account, @selector(updateUserInfoAndCredentialsWithToken:secret:username:),
                placeholderToken, stringOrEmpty(authToken), username ?: @"");
        } @catch (__unused NSException* exception) {
        }
    }

    return [self addAccountToStore:account userID:uid];
}

- (id)existingAccountForUserID:(long long)uid {
    if (uid == 0) {
        return nil;
    }
    @try {
        id shared = performShared(objc_getClass("TFNTwitter"), @selector(sharedTwitter));
        id accounts = performShared(shared, @selector(accounts));
        if ([accounts isKindOfClass:[NSArray class]]) {
            for (id acct in accounts) {
                long long accountUserID = 0;
                if (getAccountUserID(acct, &accountUserID) && accountUserID == uid) {
                    return acct;
                }
            }
        }
    } @catch (__unused NSException* exception) {
    }
    return nil;
}

- (id)addAccountToStore:(id)account userID:(long long)userID {
    @try {
        Class twitterCls = objc_getClass("TFNTwitter");
        id shared = performShared(twitterCls, @selector(sharedTwitter));
        id service = performShared(shared, @selector(accountService));
        if (![service respondsToSelector:@selector(addAccount:)]) {
            return nil;
        }
        ((void (*)(id, SEL, id))objc_msgSend)(service, @selector(addAccount:), account);
        if ([twitterCls respondsToSelector:@selector(saveSharedTwitter)]) {
            ((void (*)(id, SEL))objc_msgSend)(twitterCls, @selector(saveSharedTwitter));
        }

        id storedAccount = [self existingAccountForUserID:userID];
        if (storedAccount) {
            Class notifCls = objc_getClass("TFSAccountNotification");
            id name = performShared(notifCls, @selector(TFSAccountsDidChange));
            if ([name isKindOfClass:[NSString class]]) {
                [[NSNotificationCenter defaultCenter] postNotificationName:name
                                                                    object:shared
                                                                  userInfo:nil];
            }
        }
        return storedAccount;
    } @catch (__unused NSException* exception) {
        return nil;
    }
}

- (void)switchToAccount:(id)account {
    if (!account) {
        return;
    }
    id host = performShared(objc_getClass("T1HostViewController"), @selector(sharedHostViewController));
    if (host && [host respondsToSelector:@selector(viewAccount:animated:)]) {
        @try {
            ((void (*)(id, SEL, id, BOOL))objc_msgSend)(host, @selector(viewAccount:animated:),
                                                        account, YES);
        } @catch (__unused NSException* exception) {
        }
    }
}

@end
