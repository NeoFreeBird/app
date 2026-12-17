#import <Foundation/Foundation.h>

// Zero keeps the native date. Each date format has three time choices.
enum { NFBDateFormats = 4,
       NFBTimeFormats = 3 };
NSInteger NFBProfileDateStyle(void);
NSString* NFBFormatAccountCreationDate(NSDate* date, NSInteger style);
