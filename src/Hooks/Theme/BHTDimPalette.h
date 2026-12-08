#import <UIKit/UIKit.h>

static BOOL BHTDimRequestedEnabled;
static BOOL BHTDimRoundTripInFlight;
static char BHTDimPaletteProxyKey;
static BOOL BHTDimPaletteDidRender;

@protocol TAEColorPalette;

BOOL BHTDimThemeEnabled(void);

static UIColor* BHTColorWithRGB(uint32_t rgb) {
    return [UIColor colorWithRed:((rgb >> 16) & 0xFF) / 255.0
                           green:((rgb >> 8) & 0xFF) / 255.0
                            blue:(rgb & 0xFF) / 255.0
                           alpha:1.0];
}

static const uint32_t kBHTDimBackgroundRGB = 0x15202B;
static const uint32_t kBHTDimElevatedBackgroundRGB = 0x192734;
static const uint32_t kBHTDimHighlightBackgroundRGB = 0x1C2836;

// 4 dim shades
UIColor* BHTDimBackgroundColor(void);
UIColor* BHTDimElevatedBackgroundColor(void);
UIColor* BHTDimHighlightBackgroundColor(void);
UIColor* BHTDimSearchPillColor(void);

// Which Dim shade an opaque color is, if any
typedef NS_ENUM(NSInteger, BHTDimShadeKind) {
    BHTDimShadeNone,
    BHTDimShadeBackground,
    BHTDimShadeElevated,
    BHTDimShadeHighlight,
};

BHTDimShadeKind BHTDimShadeOfColor(UIColor* _Nullable color);

UIColor* _Nullable BHTDimReplacementForResolvedColor(UIColor* resolved);
BOOL BHTColorIsCloseToWhite(UIColor* _Nullable color);

// Keeps source's dynamic color identifier, so X can reload the color from the
// next palette on an appearance change
UIColor* BHTDimColorPreservingIdentifier(UIColor* dim, UIColor* _Nullable source);

@interface BHTDimPaletteProxy : NSProxy
+ (instancetype)proxyWithPalette:(id)palette;
@end

BOOL BHTDimPaletteHasRendered(void);
id<TAEColorPalette> BHTDimPaletteForRealPalette(id<TAEColorPalette> realPalette);
UIColor* BHTDimSystemBackground(UIColor* original, UIColor* dim);
UIColor* BHTDimResolvedBackground(UIColor* original, UITraitCollection* traits);

@class XDSBlur, _TtC10TFNUISwift25LegacySegmentedTabBarView;

void BHTDimSettingDidChange(BOOL enabled);
void BHTScheduleDimRefresh(void);
BOOL BHTIsInsideScrollEdgeTreatment(UIView* view);
NSArray* BHTThemeGradientColors(CAGradientLayer* layer, NSArray* colors);
void BHTApplyScrollEdgeBlur(XDSBlur* blur);
void BHTApplyScrollEdgeFade(UIView* fade);
void BHTApplyDimScrollEdgeChildren(UIView* treatment);
UIColor* BHTThemeViewBackground(UIView* view, UIColor* color);
void BHTRefreshDimBackground(UIView* view);
UIColor* BHTThemeSolidColor(UIView* view, UIColor* color);
void BHTApplyDimSolidColorView(UIView* view);
void BHTApplyDimBarBackground(UIView* bar);
void BHTApplyDisabledBarButtonTextColor(UIViewController* controller);
void BHTRefreshSegmentedTabBarColors(_TtC10TFNUISwift25LegacySegmentedTabBarView* tabBar);
void BHTApplyDimSearchPill(UISearchBar* searchBar);
UIImage* BHTDimSearchPillImage(void);
BOOL BHTIsExploreSearchBackgroundView(UIView* view);
