// Import of .ttf/.otf font files into the app. Imported fonts are copied to
// Application Support/NeoFreeBird/Fonts and registered for this process on
// every launch, so they can be picked like any installed font.

#import <UIKit/UIKit.h>

// Fonts imported so far: @{@"name": PostScript name, @"family": ..., @"display": ...}
NSArray<NSDictionary*>* BHTImportedFonts(void);

// Lets the user choose a font file. `completion` gets the PostScript name of
// the imported font (or of the already imported one if the file is a duplicate).
void BHTPresentFontImport(UIViewController* host, void (^completion)(NSString* postScriptName));
