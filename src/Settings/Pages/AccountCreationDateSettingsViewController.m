#import "Settings/Pages/AccountCreationDateSettingsViewController.h"
#import "Core/BHTBundle.h"
#import "Core/BHTSettings.h"
#import "Settings/ModernSettingsCells.h"

@implementation AccountCreationDateSettingsViewController

- (NSString*)pageKey {
    return @"account_creation_date";
}

- (NSArray<NSString*>*)dateKeys {
    return @[@"ACCOUNT_CREATION_DATE_DMY", @"ACCOUNT_CREATION_DATE_MDY",
             @"ACCOUNT_CREATION_DATE_YMD", @"ACCOUNT_CREATION_DATE_LONG"];
}

- (NSArray<NSString*>*)timeKeys {
    return @[@"ACCOUNT_CREATION_DATE_NO_TIME", @"ACCOUNT_CREATION_DATE_24H",
             @"ACCOUNT_CREATION_DATE_12H"];
}

- (NSString*)labelForKeys:(NSArray<NSString*>*)keys value:(NSInteger)value fallback:(NSInteger)fallback {
    if (value < 0 || value >= (NSInteger)keys.count) value = fallback;
    return [[BHTBundle sharedBundle] localizedStringForKey:keys[value]];
}

- (UITableViewCell*)tableView:(UITableView*)tableView cellForRowAtIndexPath:(NSIndexPath*)indexPath {
    NSDictionary* entry = self.visibleToggles[indexPath.row];
    NSString* key = entry[@"key"];
    BOOL isDate = [key isEqualToString:@"account_creation_date_format"];
    if (isDate || [key isEqualToString:@"account_creation_date_time_format"]) {
        ModernSettingsCompactButtonCell* cell =
            [tableView dequeueReusableCellWithIdentifier:@"CompactButtonCell"
                                            forIndexPath:indexPath];
        NSString* titleKey = isDate ? @"ACCOUNT_CREATION_DATE_FORMAT_TITLE" : @"ACCOUNT_CREATION_DATE_TIME_FORMAT_TITLE";
        [cell configureWithTitle:[[BHTBundle sharedBundle] localizedStringForKey:titleKey]
                        subtitle:[self labelForKeys:isDate ? [self dateKeys] : [self timeKeys]
                                              value:[BHTSettings integerForKey:key]
                                           fallback:isDate ? 0 : 1]];
        return cell;
    }
    return [super tableView:tableView cellForRowAtIndexPath:indexPath];
}

- (void)showPickerForKey:(NSString*)key titleKey:(NSString*)titleKey options:(NSArray<NSString*>*)options {
    BHTBundle* bundle = [BHTBundle sharedBundle];
    UIAlertController* alert = [UIAlertController
        alertControllerWithTitle:[bundle localizedStringForKey:titleKey]
                         message:nil
                  preferredStyle:UIAlertControllerStyleAlert];
    [options enumerateObjectsUsingBlock:^(NSString* labelKey, NSUInteger index, BOOL* stop) {
        [alert addAction:[UIAlertAction actionWithTitle:[bundle localizedStringForKey:labelKey]
                                                  style:UIAlertActionStyleDefault
                                                handler:^(UIAlertAction* action) {
                                                    [[NSUserDefaults standardUserDefaults] setInteger:(NSInteger)index forKey:key];
                                                    [self.tableView reloadData];
                                                }]];
    }];
    [alert addAction:[UIAlertAction actionWithTitle:[bundle localizedStringForKey:@"CANCEL_ACTION_LABEL"]
                                              style:UIAlertActionStyleCancel
                                            handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)showDateFormatPicker:(NSDictionary*)sender {
    [self showPickerForKey:@"account_creation_date_format"
                  titleKey:@"ACCOUNT_CREATION_DATE_FORMAT_TITLE"
                   options:[self dateKeys]];
}

- (void)showTimeFormatPicker:(NSDictionary*)sender {
    [self showPickerForKey:@"account_creation_date_time_format"
                  titleKey:@"ACCOUNT_CREATION_DATE_TIME_FORMAT_TITLE"
                   options:[self timeKeys]];
}

@end
