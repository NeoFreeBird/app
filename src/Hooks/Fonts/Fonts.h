#import "../HookHelpers.h"

NSArray<NSString*>* BHTAvailableChirpFontNames(BOOL isBold);
NSString* CustomFontName(BOOL isBold);
BOOL BHTFontIsBold(UIFont* font);
UIFont* BHTReplaceFont(UIFont* originalFont, BOOL isBold);
UIBarButtonItemAppearance* BHTBarButtonAppearanceWithFont(
    UIBarButtonItemAppearance* originalAppearance, NSString* fontName);
UINavigationBarAppearance* BHTNavigationAppearanceWithFonts(
    UINavigationBarAppearance* originalAppearance);
