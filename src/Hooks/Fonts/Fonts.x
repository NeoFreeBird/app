#import "Fonts.h"

#import "Settings/Pages/AppearanceSettingsViewController.h"

static void BHTOpenIFontAppStorePage(void) {
    NSURL* url = [NSURL URLWithString:@"https://apps.apple.com/sa/app/"
                                      @"ifont-find-install-any-font/id1173222289"];
    [[UIApplication sharedApplication] openURL:url options:@{} completionHandler:nil];
}

static void BHTShowInstalledFontsHelp(UIViewController* presenter) {
    BHTBundle* bundle = [BHTBundle sharedBundle];
    UIAlertController* alert = [UIAlertController
        alertControllerWithTitle:@"BHTwitter"
                         message:[bundle localizedStringForKey:@"CUSTOM_FONTS_TUT_ALERT_MESSAGE"]
                  preferredStyle:UIAlertControllerStyleAlert];

    [alert addAction:[UIAlertAction
                         actionWithTitle:[bundle localizedStringForKey:@"INSTALL_IFONT_BUTTON_TITLE"]
                                   style:UIAlertActionStyleDefault
                                 handler:^(UIAlertAction* action) {
                                     BHTOpenIFontAppStorePage();
                                 }]];
    [alert addAction:[UIAlertAction
                         actionWithTitle:[bundle localizedTwitterStringForKey:@"OK_ACTION_LABEL"]
                                   style:UIAlertActionStyleCancel
                                 handler:nil]];
    [presenter presentViewController:alert animated:YES completion:nil];
}

%hook UIFontPickerViewController
- (void)viewWillAppear:(BOOL)arg1 {
    %orig(arg1);
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc]
        initWithTitle:[[BHTBundle sharedBundle]
                          localizedStringForKey:@"CUSTOM_FONTS_NAVIGATION_BUTTON_TITLE"]
                style:UIBarButtonItemStylePlain
               target:self
               action:@selector(customFontsHandler)];
}

%new
- (void)customFontsHandler {
    BOOL includeFaces = self.configuration.includeFaces;
    NSArray<NSString*>* chirpNames = nil;
    if ([self.delegate isKindOfClass:[AppearanceSettingsViewController class]]) {
        chirpNames = BHTAvailableChirpFontNames(includeFaces);
    }

    NSString* installedFontsPath = @"/var/mobile/Library/Fonts/AddedFontCache.plist";
    BOOL hasInstalledFonts = [[NSFileManager defaultManager] fileExistsAtPath:installedFontsPath];
    if (chirpNames.count == 0 && !hasInstalledFonts) {
        BHTShowInstalledFontsHelp(self);
        return;
    }

    BHTBundle* bundle = [BHTBundle sharedBundle];
    NSMutableArray<TFNActionItem*>* actions = [NSMutableArray array];
    void (^addFontAction)(NSString*, NSString*, NSString*) =
        ^(NSString* label, NSString* fontName, NSString* descriptorAttribute) {
            UIFontDescriptor* descriptor =
                [UIFontDescriptor fontDescriptorWithFontAttributes:@{descriptorAttribute: fontName}];
            void (^selectFont)(void) = ^{
                self.selectedFontDescriptor = descriptor;
                [self.delegate fontPickerViewControllerDidPickFont:self];
            };
            [actions addObject:[%c(TFNActionItem) actionItemWithTitle:label action:selectFont]];
        };

    for (NSString* name in chirpNames) {
        addFontAction([name stringByReplacingOccurrencesOfString:@"-" withString:@" "], name,
                      UIFontDescriptorNameAttribute);
    }

    if (hasInstalledFonts) {
        NSDictionary* installedFonts = [NSDictionary dictionaryWithContentsOfFile:installedFontsPath];
        NSString* descriptorAttribute =
            includeFaces ? UIFontDescriptorNameAttribute : UIFontDescriptorFamilyAttribute;
        [installedFonts enumerateKeysAndObjectsUsingBlock:^(id key, id entry, BOOL* stop) {
            if (![entry isKindOfClass:[NSDictionary class]]) {
                return;
            }
            NSArray* names = entry[@"psNames"];
            NSString* name = [names isKindOfClass:[NSArray class]] ? names.firstObject : nil;
            if ([name isKindOfClass:[NSString class]] && name.length > 0) {
                addFontAction(name, name, descriptorAttribute);
            }
        }];
    } else {
        NSString* installTitle = [bundle localizedStringForKey:@"INSTALL_IFONT_BUTTON_TITLE"];
        [actions addObject:[%c(TFNActionItem) actionItemWithTitle:installTitle
                                                               action:^{
                                                                   BHTOpenIFontAppStorePage();
                                                               }]];
    }

    NSString* title = [[bundle localizedStringForKey:@"CUSTOM_FONTS_MENU_TITLE"]
        stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    TFNMenuSheetViewController* sheet =
        [[%c(TFNMenuSheetViewController) alloc] initWithTitle:title
                                                      actionItems:actions];
    [sheet tfn_presentFromViewController:self animated:YES];
}
%end

%hook UIFont

+ (UIFont*)tfn_fontWithName:(NSString*)name size:(CGFloat)size {
    UIFont* originalFont = %orig;
    BOOL isBold = [name containsString:@"Bold"] || [name containsString:@"Heavy"] ||
                  [name containsString:@"Black"] || [name containsString:@"Semibold"];
    return BHTReplaceFont(originalFont, isBold);
}

- (id)tfn_CTFont {
    // X's -[UIFont(TFNUIFontGroup) tfn_CTFont] backs named fonts with a
    // static NSCache (countLimit = 3) and returns the CTFont unretained:
    // the cache is the sole owner. Once regular AND bold custom fonts are
    // both set, a single tweet detail view creates 4+ "name-size"
    // combinations, the cache evicts an in-use CTFont, and the next
    // addAttribute: crashes in attributeDictionaryHash (#269).
    // Pin the CTFonts of the user's custom fonts for the process lifetime.
    NSString* regularName = CustomFontName(NO);
    NSString* boldName = CustomFontName(YES);
    if (!regularName && !boldName) {
        return %orig;
    }
    // The regular picker runs with includeFaces = NO, so that slot holds a
    // family name, while the bold picker stores a PostScript face name and
    // -fontName only reports the PostScript name of the resolved face. Match
    // both properties: comparing -fontName alone never recognises the regular
    // font as custom, so its CTFont keeps being evicted (#269).
    BOOL isCustom = (regularName && ([self.fontName isEqualToString:regularName] ||
                                     [self.familyName isEqualToString:regularName])) ||
                    (boldName && ([self.fontName isEqualToString:boldName] ||
                                  [self.familyName isEqualToString:boldName]));
    if (!isCustom) {
        return %orig;
    }

    static NSMutableDictionary* pinnedCTFonts = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        pinnedCTFonts = [NSMutableDictionary new];
    });
    // Same "name-size" key format X's NSCache uses, so each distinct
    // combination is pinned exactly once.
    NSString* key = [NSString stringWithFormat:@"%@-%@", self.fontName, @(self.pointSize)];

    // Answer from the pinned copy without calling %orig: routing the font back
    // through X's cache could hand out (or release) a CTFont that the cache has
    // already evicted while callers still use it.
    @synchronized(pinnedCTFonts) {
        id pinned = pinnedCTFonts[key];
        if (pinned) {
            return pinned;
        }
    }

    id ctFont = %orig;
    if (!ctFont || ctFont == self) {
        return ctFont;
    }
    @synchronized(pinnedCTFonts) {
        id pinned = pinnedCTFonts[key];
        if (pinned) {
            // Another thread pinned this combination while %orig was running.
            return pinned;
        }
        // The dictionary holds the only strong reference, keeping the CTFont
        // alive after X's cache evicts it.
        pinnedCTFonts[key] = ctFont;
    }
    return ctFont;
}

