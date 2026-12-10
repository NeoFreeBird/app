#import "TweetResponse.h"

static NSDictionary* Dictionary(id value) {
    return [value isKindOfClass:NSDictionary.class] ? value : nil;
}

static NSString* ResultID(id value) {
    NSDictionary* result = Dictionary(value);
    id restID = result[@"rest_id"] ?: Dictionary(result[@"tweet"])[@"rest_id"];
    return [restID isKindOfClass:NSString.class] && [restID length] ? restID : nil;
}

static BOOL AdaptResultObjects(id node) {
    if ([node isKindOfClass:NSArray.class]) {
        BOOL changed = NO;
        for (id child in node)
            changed |= AdaptResultObjects(child);
        return changed;
    }
    if (![node isKindOfClass:NSMutableDictionary.class]) return NO;

    NSMutableDictionary* dictionary = node;
    BOOL changed = NO;
    for (id child in dictionary.allValues)
        changed |= AdaptResultObjects(child);

    if ([dictionary[@"rest_id"] isKindOfClass:NSString.class] &&
        [Dictionary(dictionary[@"legacy"])[@"full_text"] isKindOfClass:NSString.class]) {
        id typename = dictionary[@"__typename"];
        if (!typename || typename == NSNull.null) {
            dictionary[@"__typename"] = @"Tweet";
            changed = YES;
        }
        NSDictionary* unmention = Dictionary(dictionary[@"unmention_data"]);
        if (unmention && ![unmention[@"id"] isKindOfClass:NSString.class]) {
            [dictionary removeObjectForKey:@"unmention_data"];
            changed = YES;
        }
    }

    id existing = dictionary[@"rest_id"];
    NSString* restID = ResultID(dictionary[@"result"]);
    if ((!existing || existing == NSNull.null) && restID) {
        dictionary[@"rest_id"] = restID;
        changed = YES;
    }
    return changed;
}

NSData* BHTAdaptWebTweetResponse(NSData* data, NSURL* url) {
    NSString* operation = url.lastPathComponent;
    NSString* mutation = [operation isEqualToString:@"CreateTweet"]       ? @"create_tweet"
                         : [operation isEqualToString:@"CreateNoteTweet"] ? @"notetweet_create"
                                                                          : nil;
    if (!data.length || !mutation || ![url.path.pathComponents containsObject:@"graphql"]) return data;

    NSDictionary* response = Dictionary([NSJSONSerialization JSONObjectWithData:data
                                                                        options:NSJSONReadingMutableContainers
                                                                          error:nil]);
    NSDictionary* payload = Dictionary(Dictionary(response[@"data"])[mutation]);
    // Make sure server errors stay the same
    if (!ResultID(Dictionary(payload[@"tweet_results"])[@"result"])) return data;
    if (!AdaptResultObjects(payload)) return data;
    return [NSJSONSerialization dataWithJSONObject:response options:0 error:nil] ?: data;
}
