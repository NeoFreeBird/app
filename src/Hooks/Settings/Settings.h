#import "../HookHelpers.h"

static const void* SettingsRowKey = &SettingsRowKey;
static const void* SettingsGestureKey = &SettingsGestureKey;

UIViewController* NeoFreeBirdSettingsForCurrentAccount(void);

// Puts the NeoFreeBird row on top of X's settings, and keeps it in shape.
void UpdateNeoFreeBirdSettingsRow(UIViewController* settings);
