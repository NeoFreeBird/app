#import "TweetResponse.h"

void BHTShowSendDiagnostic(NSString* text);

static NSDictionary* Dictionary(id value) {
    return [value isKindOfClass:NSDictionary.class] ? value : nil;
}

static NSString* ResultID(id value) {
    NSDictionary* result = Dictionary(value);
    id restID = result[@"rest_id"] ?: Dictionary(result[@"tweet"])[@"rest_id"];
    return [restID isKindOfClass:NSString.class] && [restID length] ? restID : nil;
}

// X's new web mutation answers with a slimmed-down shape (details/counts/perspective, user
// core/profile_bio ...). The native decoder still wants the classic "legacy" objects, so
// they are rebuilt from the new fields.
static NSNumber* NFBNumber(id value) {
    return [value isKindOfClass:NSNumber.class] ? value : @0;
}

static NSString* NFBLegacyDate(unsigned long long milliseconds) {
    static NSDateFormatter* formatter;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        formatter = [NSDateFormatter new];
        formatter.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
        formatter.timeZone = [NSTimeZone timeZoneForSecondsFromGMT:0];
        formatter.dateFormat = @"EEE MMM dd HH:mm:ss Z yyyy";
    });
    return [formatter stringFromDate:[NSDate dateWithTimeIntervalSince1970:milliseconds / 1000.0]];
}

static BOOL NFBLegacyizeUser(NSMutableDictionary* user) {
    NSDictionary* core = Dictionary(user[@"core"]);
    if (![core[@"screen_name"] isKindOfClass:NSString.class]) return NO;
    if ([Dictionary(user[@"legacy"])[@"screen_name"] isKindOfClass:NSString.class]) return NO;

    NSString* restID = [user[@"rest_id"] isKindOfClass:NSString.class] ? user[@"rest_id"] : @"0";
    unsigned long long snowflake = strtoull(restID.UTF8String, NULL, 10);
    NSDictionary* counts = Dictionary(user[@"relationship_counts"]);
    NSMutableDictionary* legacy = [NSMutableDictionary dictionary];
    legacy[@"name"] = core[@"name"] ?: @"";
    legacy[@"screen_name"] = core[@"screen_name"];
    legacy[@"description"] = Dictionary(user[@"profile_bio"])[@"description"] ?: @"";
    legacy[@"location"] = Dictionary(user[@"location"])[@"location"] ?: @"";
    legacy[@"profile_image_url_https"] = Dictionary(user[@"avatar"])[@"image_url"] ?: @"";
    legacy[@"protected"] = Dictionary(user[@"privacy"])[@"protected"] ?: @NO;
    legacy[@"followers_count"] = NFBNumber(counts[@"followers"]);
    legacy[@"normal_followers_count"] = NFBNumber(counts[@"followers"]);
    legacy[@"friends_count"] = NFBNumber(counts[@"following"]);
    legacy[@"statuses_count"] = NFBNumber(Dictionary(user[@"tweet_counts"])[@"tweets"]);
    legacy[@"created_at"] = NFBLegacyDate(((snowflake >> 22) + 1288834974657ULL));
    for (NSString* key in @[@"fast_followers_count", @"favourites_count", @"listed_count", @"media_count"]) {
        legacy[key] = @0;
    }
    for (NSString* key in @[@"default_profile", @"default_profile_image", @"has_custom_timelines", @"is_translator",
                            @"possibly_sensitive", @"verified", @"want_retweets"]) {
        legacy[key] = @NO;
    }
    legacy[@"translator_type"] = @"none";
    legacy[@"profile_interstitial_type"] = @"";
    legacy[@"pinned_tweet_ids_str"] = @[];
    legacy[@"withheld_in_countries"] = @[];
    legacy[@"entities"] = @{@"description" : @{@"urls" : @[]}};
    user[@"legacy"] = legacy;
    if (!user[@"is_blue_verified"]) {
        user[@"is_blue_verified"] = Dictionary(user[@"verification"])[@"is_blue_verified"] ?: @NO;
    }
    return YES;
}

