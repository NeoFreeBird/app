#import "AccountCreationDate.h"
#import "Core/BHTSettings.h"

NSString* NFBFormatAccountCreationDate(NSDate* date) {
    if (![date isKindOfClass:[NSDate class]]) return nil;

    NSDateFormatter* formatter = [[NSDateFormatter alloc] init];
    NSInteger dateFormat = [BHTSettings integerForKey:@"account_creation_date_format"];
    formatter.locale = dateFormat == 3 ? [NSLocale autoupdatingCurrentLocale] : [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    formatter.calendar = [[NSCalendar alloc] initWithCalendarIdentifier:NSCalendarIdentifierGregorian];
    formatter.timeZone = [NSTimeZone localTimeZone];
    switch (dateFormat) {
        case 1:
            formatter.dateFormat = @"MM/dd/yyyy";
            break;
        case 2:
            formatter.dateFormat = @"yyyy-MM-dd";
            break;
        case 3:
            formatter.dateStyle = NSDateFormatterLongStyle;
            break;
        default:
            formatter.dateFormat = @"dd/MM/yyyy";
            break;
    }
    NSString* dateString = [formatter stringFromDate:date];

    NSInteger timeFormat = [BHTSettings integerForKey:@"account_creation_date_time_format"];
    if (timeFormat == 0) return dateString;
    // POSIX prevents the system's 12/24-hour override from changing the user's explicit choice.
    formatter.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    formatter.calendar = [[NSCalendar alloc] initWithCalendarIdentifier:NSCalendarIdentifierGregorian];
    formatter.timeZone = [NSTimeZone localTimeZone];
    formatter.dateFormat = timeFormat == 2 ? @"h:mm a" : @"HH:mm";
    return [NSString stringWithFormat:@"%@ %@", dateString, [formatter stringFromDate:date]];
}
