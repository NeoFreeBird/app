#import "ConversationOrder.h"

static NSDictionary* JSONDictionary(id value) {
    return [value isKindOfClass:NSDictionary.class] ? value : nil;
}

static NSString* DecimalString(id value) {
    if (![value isKindOfClass:NSString.class] || ![value length]) return nil;
    NSString* string = value;
    if (string.length > 1 && [string hasPrefix:@"0"]) return nil;
    NSCharacterSet* nonDigits = [NSCharacterSet characterSetWithCharactersInString:@"0123456789"].invertedSet;
    return [string rangeOfCharacterFromSet:nonDigits].location == NSNotFound ? string : nil;
}

static NSComparisonResult CompareDecimalStrings(NSString* a, NSString* b) {
    if (a.length < b.length) return NSOrderedAscending;
    if (a.length > b.length) return NSOrderedDescending;
    return [a compare:b options:NSLiteralSearch];
}

static NSString* ReplyToID(NSDictionary* entry) {
    NSDictionary* content = JSONDictionary(entry[@"content"]);
    NSDictionary* item = JSONDictionary(content[@"content"] ?: content[@"itemContent"]);
    NSDictionary* result = JSONDictionary(JSONDictionary(item[@"tweet_results"] ?: item[@"tweetResults"])[@"result"]);
    NSDictionary* tweet = JSONDictionary(result[@"tweet"]) ?: result;
    return DecimalString(JSONDictionary(tweet[@"reply_to_results"])[@"rest_id"]) ?: DecimalString(JSONDictionary(tweet[@"legacy"])[@"in_reply_to_status_id_str"]);
}

static BOOL RepairAncestorEntries(NSMutableArray* entries, NSString* focalID) {
    NSMutableDictionary<NSString*, NSDictionary*>* posts = [NSMutableDictionary dictionary];
    NSMutableIndexSet* positions = [NSMutableIndexSet indexSet];
    NSMutableArray<NSString*>* sortIndexes = [NSMutableArray array];

    for (NSUInteger i = 0; i < entries.count; i++) {
        NSDictionary* entry = JSONDictionary(entries[i]);
        id entryID = entry[@"entry_id"] ?: entry[@"entryId"];
        if (![entryID isKindOfClass:NSString.class] || ![entryID hasPrefix:@"tweet-"]) continue;

        NSString* statusID = DecimalString([entryID substringFromIndex:6]);
        if (!statusID || CompareDecimalStrings(statusID, focalID) == NSOrderedDescending) continue;

        NSString* sortIndex = DecimalString(entry[@"sort_index"] ?: entry[@"sortIndex"]);
        if (!sortIndex || posts[statusID]) return NO;

        posts[statusID] = entry;
        [positions addIndex:i];
        [sortIndexes addObject:sortIndex];
    }
    if (posts.count < 2) return NO;

    // Top-level post IDs give the parent-first order, even on pages above the
    // focal post. Check any reply links in the response before moving entries.
    NSArray<NSString*>* orderedIDs = [posts.allKeys sortedArrayUsingComparator:^NSComparisonResult(NSString* a, NSString* b) {
        return CompareDecimalStrings(a, b);
    }];
    for (NSUInteger i = 1; i < orderedIDs.count; i++) {
        NSString* parent = ReplyToID(posts[orderedIDs[i]]);
        if (parent && ![parent isEqualToString:orderedIDs[i - 1]]) return NO;
    }

    // Reassign the same sort indexes so X builds connectors from the repaired
    // order. Only the slots occupied by the focal post and its ancestors move.
    [sortIndexes sortUsingComparator:^NSComparisonResult(NSString* a, NSString* b) {
        return CompareDecimalStrings(b, a);
    }];
    BOOL changed = NO;
    NSUInteger position = positions.firstIndex;
    for (NSUInteger i = 0; i < orderedIDs.count; i++) {
        NSDictionary* post = posts[orderedIDs[i]];
        NSString* sortKey = post[@"sort_index"] ? @"sort_index" : @"sortIndex";
        if (entries[position] != post || ![post[sortKey] isEqualToString:sortIndexes[i]]) {
            NSMutableDictionary* updated = [post mutableCopy];
            updated[sortKey] = sortIndexes[i];
            entries[position] = updated;
            changed = YES;
        }
        position = [positions indexGreaterThanIndex:position];
    }
    return changed;
}

NSData* RepairLikedConversationOrder(NSData* data, NSDictionary* variables) {
    // The native operation uses snake_case request variables.
    id rankingMode = variables[@"ranking_mode"] ?: variables[@"rankingMode"];
    if (!data.length || ![rankingMode isEqual:@"Likes"]) return data;
    NSString* focalID = DecimalString(variables[@"focal_tweet_id"] ?: variables[@"focalTweetId"]);
    if (!focalID) return data;

    NSDictionary* response = JSONDictionary([NSJSONSerialization JSONObjectWithData:data
                                                                            options:NSJSONReadingMutableContainers
                                                                              error:nil]);
    NSDictionary* payload = JSONDictionary(response[@"data"]);
    NSDictionary* conversation = JSONDictionary(payload[@"threaded_conversation_with_injections_v2"] ?: payload[@"threadedConversationWithInjectionsV2"]);
    NSArray* instructions = conversation[@"instructions"];
    if (![instructions isKindOfClass:NSArray.class]) return data;

    BOOL changed = NO;
    for (id value in instructions) {
        NSDictionary* instruction = JSONDictionary(value);
        if (![(instruction[@"type"] ?: instruction[@"__typename"]) isEqual:@"TimelineAddEntries"]) continue;
        NSMutableArray* entries = instruction[@"entries"];
        if ([entries isKindOfClass:NSMutableArray.class]) {
            changed |= RepairAncestorEntries(entries, focalID);
        }
    }

    return changed ? ([NSJSONSerialization dataWithJSONObject:response options:0 error:nil] ?: data) : data;
}