%end

// XDSFoundation.Fonts wraps the result of +fontForToken: as a SwiftUI.Font.
// This catalog hook therefore covers its SwiftUI token getters as well.
%hook XFontCatalog

+ (UIFont*)fontForToken:(NSInteger)token {
    UIFont* originalFont = %orig;
    return BHTReplaceFont(originalFont, BHTFontIsBold(originalFont));
}

+ (UIFont*)customFontOfSize:(CGFloat)size weight:(NSInteger)weight
      scalesWithDynamicType:(BOOL)scales {
    UIFont* originalFont = %orig;
    return BHTReplaceFont(originalFont, weight >= 2);
}

+ (UIFont*)contentFontWithOffset:(CGFloat)offset weight:(NSInteger)weight {
    UIFont* originalFont = %orig;
    return BHTReplaceFont(originalFont, weight >= 2);
}

+ (UIFont*)tabularDigitsFontOfSize:(CGFloat)size weight:(UIFontWeight)weight {
    UIFont* originalFont = %orig;
    UIFont* customFont = BHTReplaceFont(originalFont, weight >= UIFontWeightSemibold);
    return customFont == originalFont ? originalFont
                                      : ([customFont tfn_withMonospacedDigits] ?: customFont);
}

%end

%hook XDSButtonContentElement

+ (id)labelWithText:(id)text font:(id)font color:(id)color {
    if (![font isKindOfClass:[UIFont class]]) {
        return %orig;
    }
    UIFont* customFont = BHTReplaceFont((UIFont*)font, BHTFontIsBold((UIFont*)font));
    return %orig(text, customFont, color);
}

%end

%hook XNAVNavigationController

- (void)viewDidLoad {
    %orig;

    UINavigationBar* navigationBar = self.navigationBar;
    navigationBar.standardAppearance =
        BHTNavigationAppearanceWithFonts(navigationBar.standardAppearance);
    if (navigationBar.scrollEdgeAppearance) {
        navigationBar.scrollEdgeAppearance =
            BHTNavigationAppearanceWithFonts(navigationBar.scrollEdgeAppearance);
    }
    if (navigationBar.compactAppearance) {
        navigationBar.compactAppearance =
            BHTNavigationAppearanceWithFonts(navigationBar.compactAppearance);
    }
    if (@available(iOS 15.0, *)) {
        if (navigationBar.compactScrollEdgeAppearance) {
            navigationBar.compactScrollEdgeAppearance =
                BHTNavigationAppearanceWithFonts(navigationBar.compactScrollEdgeAppearance);
        }
    }
}

%end

%hook _TtC11XNavigation22NavigationBarTitleView

- (void)layoutSubviews {
    for (NSString* name in @[@"titleLabel", @"subtitleLabel"]) {
        id value = objectIvar(self, name.UTF8String);
        if (![value isKindOfClass:[UILabel class]]) {
            continue;
        }

        UILabel* label = value;
        UIFont* originalFont = label.font;
        UIFont* customFont =
            BHTReplaceFont(originalFont, BHTFontIsBold(originalFont));
        if (customFont != originalFont) {
            label.font = customFont;
        }
    }
    %orig;
}

%end
