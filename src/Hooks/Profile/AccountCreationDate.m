#import "AccountCreationDate.h"
#import "Core/BHTSettings.h"

NSInteger NFBProfileDateStyle(void) {
    if (![BHTSettings boolForKey:@"copy_profile_info"]) return 0;
    NSInteger style = [BHTSettings integerForKey:@"profile_date_style"];
    return (style > 0 && style <= NFBDateFormats * NFBTimeFormats) ? style : 0;
}

NSString* NFBFormatAccountCreationDate(NSDate* date, NSInteger style) {
    if (![date isKindOfClass:[NSDate class]] || style < 1 ||
        style > NFBDateFormats * NFBTimeFormats) return nil;

    NSInteger dateFormat = (style - 1) / NFBTimeFormats;
    NSInteger timeFormat = (style - 1) % NFBTimeFormats;
    NSDateFormatter* formatter = [[NSDateFormatter alloc] init];
    NSLocale* posix = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    formatter.locale = dateFormat == 3 ? [NSLocale currentLocale] : posix;
    formatter.calendar = [[NSCalendar alloc] initWithCalendarIdentifier:NSCalendarIdentifierGregorian];
    formatter.timeZone = [NSTimeZone localTimeZone];
    if (dateFormat == 3) {
        formatter.dateStyle = NSDateFormatterLongStyle;
    } else {
        formatter.dateFormat = @[@"dd/MM/yyyy", @"MM/dd/yyyy", @"yyyy-MM-dd"][dateFormat];
    }
    NSString* day = [formatter stringFromDate:date];
    if (timeFormat == 0) return day;

    // Honor the explicit 12/24-hour choice even when the device setting differs.
    formatter.locale = posix;
    formatter.dateFormat = timeFormat == 2 ? @"h:mm a" : @"HH:mm";
    return [NSString stringWithFormat:@"%@ %@", day, [formatter stringFromDate:date]];
}
