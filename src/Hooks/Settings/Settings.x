#import "Settings.h"

// MARK: - NeoFreeBird settings entry

%hook _TtC9XSettings26SettingsListViewController

- (void)viewWillAppear:(BOOL)animated {
    %orig;
    UpdateNeoFreeBirdSettingsRow((UIViewController*)self);
}

- (void)viewDidLayoutSubviews {
    %orig;
    UpdateNeoFreeBirdSettingsRow((UIViewController*)self);
}

%end

// MARK: - NeoFreeBird settings gesture

@implementation NFBSettingsGesture

- (BOOL)homeIsVisible {
    UIViewController* home = self.home;
    if (!home) {
        return NO;
    }

    UIView* homeView = home.viewIfLoaded;
    if (!homeView.window || homeView.hidden) {
        return NO;
    }

    UINavigationController* nav = home.navigationController;
    if (!nav) {
        return YES;
    }

    UIViewController* top = nav.topViewController;
    for (UIViewController* vc = home; vc; vc = vc.parentViewController) {
        if (vc == top) {
            return YES;
        }
    }

    return NO;
}

- (void)handleLongPress:(UILongPressGestureRecognizer*)press {
    if (press.state != UIGestureRecognizerStateBegan || ![self homeIsVisible]) {
        return;
    }

    UIImpactFeedbackGenerator* haptic =
        [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleMedium];
    [haptic impactOccurred];

    UIViewController* settings = NeoFreeBirdSettingsForCurrentAccount();
    if (!settings) {
        return;
    }

    UINavigationController* nav = self.home.navigationController;
    if (nav) {
        [nav pushViewController:settings animated:YES];
        return;
    }

    UIViewController* presenter = topMostController();
    if (!presenter) {
        return;
    }

    if ([presenter isKindOfClass:[ModernSettingsViewController class]]) {
        return;
    }

    UINavigationController* modal =
        [[UINavigationController alloc] initWithRootViewController:settings];
    [presenter presentViewController:modal animated:YES completion:nil];
}

- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer*)gestureRecognizer {
    if (![self homeIsVisible]) {
        return NO;
    }

    UIView* view = gestureRecognizer.view;
    if (!view) {
        return NO;
    }

    CGRect bounds = view.bounds;
    if (CGRectGetWidth(bounds) <= 0 || CGRectGetHeight(bounds) <= 0) {
        return NO;
    }

    CGPoint point = [gestureRecognizer locationInView:view];
    CGFloat x = (point.x - CGRectGetMinX(bounds)) / CGRectGetWidth(bounds);
    CGFloat y = (point.y - CGRectGetMinY(bounds)) / CGRectGetHeight(bounds);

    return y >= 0 && y <= 0.13 && x >= 0.15 && x <= 0.85;
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer*)gestureRecognizer
    shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer*)other {
    return YES;
}

@end
