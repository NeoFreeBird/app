#import <Foundation/Foundation.h>

// Zero keeps the native date. Each date format has three time choices.
enum { NFBLongDateFormat = 3,
       NFBDefaultDateFormat = 4,
       NFBTimeFormats = 3 };
NSInteger NFBProfileDateStyle(void);
NSInteger NFBProfileDateFormatForStyle(NSInteger style);
NSInteger NFBProfileTimeFormatForStyle(NSInteger style);
void NFBSaveProfileDateFormats(NSInteger dateFormat, NSInteger timeFormat);
NSString* NFBFormatAccountCreationDate(NSDate* date, NSInteger style);
