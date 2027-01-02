#import <UIKit/UIKit.h>
#import "../HookHelpers.h"
#import "BHTDimPalette.h"

@class T1TabView;
@protocol TAEColorPalette;

static BOOL updatingTabIconColor = NO;

void applySelectedThemeColor(void);

NSNumber* BHTSelectedThemeColor(void);
NSInteger BHTNativeThemeOption(NSInteger option);
UIColor* BHTThemePrimaryColor(id palette, UIColor* native);
UIColor* BHTThemeLoadedColor(id loader, NSString* name, UIColor* color);
UIColor* BHTThemeDynamicColor(UIColor* color, UIColor* resolved);
id<TAEColorPalette> BHTThemeColorPalette(id info, id<TAEColorPalette> realPalette, BOOL isDark);
UIView* BHTPrepareLegacyTabLayout(T1TabView* tabView);
void BHTFinishLegacyTabLayout(T1TabView* tabView, UIView* glyph);
void BHTUpdateLegacyTabLabelColor(T1TabView* tabView, BOOL selected);
void BHTApplySidebarIconTheme(UIViewController* sidebar);
UIColor* BHTTabItemColor(BOOL selected);
void BHTApplyLogoTint(UIView* logo);
