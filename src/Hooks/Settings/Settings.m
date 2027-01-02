#import "Settings.h"
#import "Settings/ModernSettingsCells.h"

UIViewController* NeoFreeBirdSettingsForCurrentAccount(void) {
    id account = nil;
    Class hostClass = objc_getClass("T1HostViewController");
    if ([hostClass respondsToSelector:@selector(sharedHostViewController)]) {
        id host = [hostClass sharedHostViewController];
        if ([host respondsToSelector:@selector(currentAccount)]) {
            account = [host currentAccount];
        }
    }
    return [BHTManager BHTSettingsWithAccount:account];
}

static UITableView* FirstTableView(UIView* view) {
    if ([view isKindOfClass:[UITableView class]]) {
        return (UITableView*)view;
    }
    for (UIView* subview in view.subviews) {
        UITableView* table = FirstTableView(subview);
        if (table) {
            return table;
        }
    }
    return nil;
}

// X uses the same class for every page of its settings. Only the first one has the
// search field for a title.
static BOOL IsSettingsRoot(UIViewController* settings) {
    Class searchField = objc_getClass("_TtC9XSettings23SettingsSearchTitleView");
    return searchField && [settings.navigationItem.titleView isKindOfClass:searchField];
}

// X's rows here have a heavier title than those on our pages, and a smaller, dimmer arrow
// that sits a little further out. The cell sets its font again when the text size changes.
static void MatchRowsOfX(ModernSettingsTableViewCell* cell) {
    cell.titleLabel.font = [[BHTManager sharedFontGroup] performSelector:@selector(bodyMediumFont)];
    BOOL rightToLeft =
        cell.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    CGAffineTransform outwards = CGAffineTransformMakeTranslation(rightToLeft ? -4 : 4, 0);
    cell.chevronImageView.transform = CGAffineTransformScale(outwards, 20.0 / 24, 20.0 / 24);
    cell.chevronImageView.alpha = 0.33;
}

static UIControl* MakeSettingsRow(UIViewController* settings) {
    ModernSettingsTableViewCell* cell =
        [[ModernSettingsTableViewCell alloc] initWithStyle:UITableViewCellStyleDefault
                                           reuseIdentifier:nil];
    NSString* title = [[BHTBundle sharedBundle] localizedStringForKey:@"NFB_SETTINGS_TITLE"];
    [cell configureWithTitle:title subtitle:nil iconName:@"twitter"];
    // X leaves a gap under each row.
    cell.lastInSection = NO;
    cell.userInteractionEnabled = NO;
    cell.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;

    __weak UIViewController* weakSettings = settings;
    UIAction* open = [UIAction actionWithHandler:^(UIAction* action) {
        UIViewController* page = NeoFreeBirdSettingsForCurrentAccount();
        if (page) {
            [weakSettings.navigationController pushViewController:page animated:YES];
        }
    }];
    UIControl* row = [[UIControl alloc] init];
    [row addAction:open forControlEvents:UIControlEventTouchUpInside];
    row.isAccessibilityElement = YES;
    row.accessibilityLabel = title;
    row.accessibilityTraits = UIAccessibilityTraitButton;
    cell.frame = row.bounds;
    [row addSubview:cell];
    return row;
}

// X's rows are Swift values that can't be added to from here, so ours goes above them as
// the header of their table. A header keeps the height it is given, so this also runs
// whenever the page is laid out.
void UpdateNeoFreeBirdSettingsRow(UIViewController* settings) {
    UITableView* table = IsSettingsRoot(settings) ? FirstTableView(settings.viewIfLoaded) : nil;
    if (!table) {
        return;
    }

    UIView* row = objc_getAssociatedObject(settings, SettingsRowKey);
    if (!row) {
        if (table.tableHeaderView) {
            return;
        }
        row = MakeSettingsRow(settings);
        objc_setAssociatedObject(settings, SettingsRowKey, row, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }

    ModernSettingsTableViewCell* cell = row.subviews.firstObject;
    MatchRowsOfX(cell);
    CGFloat width = CGRectGetWidth(table.bounds);
    CGFloat height = [cell.contentView systemLayoutSizeFittingSize:CGSizeMake(width, 0)
                                     withHorizontalFittingPriority:UILayoutPriorityRequired
                                           verticalFittingPriority:UILayoutPriorityFittingSizeLevel]
                         .height;
    if (table.tableHeaderView != row || fabs(CGRectGetWidth(row.frame) - width) > 0.5 ||
        fabs(CGRectGetHeight(row.frame) - height) > 0.5) {
        row.frame = CGRectMake(0, 0, width, height);
        table.tableHeaderView = row;
    }
}

// Code lifted from nyaathea's Twitter tweak (now abandoned)
void attachNeoFreeBirdSettingsGesture(UIViewController* home) {
    UIView* host = home.view.window;
    if (!host) {
        host = [UIApplication sharedApplication].keyWindow;
    }
    if (!host) {
        return;
    }

    NFBSettingsGesture* target = objc_getAssociatedObject(host, SettingsGestureKey);
    if (target) {
        target.home = home;
        return;
    }

    target = [NFBSettingsGesture new];
    target.home = home;

    UILongPressGestureRecognizer* press =
        [[UILongPressGestureRecognizer alloc] initWithTarget:target
                                                      action:@selector(handleLongPress:)];
    press.cancelsTouchesInView = NO;
    press.delegate = target;
    [host addGestureRecognizer:press];

    objc_setAssociatedObject(host, SettingsGestureKey, target, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
