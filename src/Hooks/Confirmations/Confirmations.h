#import <AVFoundation/AVFoundation.h>
#import "../HookHelpers.h"

static char kBlockConfirmHandlerKey;
static BOOL awaitingBlockAlert = NO;

BOOL UndoTweetEnabled(void);
BOOL FastBlockEnabled(void);
void PlayCustomSendSound(void);
void ShowConfirmation(void (^confirmed)(void));
void ShowConfirmationWithCancel(void (^confirmed)(void), void (^cancelled)(void));
