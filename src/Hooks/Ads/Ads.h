#import "../HookHelpers.h"
#import "ImmersiveTimeline.h"

BOOL StatusItemIsPromoted(id item);
BOOL ImmersiveCardIsPromoted(id card);
void RemovePromotedImmersiveCards(id viewController);
NSArray* FilteredSections(TFNItemsDataViewController* dataViewController,
                          NSArray* sections);
