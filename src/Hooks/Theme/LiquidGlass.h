#import <UIKit/UIKit.h>

void BHTUpdateDimGlass(UIView* glass);
void BHTRefreshLiquidGlassForView(UIView* view);
BOOL BHTIsGlassIcon(UIImageView* icon);
void BHTApplyGlassTabLabels(UIView* bar);
void BHTApplyGlassTabAccent(UIView* item);
void BHTLayoutGlassTabItem(UIView* item);

void BHTUpdateNavigationGlassButton(UIView* button);
void BHTRefreshDimGlassButtonLabels(UIControl* button);
void BHTRefreshDimGlassLabelForConfiguration(UILabel* label);

void BHTBeginGlassButtonColors(void);
void BHTEndGlassButtonColors(void);
BOOL BHTGlassButtonUsesNativeColors(void);

NSString* BHTCopyGlassContrastReport(UIView* selectedView);