static BOOL NFBLegacyizeTweet(NSMutableDictionary* tweet) {
    NSDictionary* details = Dictionary(tweet[@"details"]);
    if (![tweet[@"rest_id"] isKindOfClass:NSString.class] || ![details[@"full_text"] isKindOfClass:NSString.class]) return NO;
    if ([Dictionary(tweet[@"legacy"])[@"full_text"] isKindOfClass:NSString.class]) return NO;

    NSDictionary* counts = Dictionary(tweet[@"counts"]);
    NSDictionary* perspective = Dictionary(tweet[@"perspective"]);
    NSMutableDictionary* legacy = [Dictionary(tweet[@"legacy"]) mutableCopy] ?: [NSMutableDictionary dictionary];
    NSString* fullText = details[@"full_text"];
    legacy[@"full_text"] = fullText;
    legacy[@"id_str"] = tweet[@"rest_id"];
    if (!legacy[@"conversation_id_str"]) legacy[@"conversation_id_str"] = tweet[@"rest_id"];
    if (!legacy[@"lang"]) legacy[@"lang"] = @"und";
    legacy[@"display_text_range"] = details[@"display_text_range"] ?: @[@0, @(fullText.length)];
    if (!legacy[@"created_at"]) {
        legacy[@"created_at"] = NFBLegacyDate([NFBNumber(details[@"created_at_ms"]) unsignedLongLongValue]);
    }
    NSString* authorID = Dictionary(Dictionary(Dictionary(tweet[@"core"])[@"user_results"])[@"result"])[@"rest_id"];
    if ([authorID isKindOfClass:NSString.class]) legacy[@"user_id_str"] = authorID;
    legacy[@"favorite_count"] = NFBNumber(counts[@"favorite_count"]);
    legacy[@"retweet_count"] = NFBNumber(counts[@"retweet_count"]);
    legacy[@"reply_count"] = NFBNumber(counts[@"reply_count"]);
    legacy[@"quote_count"] = NFBNumber(counts[@"quote_count"]);
    legacy[@"bookmark_count"] = NFBNumber(counts[@"bookmark_count"]);
    legacy[@"favorited"] = perspective[@"favorited"] ?: @NO;
    legacy[@"retweeted"] = perspective[@"retweeted"] ?: @NO;
    legacy[@"bookmarked"] = perspective[@"bookmarked"] ?: @NO;
    legacy[@"is_quote_status"] = @NO;
    legacy[@"possibly_sensitive"] = @NO;
    NSMutableDictionary* entities = [Dictionary(legacy[@"entities"]) mutableCopy] ?: [NSMutableDictionary dictionary];
    if (!entities[@"hashtags"]) entities[@"hashtags"] = details[@"hashtag_entities"] ?: @[];
    if (!entities[@"symbols"]) entities[@"symbols"] = @[];
    if (!entities[@"urls"]) entities[@"urls"] = tweet[@"url_entities"] ?: @[];
    if (!entities[@"user_mentions"]) entities[@"user_mentions"] = tweet[@"mention_entities"] ?: @[];
    legacy[@"entities"] = entities;
    tweet[@"legacy"] = legacy;
    if (!tweet[@"source"]) tweet[@"source"] = @"<a href=\"https://x.com\" rel=\"nofollow\">X</a>";
    return YES;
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
    changed |= NFBLegacyizeUser(dictionary);
    changed |= NFBLegacyizeTweet(dictionary);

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
    static BOOL shownOnce = NO;
    if (!shownOnce && (!response[@"errors"] || response[@"data"])) {
        shownOnce = YES;
        NSData* part = data.length > 5000 ? [data subdataWithRange:NSMakeRange(0, 5000)] : data;
        NSString* text = [[NSString alloc] initWithData:part encoding:NSUTF8StringEncoding];
        BHTShowSendDiagnostic([NSString stringWithFormat:@"X response to %@ (%lu bytes):\n%@", operation,
                                                          (unsigned long)data.length, text ?: @"(no text)"]);
    }
    // Make sure server errors stay the same
    if (!ResultID(Dictionary(payload[@"tweet_results"])[@"result"])) return data;
    if (!AdaptResultObjects(payload)) return data;
    return [NSJSONSerialization dataWithJSONObject:response options:0 error:nil] ?: data;
}
