//
//  ProfilesSettingsViewController.m
//  NeoFreeBird
//
//  Created by nyaathea
//

#import "Settings/Pages/ProfilesSettingsViewController.h"
#import <objc/runtime.h>
#import "Core/BHTBundle.h"
#import "Hooks/Profile/AccountCreationDate.h"

extern void applySquareAvatarsSetting(void);

static NSArray<NSString*>* ProfileFormatOptionKeys(BOOL editsTime) {
    if (editsTime) {
        return @[@"ACCOUNT_CREATION_DATE_NO_TIME", @"ACCOUNT_CREATION_DATE_24H",
                 @"ACCOUNT_CREATION_DATE_12H"];
    }
    return @[@"ACCOUNT_CREATION_DATE_DMY", @"ACCOUNT_CREATION_DATE_MDY",
             @"ACCOUNT_CREATION_DATE_YMD", @"ACCOUNT_CREATION_DATE_LONG",
             @"ACCOUNT_CREATION_DATE_DEFAULT"];
}

@implementation ProfilesSettingsViewController

- (NSString*)pageKey {
    return @"profiles";
}

- (void)switchChanged:(UISwitch*)sender {
    [super switchChanged:sender];
    NSString* key = objc_getAssociatedObject(sender, @"prefKey");
    if ([key isEqualToString:@"square_avatars"]) {
        applySquareAvatarsSetting();
    }
}

- (NSString*)subtitleForEntry:(NSDictionary*)entry {
    NSString* key = entry[@"key"];
    BOOL editsTime = [key isEqualToString:@"profile_time_format"];
    if (!editsTime && ![key isEqualToString:@"profile_date_style"]) {
        return [super subtitleForEntry:entry];
    }

    NSInteger style = NFBProfileDateStyle();
    NSInteger selection =
        editsTime ? NFBProfileTimeFormatForStyle(style) : NFBProfileDateFormatForStyle(style);
    NSString* optionKey = ProfileFormatOptionKeys(editsTime)[selection];
    return [[BHTBundle sharedBundle] localizedStringForKey:optionKey];
}

- (void)showProfileFormatPicker:(NSDictionary*)entry {
    BOOL editsTime = [entry[@"key"] isEqualToString:@"profile_time_format"];
    NSInteger style = NFBProfileDateStyle();
    NSInteger currentDate = NFBProfileDateFormatForStyle(style);
    NSInteger currentTime = NFBProfileTimeFormatForStyle(style);
    NSInteger selection = editsTime ? currentTime : currentDate;
    NSArray<NSString*>* keys = ProfileFormatOptionKeys(editsTime);
    BHTBundle* bundle = [BHTBundle sharedBundle];
    UIAlertController* alert = [UIAlertController
        alertControllerWithTitle:[bundle localizedStringForKey:entry[@"titleKey"]]
                         message:nil
                  preferredStyle:UIAlertControllerStyleAlert];

    for (NSInteger i = 0; i < (NSInteger)keys.count; i++) {
        NSInteger dateFormat = editsTime ? currentDate : i;
        NSInteger timeFormat = editsTime ? i : currentTime;
        UIAlertAction* choice =
            [UIAlertAction actionWithTitle:[bundle localizedStringForKey:keys[i]]
                                     style:UIAlertActionStyleDefault
                                   handler:^(UIAlertAction* action) {
                                       NFBSaveProfileDateFormats(dateFormat, timeFormat);
                                       [self.tableView reloadData];
                                   }];
        [alert addAction:choice];
        if (i == selection) {
            alert.preferredAction = choice;
        }
    }

    [alert addAction:[UIAlertAction actionWithTitle:[bundle localizedStringForKey:@"CANCEL_ACTION_LABEL"]
                                              style:UIAlertActionStyleCancel
                                            handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

@end
