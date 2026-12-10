#import <assert.h>
#import "Hooks/WebCreateTweet/TweetResponse.h"

static NSData* JSONData(id value) {
    NSData* data = [NSJSONSerialization dataWithJSONObject:value options:0 error:nil];
    assert(data);
    return data;
}

static NSDictionary* JSONObject(NSData* data) {
    return [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
}

int main(void) {
    @autoreleasepool {
        NSDictionary* tweet = @{
            @"__typename": @"Tweet",
            @"rest_id": @"1234567890123456789",
            @"legacy": @{@"full_text": @"Test tweet"},
            @"unmention_data": @{@"id": @"unmention-id", @"hydrate": @{}},
            @"core": @{@"user_results": @{@"result": @{@"__typename": @"User", @"rest_id": @"456"}}},
            @"note_tweet": @{@"note_tweet_results": @{@"result": @{@"rest_id": @"789"}}},
            @"quoted_tweet_results": @{@"rest_id": @"999", @"result": @{@"rest_id": @"999"}},
            @"attachments": @[@{@"tweet_results": @{@"rest_id": NSNull.null, @"result": @{@"rest_id": @"321"}}}]
        };
        for (NSString* operation in @[@"CreateTweet", @"CreateNoteTweet"]) {
            NSString* mutation = [operation isEqualToString:@"CreateTweet"] ? @"create_tweet" : @"notetweet_create";
            NSURL* url = [NSURL URLWithString:[@"https://x.com/i/api/graphql/fixed-id/" stringByAppendingString:operation]];

            // Based off a test tweet
            NSDictionary* webTweet = @{
                @"rest_id": @"1234567890123456789",
                @"legacy": @{@"id_str": @"1234567890123456789", @"full_text": @"Test tweet"},
                @"core": @{@"user_results": @{@"result": @{@"__typename": @"User", @"rest_id": @"456"}}},
                @"unmention_data": @{},
                @"unmention_info": @{}
            };
            NSData* webResponse = JSONData(@{@"data": @{mutation: @{@"tweet_results": @{@"result": webTweet}}}});
            NSDictionary* nativeResults = JSONObject(BHTAdaptWebTweetResponse(webResponse, url))[@"data"][mutation][@"tweet_results"];
            NSDictionary* nativeTweet = nativeResults[@"result"];
            assert([nativeTweet[@"__typename"] isEqual:@"Tweet"]);
            assert([nativeResults[@"rest_id"] isEqual:webTweet[@"rest_id"]]);
            assert([nativeTweet[@"core"][@"user_results"][@"rest_id"] isEqual:@"456"]);
            assert(!nativeTweet[@"unmention_data"]);
            assert([nativeTweet[@"unmention_info"] isEqual:webTweet[@"unmention_info"]]);
            assert(!JSONObject(webResponse)[@"data"][mutation][@"tweet_results"][@"result"][@"__typename"]);

            for (NSNumber* wrapped in @[@NO, @YES]) {
                NSDictionary* result = wrapped.boolValue ? @{@"__typename": @"TweetWithVisibilityResults", @"tweet": tweet} : tweet;
                NSDictionary* input = @{@"data": @{mutation: @{@"tweet_results": @{@"result": result}}},
                                        @"extensions": @{@"keep": @YES}};
                NSData* original = JSONData(input);
                NSData* adapted = BHTAdaptWebTweetResponse(original, url);
                NSDictionary* response = JSONObject(adapted);
                NSDictionary* results = response[@"data"][mutation][@"tweet_results"];
                assert([results[@"rest_id"] isEqual:tweet[@"rest_id"]]);
                NSDictionary* post = wrapped.boolValue ? results[@"result"][@"tweet"] : results[@"result"];
                assert([post[@"core"][@"user_results"][@"rest_id"] isEqual:@"456"]);
                assert([post[@"note_tweet"][@"note_tweet_results"][@"rest_id"] isEqual:@"789"]);
                assert([post[@"quoted_tweet_results"] isEqual:tweet[@"quoted_tweet_results"]]);
                assert([post[@"unmention_data"] isEqual:tweet[@"unmention_data"]]);
                assert([post[@"__typename"] isEqual:@"Tweet"]);
                assert([results[@"result"][@"__typename"] isEqual:result[@"__typename"]]);
                assert([post[@"attachments"][0][@"tweet_results"][@"rest_id"] isEqual:@"321"]);
                assert([response[@"extensions"] isEqual:input[@"extensions"]]);
                assert([JSONObject(original) isEqual:input]);
                assert(BHTAdaptWebTweetResponse(adapted, url) == adapted);

                // Partial GraphQL errors are preserved even when a post is returned.
                NSMutableDictionary* partial = [input mutableCopy];
                partial[@"errors"] = @[@{@"message": @"Unavailable field",
                                         @"code": @123}];
                NSDictionary* adaptedPartial = JSONObject(BHTAdaptWebTweetResponse(JSONData(partial), url));
                assert([adaptedPartial[@"errors"] isEqual:partial[@"errors"]]);
            }

            for (id malformed in @[
                     @[], @{@"data": NSNull.null}, @{@"data": @{mutation: NSNull.null}},
                     @{@"data": @{mutation: @{@"tweet_results": NSNull.null}}},
                     @{@"data": @{mutation: @{@"tweet_results": @{@"result": @{@"__typename": @"TweetUnavailable"}}}}},
                     @{@"errors": @[@{@"message": @"Duplicate post",
                                      @"code": @187}]}
                 ]) {
                NSData* original = JSONData(malformed);
                assert(BHTAdaptWebTweetResponse(original, url) == original);
            }
            NSData* invalidJSON = [@"not json" dataUsingEncoding:NSUTF8StringEncoding];
            assert(BHTAdaptWebTweetResponse(invalidJSON, url) == invalidJSON);
            assert(BHTAdaptWebTweetResponse(nil, url) == nil);
        }

        NSData* unrelated = JSONData(@{@"data": @{@"create_tweet": @{@"tweet_results": @{@"result": tweet}}}});
        for (NSString* path in @[@"/i/api/graphql/id/TweetDetail", @"/other/CreateTweet", @"/i/api/graphql/id/CreateNoteTweet"]) {
            NSURL* url = [NSURL URLWithString:[@"https://x.com" stringByAppendingString:path]];
            assert(BHTAdaptWebTweetResponse(unrelated, url) == unrelated);
        }
        puts("Tweet response compatibility checks passed.");
    }
    return 0;
}
