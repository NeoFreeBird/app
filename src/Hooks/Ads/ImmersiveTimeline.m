#import "ImmersiveTimeline.h"

BOOL IsImmersiveTimelineURL(NSURL* url) {
    NSArray* parts = url.path.pathComponents;
    return [parts containsObject:@"graphql"] &&
           [@[@"ImmersiveViewerExploreMixerTimeline", @"ImmersiveProfileViewer",
              @"ProfileUserVideoTimeline"]
               containsObject:parts.lastObject];
}

static NSDictionary* Dictionary(id value) {
    return [value isKindOfClass:NSDictionary.class] ? value : nil;
}

static BOOL IsPromotedEntry(NSDictionary* entry) {
    id entryID = entry[@"entry_id"] ?: entry[@"entryId"];
    if (![entryID isKindOfClass:NSString.class]) return NO;
    if ([entryID hasPrefix:@"promoted-tweet-"]) return YES;

    NSDictionary* content = Dictionary(entry[@"content"]);
    NSDictionary* item = Dictionary(content[@"content"] ?: content[@"itemContent"]);
    return Dictionary(item[@"promoted_metadata"]) ||
           Dictionary(item[@"promotedMetadata"]) ||
           Dictionary(content[@"promoted_metadata"]) ||
           Dictionary(content[@"promotedMetadata"]);
}

id RemovePromotedEntries(id node, BOOL* removed) {
    if ([node isKindOfClass:[NSArray class]]) {
        NSMutableArray* kept = [NSMutableArray array];
        for (id value in node) {
            if (IsPromotedEntry(Dictionary(value))) {
                *removed = YES;
                continue;
            }

            [kept addObject:RemovePromotedEntries(value, removed)];
        }
        return kept;
    }

    if ([node isKindOfClass:[NSDictionary class]]) {
        NSMutableDictionary* copy = [node mutableCopy];
        for (NSString* key in node) {
            copy[key] = RemovePromotedEntries(node[key], removed);
        }
        return copy;
    }

    return node;
}
