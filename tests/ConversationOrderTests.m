#import "Hooks/ReplySorting/ConversationOrder.h"

static NSDictionary* NativePost(NSString* statusID, NSString* sortIndex, NSDictionary* result) {
    return @{
        @"entry_id": [@"tweet-" stringByAppendingString:statusID],
        @"sort_index": sortIndex,
        @"content": @{@"content": @{@"tweet_results": @{@"result": result}}},
    };
}

static NSData* Response(NSArray* entries, NSString* typeKey) {
    return [NSJSONSerialization dataWithJSONObject:@{
        @"data": @{@"threaded_conversation_with_injections_v2": @{@"instructions": @[
            @{typeKey: @"TimelineAddEntries", @"entries": entries},
        ]}},
    }
                                           options:0
                                             error:nil];
}

static NSArray* Entries(NSData* data) {
    NSDictionary* json = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    return json[@"data"][@"threaded_conversation_with_injections_v2"][@"instructions"][0][@"entries"];
}

int main(void) {
    @autoreleasepool {
        NSDictionary* likes = @{@"ranking_mode": @"Likes", @"focal_tweet_id": @"300"};
        NSDictionary* root = NativePost(@"100", @"9", @{});
        NSDictionary* parentResult = @{@"reply_to_results": @{@"rest_id": @"100"}};
        NSDictionary* parent = NativePost(@"200", @"10", parentResult);
        NSDictionary* focalResult = @{@"tweet": @{@"legacy": @{@"in_reply_to_status_id_str": @"200"}}};
        NSDictionary* focal = NativePost(@"300", @"100000000000000000001", focalResult);
        NSDictionary* module = @{@"entry_id": @"conversationthread-350", @"sort_index": @"8"};
        NSDictionary* reply = NativePost(@"350", @"7", @{});
        NSData* input = Response(@[focal, parent, module, root, reply], @"__typename");
        NSData* fixed = RepairLikedConversationOrder(input, likes);
        NSArray* result = Entries(fixed);
        assert([result[0] isEqual:NativePost(@"100", @"100000000000000000001", @{})]);
        assert([result[1] isEqual:parent]);
        assert([result[2] isEqual:module]);
        assert([result[3] isEqual:NativePost(@"300", @"9", focalResult)]);
        assert([result[4] isEqual:reply]);
        assert(RepairLikedConversationOrder(fixed, likes) == fixed);

        NSMutableDictionary* nextPage = [likes mutableCopy];
        nextPage[@"cursor"] = @"older";
        NSData* older = RepairLikedConversationOrder(Response(@[parent, root], @"__typename"), nextPage);
        assert([Entries(older)[0] isEqual:NativePost(@"100", @"10", @{})]);

        NSData* malformed = Response(@[NativePost(@"100", @"invalid", @{}), parent], @"__typename");
        assert(RepairLikedConversationOrder(malformed, likes) == malformed);
        NSData* unrelated = Response(@[root, NativePost(@"200", @"10", @{@"legacy": @{@"in_reply_to_status_id_str": @"175"}})], @"__typename");
        assert(RepairLikedConversationOrder(unrelated, likes) == unrelated);

        NSDictionary* webRoot = @{@"entryId": @"tweet-100", @"sortIndex": @"10"};
        NSDictionary* webFocal = @{
            @"entryId": @"tweet-300",
            @"sortIndex": @"11",
            @"content": @{@"itemContent": @{@"tweet_results": @{@"result": @{
                @"legacy": @{@"in_reply_to_status_id_str": @"100"},
            }}}},
        };
        NSData* web = RepairLikedConversationOrder(Response(@[webFocal, webRoot], @"type"),
                                                   @{@"rankingMode": @"Likes", @"focalTweetId": @"300"});
        assert([Entries(web)[0] isEqual:(@{@"entryId": @"tweet-100", @"sortIndex": @"11"})]);

        for (NSString* mode in @[@"Relevance", @"Recency"]) {
            NSDictionary* other = @{@"ranking_mode": mode, @"focal_tweet_id": @"300"};
            assert(RepairLikedConversationOrder(input, other) == input);
        }
    }
    puts("Conversation order regression checks passed.");
}
