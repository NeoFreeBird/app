#import <Foundation/Foundation.h>

BOOL IsImmersiveTimelineURL(NSURL* url);
id RemovePromotedEntries(id node, BOOL* removed);
void FilterImmersiveArray(id coordinator, const char* field, BOOL (*isAd)(id));
