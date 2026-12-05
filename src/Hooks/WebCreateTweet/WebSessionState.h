#import <Foundation/Foundation.h>

// Foundation-only session rules shared by request recovery and regression tests.
@interface BHTRejectedWebCookies : NSObject
- (instancetype)initWithDictionary:(NSDictionary*)saved;
- (BOOL)containsSnapshot:(NSDictionary*)snapshot forUserID:(NSString*)userID;
- (void)rejectSnapshot:(NSDictionary*)snapshot forUserID:(NSString*)userID;
- (void)resetForUserID:(NSString*)userID;
- (NSDictionary*)dictionaryRepresentation;
@end

NSDictionary<NSString*, NSString*>* BHTCookieSnapshotForSite(NSArray<NSHTTPCookie*>* cookies, NSString* site);
BOOL BHTCookieSnapshotMatchesRequest(NSDictionary* snapshot, NSURLRequest* request);
BOOL BHTWebResponseNeedsCredentialRefresh(NSURLResponse* response, NSData* data);
NSDictionary* BHTCookieSnapshotAfterResponse(NSDictionary* snapshot, NSString* userID,
                                             NSURLRequest* request, NSHTTPURLResponse* response,
                                             BOOL rejected);
