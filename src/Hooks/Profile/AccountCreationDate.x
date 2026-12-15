#import "AccountCreationDate.h"
#import "Profile.h"

@interface NSDate (NFBAccountCreationDate)
- (NSString*)tfs_monthYearDateStringNoTime;
@end

@interface T1ProfileUserInfoView : UIView
- (NSDate*)createdDate;
- (id)createdDateButton;
- (void)nfb_copyAccountCreationDate:(id)sender;
@end

// Customize the profile date formatter while leaving other NSDate
// formatting methods unchanged. When disabled, use the original behavior.
%group NFBAccountCreationDateFormatter
%hook NSDate
- (NSString*)tfs_monthYearDateStringNoTime {
    if ([BHTSettings boolForKey:@"account_creation_date_enabled"]) {
        NSString* formatted = NFBFormatAccountCreationDate(self);
        if (formatted.length) return formatted;
    }
    return %orig;
}
%end
%end

    // The host supplies the selector when constructing its own bulletpoint
    // button. It need not be a UIControl.
    %group NFBAccountCreationDateButton
    %hook T1ProfileUserInfoView
- (id)_t1_buildBulletpointButtonWithLineBreakMode:(NSInteger)mode
                          accessibilityIdentifier:(NSString*)identifier
                                           action:(SEL)action {
    if ([BHTSettings boolForKey:@"account_creation_date_enabled"] &&
        [identifier isEqualToString:@"ProfileHeaderCreatedDate"]) {
        return %orig(mode, identifier, @selector(nfb_copyAccountCreationDate:));
    }
    return %orig;
}

%new
- (void)nfb_copyAccountCreationDate:(id)sender {
    if (![BHTSettings boolForKey:@"account_creation_date_enabled"] ||
        ![self respondsToSelector:@selector(createdDate)]) return;
    NSString* date = NFBFormatAccountCreationDate([self createdDate]);
    if (!date.length) return;

    // Walk the actual responder chain, not a potentially unrelated window.
    UIViewController* presenter = nil;
    for (UIResponder* responder = self; responder; responder = responder.nextResponder) {
        if ([responder isKindOfClass:[UIViewController class]]) {
            presenter = (UIViewController*)responder;
            break;
        }
    }
    if (!presenter) presenter = topMostController();
    if (!presenter || !presenter.view.window || presenter.presentedViewController ||
        [presenter isKindOfClass:[UIAlertController class]]) return;

    BHTBundle* bundle = [BHTBundle sharedBundle];
    UIAlertController* alert = [UIAlertController
        alertControllerWithTitle:[bundle localizedStringForKey:@"ACCOUNT_CREATION_DATE_COPY_TITLE"]
                         message:date
                  preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:[bundle localizedStringForKey:@"CANCEL_ACTION_LABEL"]
                                              style:UIAlertActionStyleCancel
                                            handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:[bundle localizedStringForKey:@"ACCOUNT_CREATION_DATE_COPY"]
                                              style:UIAlertActionStyleDefault
                                            handler:^(UIAlertAction* action) {
                                                [UIPasteboard generalPasteboard].string = date;
                                            }]];
    [presenter presentViewController:alert animated:YES completion:nil];
}
%end
%end

    %group NFBAccountCreationDateLink
    %hook T1ProfileUserInfoView
- (void)_t1_refreshBulletpointButton:(id)button
                           withTitle:(id)title
                               image:(id)image
                            linkable:(BOOL)linkable
                       invisibleLink:(BOOL)invisibleLink
                 accessibilityFormat:(BOOL)accessibilityFormat {
    if ([BHTSettings boolForKey:@"account_creation_date_enabled"] &&
        [self respondsToSelector:@selector(createdDateButton)] &&
        [button isEqual:[self createdDateButton]]) {
        %orig(button, title, image, YES, YES, accessibilityFormat);
        return;
    }
    %orig;
}
%end
%end

    // Install each hook independently, so a changed button API does not disable
    // the formatter. Check selector availability and argument counts.
    static BOOL NFBHasDateMethod(Class cls, SEL selector, unsigned int count) {
    Method method = cls ? class_getInstanceMethod(cls, selector) : NULL;
    return method && method_getNumberOfArguments(method) == count;
}

%ctor {
    Class dateClass = objc_getClass("NSDate");
    Class profileClass = objc_getClass("T1ProfileUserInfoView");
    if (NFBHasDateMethod(dateClass, @selector(tfs_monthYearDateStringNoTime), 2)) {
        %init(NFBAccountCreationDateFormatter);
    }
    if (NFBHasDateMethod(profileClass,
                         NSSelectorFromString(@"_t1_buildBulletpointButtonWithLineBreakMode:accessibilityIdentifier:action:"), 5)) {
        %init(NFBAccountCreationDateButton);
    }
    if (NFBHasDateMethod(profileClass,
                         NSSelectorFromString(@"_t1_refreshBulletpointButton:withTitle:image:linkable:invisibleLink:accessibilityFormat:"), 8)) {
        %init(NFBAccountCreationDateLink);
    }
}
