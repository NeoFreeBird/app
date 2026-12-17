#import "AccountCreationDate.h"
#import <objc/runtime.h>

@interface NSDate (NFBAccountCreationDate)
- (NSString*)tfs_monthYearDateStringNoTime;
@end

// Format the date while preserving the host app's join date button behavior.
%group NFBAccountCreationDateFormatter
%hook NSDate
- (NSString*)tfs_monthYearDateStringNoTime {
    NSString* formatted = NFBFormatAccountCreationDate(self, NFBProfileDateStyle());
    if (formatted.length) return formatted;
    return %orig;
}
%end
%end

    %ctor {
    Method method = class_getInstanceMethod([NSDate class], @selector(tfs_monthYearDateStringNoTime));
    if (method && method_getNumberOfArguments(method) == 2) {
        %init(NFBAccountCreationDateFormatter);
    }
}
