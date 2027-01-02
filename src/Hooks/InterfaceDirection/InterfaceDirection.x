#import "InterfaceDirection.h"

// MARK: - Disable RTL

%hook UIView
+ (UIUserInterfaceLayoutDirection)userInterfaceLayoutDirectionForSemanticContentAttribute:(UISemanticContentAttribute)attribute {
    return [BHTSettings boolForKey:@"disable_rtl"] ? UIUserInterfaceLayoutDirectionLeftToRight : %orig;
}
+ (UIUserInterfaceLayoutDirection)userInterfaceLayoutDirectionForSemanticContentAttribute:(UISemanticContentAttribute)attribute relativeToLayoutDirection:(UIUserInterfaceLayoutDirection)direction {
    return [BHTSettings boolForKey:@"disable_rtl"] ? UIUserInterfaceLayoutDirectionLeftToRight : %orig;
}
- (UIUserInterfaceLayoutDirection)effectiveUserInterfaceLayoutDirection {
    return [BHTSettings boolForKey:@"disable_rtl"] ? UIUserInterfaceLayoutDirectionLeftToRight : %orig;
}
- (UISemanticContentAttribute)semanticContentAttribute {
    UISemanticContentAttribute attribute = %orig;
    if ([BHTSettings boolForKey:@"disable_rtl"] && attribute != UISemanticContentAttributePlayback && attribute != UISemanticContentAttributeSpatial) {
        return UISemanticContentAttributeForceLeftToRight;
    }
    return attribute;
}
%end

%hook UIApplication
- (UIUserInterfaceLayoutDirection)userInterfaceLayoutDirection {
    return [BHTSettings boolForKey:@"disable_rtl"] ? UIUserInterfaceLayoutDirectionLeftToRight : %orig;
}
%end

%hook UITraitCollection
- (UITraitEnvironmentLayoutDirection)layoutDirection {
    return [BHTSettings boolForKey:@"disable_rtl"] ? UITraitEnvironmentLayoutDirectionLeftToRight : %orig;
}
%end

%group TwitterMirroring
%hook UIView
+ (BOOL)tfn_isRightToLeftTransformSystemActive {
    return [BHTSettings boolForKey:@"disable_rtl"] ? NO : %orig;
}
%end
%end

    %ctor {
    %init;
    if (class_getClassMethod(UIView.class, @selector(tfn_isRightToLeftTransformSystemActive))) {
        %init(TwitterMirroring);
    }
}
