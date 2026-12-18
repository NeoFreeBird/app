#import "AccountCreationDate.h"
#import "Core/BHTSettings.h"

static BOOL NFBIsCustomDateStyle(NSInteger style) {
    return style > 0 && style <= (NFBDefaultDateFormat + 1) * NFBTimeFormats &&
           style != 1 + NFBDefaultDateFormat * NFBTimeFormats;
}

NSInteger NFBProfileDateStyle(void) {
    if (![BHTSettings boolForKey:@"copy_profile_info"]) return 0;
    NSInteger style = [BHTSettings integerForKey:@"profile_date_style"];
    return NFBIsCustomDateStyle(style) ? style : 0;
}

NSInteger NFBProfileDateFormatForStyle(NSInteger style) {
    return style == 0 ? NFBDefaultDateFormat : (style - 1) / NFBTimeFormats;
}

NSInteger NFBProfileTimeFormatForStyle(NSInteger style) {
    return style == 0 ? 0 : (style - 1) % NFBTimeFormats;
}

void NFBSaveProfileDateFormats(NSInteger dateFormat, NSInteger timeFormat) {
    // Keep the saved values for existing date and time combinations.
    NSInteger style = dateFormat == NFBDefaultDateFormat && timeFormat == 0
                          ? 0
                          : 1 + dateFormat * NFBTimeFormats + timeFormat;
    [[NSUserDefaults standardUserDefaults] setInteger:style forKey:@"profile_date_style"];
}

NSString* NFBFormatAccountCreationDate(NSDate* date, NSInteger style) {
    if (![date isKindOfClass:[NSDate class]] || !NFBIsCustomDateStyle(style)) return nil;

    NSInteger dateFormat = NFBProfileDateFormatForStyle(style);
    NSInteger timeFormat = NFBProfileTimeFormatForStyle(style);
    // The native month-and-year label omits the day. Show a localized full
    // date when the user asks for a time with the default date format.
    BOOL usesLocalizedDate = dateFormat >= NFBLongDateFormat;
    NSDateFormatter* formatter = [[NSDateFormatter alloc] init];
    NSLocale* posix = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    formatter.locale = usesLocalizedDate ? [NSLocale currentLocale] : posix;
    formatter.calendar = [[NSCalendar alloc] initWithCalendarIdentifier:NSCalendarIdentifierGregorian];
    formatter.timeZone = [NSTimeZone localTimeZone];
    if (usesLocalizedDate) {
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
