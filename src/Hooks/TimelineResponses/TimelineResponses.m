#import "TimelineResponses.h"
#import "../Ads/Ads.h"
#import "../ReplySorting/ConversationOrder.h"
#import "../Timeline/Timeline.h"

static NSData* DataByRemovingEntries(NSData* data, id (*removeEntries)(id node, BOOL* removed)) {
    id json = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    BOOL removed = NO;
    id filtered = json ? removeEntries(json, &removed) : nil;
    if (!removed) {
        return data;
    }
    return [NSJSONSerialization dataWithJSONObject:filtered options:0 error:nil] ?: data;
}

// What X should read instead of data, or data itself when nothing changes.
NSData* FilteredTimelineResponse(NSURLRequest* request, NSData* data) {
    if (!data.length || !IsGraphQLResponse(request.URL)) {
        return data;
    }

    NSString* operation = request.URL.lastPathComponent;
    if ([operation isEqualToString:@"ConversationTimeline"] || [operation isEqualToString:@"TweetDetail"]) {
        data = RepairLikedConversationOrder(data, GraphQLRequestVariables(request));
    }

    if ([BHTSettings boolForKey:@"hide_videos_for_you"]) {
        NSData* marker = [@"video-carousel-" dataUsingEncoding:NSUTF8StringEncoding];
        if ([data rangeOfData:marker options:0 range:NSMakeRange(0, data.length)].location !=
            NSNotFound) {
            data = DataByRemovingEntries(data, RemoveVideoCarouselEntries);
        }
    }

    if ([BHTSettings boolForKey:@"hide_promoted"] && IsImmersiveTimelineURL(request.URL)) {
        data = DataByRemovingEntries(data, RemovePromotedEntries);
    }

    return data;
}

id CompletionHandlerFilteringResponse(NSURLRequest* request, id completionHandler) {
    if (!completionHandler || !IsGraphQLResponse(request.URL)) {
        return completionHandler;
    }

    void (^original)(NSData*, NSURLResponse*, NSError*) = completionHandler;
    return [^(NSData* data, NSURLResponse* response, NSError* error) {
        original(FilteredTimelineResponse(request, data), response, error);
    } copy];
}
