#import "FontImport.h"
#import <CoreText/CoreText.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <objc/runtime.h>
#import "../../Core/BHTBundle.h"

static char kImportDelegateKey;

static NSURL* BHTFontsDirectory(void) {
    NSURL* base = [NSFileManager.defaultManager URLsForDirectory:NSApplicationSupportDirectory
                                                       inDomains:NSUserDomainMask]
                      .firstObject;
    return [base URLByAppendingPathComponent:@"NeoFreeBird/Fonts" isDirectory:YES];
}

static NSArray<NSURL*>* BHTFontFiles(void) {
    NSArray<NSURL*>* files =
        [NSFileManager.defaultManager contentsOfDirectoryAtURL:BHTFontsDirectory()
                                    includingPropertiesForKeys:nil
                                                       options:NSDirectoryEnumerationSkipsHiddenFiles
                                                         error:nil];
    return [files sortedArrayUsingComparator:^NSComparisonResult(NSURL* a, NSURL* b) {
        return [a.lastPathComponent compare:b.lastPathComponent];
    }];
}

// All faces contained in one font file.
static NSArray<NSDictionary*>* BHTDescribeFontFile(NSURL* url) {
    CFArrayRef descriptors = CTFontManagerCreateFontDescriptorsFromURL((__bridge CFURLRef)url);
    if (!descriptors) {
        return @[];
    }
    NSMutableArray<NSDictionary*>* faces = [NSMutableArray array];
    for (CFIndex i = 0; i < CFArrayGetCount(descriptors); i++) {
        CTFontDescriptorRef descriptor =
            (CTFontDescriptorRef)CFArrayGetValueAtIndex(descriptors, i);
        NSString* name = CFBridgingRelease(CTFontDescriptorCopyAttribute(descriptor, kCTFontNameAttribute));
        NSString* family =
            CFBridgingRelease(CTFontDescriptorCopyAttribute(descriptor, kCTFontFamilyNameAttribute));
        NSString* display =
            CFBridgingRelease(CTFontDescriptorCopyAttribute(descriptor, kCTFontDisplayNameAttribute));
        if (name.length > 0) {
            [faces addObject:@{@"name": name, @"family": family ?: name, @"display": display ?: name}];
        }
    }
    CFRelease(descriptors);
    return faces;
}

// Registration is per process, so every launch has to repeat it. This runs when
// the tweak loads, before the app builds its first views.
__attribute__((constructor)) static void BHTRegisterImportedFonts(void) {
    @autoreleasepool {
        for (NSURL* file in BHTFontFiles()) {
            CTFontManagerRegisterFontsForURL((__bridge CFURLRef)file, kCTFontManagerScopeProcess, NULL);
        }
    }
}

NSArray<NSDictionary*>* BHTImportedFonts(void) {
    NSMutableArray<NSDictionary*>* fonts = [NSMutableArray array];
    for (NSURL* file in BHTFontFiles()) {
        [fonts addObjectsFromArray:BHTDescribeFontFile(file)];
    }
    return fonts;
}

@interface BHTFontImportDelegate : NSObject <UIDocumentPickerDelegate>
@property (nonatomic, weak) UIViewController* host;
@property (nonatomic, copy) void (^completion)(NSString* postScriptName);
@end

@implementation BHTFontImportDelegate

- (void)fail {
    BHTBundle* bundle = [BHTBundle sharedBundle];
    UIAlertController* alert = [UIAlertController
        alertControllerWithTitle:[bundle localizedStringForKey:@"FONT_IMPORT_FAILED_TITLE"]
                         message:[bundle localizedStringForKey:@"FONT_IMPORT_INVALID_MESSAGE"]
                  preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleCancel handler:nil]];
    [self.host presentViewController:alert animated:YES completion:nil];
}

- (void)documentPicker:(UIDocumentPickerViewController*)controller
    didPickDocumentsAtURLs:(NSArray<NSURL*>*)urls {
    NSURL* picked = urls.firstObject;
    if (!picked) {
        return;
    }

    NSArray<NSDictionary*>* faces = BHTDescribeFontFile(picked);
    if (faces.count == 0) {
        [self fail];
        return;
    }

    // The same font picked again is used as is instead of being copied twice.
    NSSet<NSString*>* known = [NSSet setWithArray:[BHTImportedFonts() valueForKey:@"name"]];
    NSString* firstName = faces.firstObject[@"name"];
    if (![known containsObject:firstName]) {
        NSFileManager* fileManager = NSFileManager.defaultManager;
        NSURL* directory = BHTFontsDirectory();
        [fileManager createDirectoryAtURL:directory
              withIntermediateDirectories:YES
                               attributes:nil
                                    error:nil];
        NSString* fileName = picked.lastPathComponent;
        NSURL* destination = [directory URLByAppendingPathComponent:fileName];
        for (NSInteger i = 2; [fileManager fileExistsAtPath:destination.path]; i++) {
            destination = [directory
                URLByAppendingPathComponent:[NSString stringWithFormat:@"%@-%ld.%@",
                                                                       fileName.stringByDeletingPathExtension,
                                                                       (long)i, fileName.pathExtension]];
        }
        if (![fileManager copyItemAtURL:picked toURL:destination error:nil]) {
            [self fail];
            return;
        }

        CFErrorRef error = NULL;
        BOOL registered = CTFontManagerRegisterFontsForURL((__bridge CFURLRef)destination,
                                                           kCTFontManagerScopeProcess, &error);
        BOOL alreadyRegistered = error && CFErrorGetCode(error) == kCTFontManagerErrorAlreadyRegistered;
        if (error) {
            CFRelease(error);
        }
        if (!registered && !alreadyRegistered) {
            [fileManager removeItemAtURL:destination error:nil];
            [self fail];
            return;
        }
    }

    if (self.completion) {
        self.completion(firstName);
    }
}

@end

void BHTPresentFontImport(UIViewController* host, void (^completion)(NSString* postScriptName)) {
    NSMutableArray<UTType*>* types = [NSMutableArray arrayWithObject:UTTypeFont];
    for (NSString* extension in @[@"ttf", @"otf", @"ttc"]) {
        UTType* type = [UTType typeWithFilenameExtension:extension];
        if (type) {
            [types addObject:type];
        }
    }
    UIDocumentPickerViewController* picker =
        [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:types
                                                                    asCopy:YES];
    BHTFontImportDelegate* delegate = [[BHTFontImportDelegate alloc] init];
    delegate.host = host;
    delegate.completion = completion;
    picker.delegate = delegate;
    picker.allowsMultipleSelection = NO;
    // The picker only holds its delegate weakly.
    objc_setAssociatedObject(picker, &kImportDelegateKey, delegate, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [host presentViewController:picker animated:YES completion:nil];
}
