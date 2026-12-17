//
//  ProfilesSettingsViewController.m
//  NeoFreeBird
//
//  Created by nyaathea
//

#import "Settings/Pages/ProfilesSettingsViewController.h"
#import "Core/BHTBundle.h"
#import "Headers/TWHeaders.h"
#import "Hooks/Profile/AccountCreationDate.h"

extern void applySquareAvatarsSetting(void);

@implementation ProfilesSettingsViewController

- (NSString*)pageKey {
    return @"profiles";
}

- (void)switchChanged:(UISwitch*)sender {
    NSString* key = objc_getAssociatedObject(sender, @"prefKey");
    if ([key isEqualToString:@"profile_date_style"]) {
        // Zero means off. Save a format only after both choices are confirmed.
        if (sender.isOn) {
            [self showProfileDatePicker];
        } else {
            [[NSUserDefaults standardUserDefaults] setInteger:0 forKey:key];
        }
        return;
    }

    [super switchChanged:sender];
    if ([key isEqualToString:@"square_avatars"]) {
        applySquareAvatarsSetting();
    }
}

- (void)pickProfileFormat:(NSArray<NSString*>*)keys
                    title:(NSString*)title
               completion:(void (^)(NSInteger))completion {
    BHTBundle* bundle = [BHTBundle sharedBundle];
    UIAlertController* alert = [UIAlertController
        alertControllerWithTitle:[bundle localizedStringForKey:title]
                         message:nil
                  preferredStyle:UIAlertControllerStyleAlert];
    for (NSInteger i = 0; i < (NSInteger)keys.count; i++) {
        NSString* label = [bundle localizedStringForKey:keys[i]];
        [alert addAction:[UIAlertAction actionWithTitle:label
                                                  style:UIAlertActionStyleDefault
                                                handler:^(UIAlertAction* action) {
                                                    completion(i);
                                                }]];
    }
    [alert addAction:[UIAlertAction actionWithTitle:[bundle localizedStringForKey:@"CANCEL_ACTION_LABEL"]
                                              style:UIAlertActionStyleCancel
                                            handler:^(UIAlertAction* action) {
                                                [self.tableView reloadData];
                                            }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)showProfileDatePicker {
    NSArray* dates = @[@"ACCOUNT_CREATION_DATE_DMY", @"ACCOUNT_CREATION_DATE_MDY",
                       @"ACCOUNT_CREATION_DATE_YMD", @"ACCOUNT_CREATION_DATE_LONG"];
    NSArray* times = @[@"ACCOUNT_CREATION_DATE_NO_TIME", @"ACCOUNT_CREATION_DATE_24H",
                       @"ACCOUNT_CREATION_DATE_12H"];
    [self pickProfileFormat:dates
                      title:@"ACCOUNT_CREATION_DATE_FORMAT_TITLE"
                 completion:^(NSInteger day) {
                     [self pickProfileFormat:times
                                       title:@"ACCOUNT_CREATION_DATE_TIME_FORMAT_TITLE"
                                  completion:^(NSInteger time) {
                                      NSInteger style = 1 + day * NFBTimeFormats + time;
                                      [[NSUserDefaults standardUserDefaults] setInteger:style forKey:@"profile_date_style"];
                                      [self.tableView reloadData];
                                  }];
                 }];
}

@end
