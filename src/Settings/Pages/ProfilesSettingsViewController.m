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
#import "Settings/ModernSettingsCells.h"

extern void applySquareAvatarsSetting(void);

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

- (UITableViewCell*)tableView:(UITableView*)tableView
        cellForRowAtIndexPath:(NSIndexPath*)indexPath {
    NSDictionary* row = self.visibleToggles[indexPath.row];
    if (![row[@"key"] isEqualToString:@"profile_date_style"]) {
        return [super tableView:tableView cellForRowAtIndexPath:indexPath];
    }
    ModernSettingsTableViewCell* cell =
        [tableView dequeueReusableCellWithIdentifier:@"ButtonCell"
                                        forIndexPath:indexPath];
    BHTBundle* bundle = [BHTBundle sharedBundle];
    NSString* detail = [bundle localizedStringForKey:@"ACCOUNT_CREATION_DATE_DETAIL"];
    NSString* preview = NFBFormatAccountCreationDate([NSDate date], NFBProfileDateStyle());
    NSString* value = preview ?: [bundle localizedStringForKey:@"GENERIC_OFF_LABEL"];
    [cell configureWithTitle:[bundle localizedStringForKey:row[@"titleKey"]]
                    subtitle:[NSString stringWithFormat:@"%@\n%@", detail, value]
                    iconName:nil];
    cell.lastInSection = indexPath.row == (NSInteger)self.visibleToggles.count - 1;
    return cell;
}

- (void)selectDateStyle:(NSInteger)style {
    [[NSUserDefaults standardUserDefaults] setInteger:style forKey:@"profile_date_style"];
    [self.tableView reloadData];
}

- (void)pickProfileFormat:(NSArray<NSString*>*)keys
                    title:(NSString*)title
                 selected:(NSInteger)selected
               completion:(void (^)(NSInteger))completion {
    BHTBundle* bundle = [BHTBundle sharedBundle];
    UIAlertController* alert = [UIAlertController
        alertControllerWithTitle:[bundle localizedStringForKey:title]
                         message:nil
                  preferredStyle:UIAlertControllerStyleAlert];
    for (NSInteger i = 0; i < (NSInteger)keys.count; i++) {
        NSString* label = [bundle localizedStringForKey:keys[i]];
        if (i == selected) label = [@"✓ " stringByAppendingString:label];
        [alert addAction:[UIAlertAction actionWithTitle:label
                                                  style:UIAlertActionStyleDefault
                                                handler:^(UIAlertAction* action) {
                                                    completion(i);
                                                }]];
    }
    [alert addAction:[UIAlertAction actionWithTitle:[bundle localizedStringForKey:@"CANCEL_ACTION_LABEL"]
                                              style:UIAlertActionStyleCancel
                                            handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)showProfileDatePicker:(NSDictionary*)sender {
    NSArray* dates = @[@"GENERIC_OFF_LABEL", @"ACCOUNT_CREATION_DATE_DMY",
                       @"ACCOUNT_CREATION_DATE_MDY", @"ACCOUNT_CREATION_DATE_YMD",
                       @"ACCOUNT_CREATION_DATE_LONG"];
    NSArray* times = @[@"ACCOUNT_CREATION_DATE_NO_TIME", @"ACCOUNT_CREATION_DATE_24H",
                       @"ACCOUNT_CREATION_DATE_12H"];
    NSInteger style = NFBProfileDateStyle();
    [self pickProfileFormat:dates
                      title:@"ACCOUNT_CREATION_DATE_FORMAT_TITLE"
                   selected:style ? 1 + (style - 1) / NFBTimeFormats : 0
                 completion:^(NSInteger day) {
                     if (!day) {
                         [self selectDateStyle:0];
                         return;
                     }
                     // Save only the complete selection so cancelling either prompt is harmless.
                     [self pickProfileFormat:times
                                       title:@"ACCOUNT_CREATION_DATE_TIME_FORMAT_TITLE"
                                    selected:style ? (style - 1) % NFBTimeFormats : -1
                                  completion:^(NSInteger time) {
                                      [self selectDateStyle:1 + (day - 1) * NFBTimeFormats + time];
                                  }];
                 }];
}

@end
