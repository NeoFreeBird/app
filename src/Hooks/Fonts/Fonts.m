#import "Fonts.h"

#import <CoreText/CoreText.h>

static NSArray<NSString*>* BHTChirpFontNames(BOOL isBold) {
    return isBold ? @[@"Chirp-Bold", @"Chirp-Heavy"] : @[@"Chirp-Regular", @"Chirp-Medium"];
}

static void BHTRegisterChirpFonts(void) {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        NSBundle* appBundle = [NSBundle mainBundle];
        NSURL* resourcesURL = [appBundle URLForResource:@"TwitterSharedResources_TFNUIAppResources"
                                          withExtension:@"bundle"];
        NSBundle* fontBundle = resourcesURL ? [NSBundle bundleWithURL:resourcesURL] : nil;
        for (NSString* name in [BHTChirpFontNames(NO)
                 arrayByAddingObjectsFromArray:BHTChirpFontNames(YES)]) {
            NSURL* fontURL = [fontBundle URLForResource:name withExtension:@"otf"];
            if (fontURL) {
                CTFontManagerRegisterFontsForURL((__bridge CFURLRef)fontURL,
                                                 kCTFontManagerScopeProcess, NULL);
            }
        }
    });
}

NSArray<NSString*>* BHTAvailableChirpFontNames(BOOL isBold) {
    BHTRegisterChirpFonts();
    NSMutableArray<NSString*>* names = [NSMutableArray array];
    for (NSString* name in BHTChirpFontNames(isBold)) {
        if ([UIFont fontWithName:name size:17.0]) {
            [names addObject:name];
        }
    }
    return names;
}

// The picked font name for a weight, or nil when the user runs Twitter's own.
NSString* CustomFontName(BOOL isBold) {
    NSUserDefaults* defaults = [NSUserDefaults standardUserDefaults];
    if (![defaults boolForKey:@"custom_fonts"]) {
        return nil;
    }
    NSString* name = [defaults stringForKey:isBold ? @"bhtwitter_font_2" : @"bhtwitter_font_1"];
    if ([name hasPrefix:@"Chirp-"]) {
        BHTRegisterChirpFonts();
    }
    return name;
}

BOOL BHTFontIsBold(UIFont* font) {
    if (!font) {
        return NO;
    }
    NSString* name = font.fontName;
    NSString* selectedBold = CustomFontName(YES);
    if (selectedBold && [name isEqualToString:selectedBold]) {
        return YES;
    }
    NSString* selectedRegular = CustomFontName(NO);
    if (selectedRegular && [name isEqualToString:selectedRegular]) {
        return NO;
    }
    if ([name containsString:@"Bold"] || [name containsString:@"Heavy"] ||
        [name containsString:@"Black"] || [name containsString:@"Semibold"] ||
        [name containsString:@"SemiBold"] || [name containsString:@"Demi"]) {
        return YES;
    }
    if (font.fontDescriptor.symbolicTraits & UIFontDescriptorTraitBold) {
        return YES;
    }
    NSDictionary* traits = font.fontDescriptor.fontAttributes[UIFontDescriptorTraitsAttribute];
    NSNumber* weight = traits[UIFontWeightTrait];
    return weight && weight.doubleValue >= UIFontWeightSemibold;
}

UIFont* BHTReplaceFont(UIFont* originalFont, BOOL isBold) {
    NSString* customName = CustomFontName(isBold);
    if (!customName || !originalFont || [originalFont.fontName isEqualToString:customName]) {
        return originalFont;
    }
    return [UIFont fontWithName:customName size:originalFont.pointSize] ?: originalFont;
}

UIBarButtonItemAppearance* BHTBarButtonAppearanceWithFont(
    UIBarButtonItemAppearance* originalAppearance, NSString* fontName) {
    if (!originalAppearance || !fontName) {
        return originalAppearance;
    }

    UIBarButtonItemAppearance* appearance = [originalAppearance copy];
    for (UIBarButtonItemStateAppearance* state in
         @[appearance.normal, appearance.highlighted, appearance.disabled, appearance.focused]) {
        NSMutableDictionary* attributes =
            [state.titleTextAttributes mutableCopy] ?: [NSMutableDictionary dictionary];
        UIFont* existingFont = attributes[NSFontAttributeName];
        UIFont* customFont = [UIFont fontWithName:fontName
                                             size:existingFont ? existingFont.pointSize : 17.0];
        if (customFont) {
            attributes[NSFontAttributeName] = customFont;
            state.titleTextAttributes = attributes;
        }
    }
    return appearance;
}

UINavigationBarAppearance* BHTNavigationAppearanceWithFonts(
    UINavigationBarAppearance* originalAppearance) {
    if (!originalAppearance) {
        return nil;
    }

    NSString* boldName = CustomFontName(YES);
    NSString* regularName = CustomFontName(NO);
    if (!boldName && !regularName) {
        return originalAppearance;
    }

    UINavigationBarAppearance* appearance = [originalAppearance copy];
    if (boldName) {
        NSMutableDictionary* attributes =
            [appearance.titleTextAttributes mutableCopy] ?: [NSMutableDictionary dictionary];
        UIFont* existingFont = attributes[NSFontAttributeName];
        UIFont* customFont = [UIFont fontWithName:boldName
                                             size:existingFont ? existingFont.pointSize : 17.0];
        if (customFont) {
            attributes[NSFontAttributeName] = customFont;
            appearance.titleTextAttributes = attributes;
        }
        appearance.doneButtonAppearance =
            BHTBarButtonAppearanceWithFont(appearance.doneButtonAppearance, boldName);
    }
    if (regularName) {
        appearance.buttonAppearance =
            BHTBarButtonAppearanceWithFont(appearance.buttonAppearance, regularName);
        appearance.backButtonAppearance =
            BHTBarButtonAppearanceWithFont(appearance.backButtonAppearance, regularName);
    }
    return appearance;
}
