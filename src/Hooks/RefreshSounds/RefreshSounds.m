#import "RefreshSounds.h"

// 12.3's TFNPullToRefreshControl has no built-in sound path (no soundEffects gate,
// no bundled psst/pop assets), so we play the tweak-bundled sounds ourselves at the
// control's state transitions.

void PlayRefreshSound(RefreshSound type) {
    if (![BHTSettings boolForKey:@"restore_refresh_sounds"]) {
        return;
    }

    NSString* pathKey = (type == RefreshSoundPull) ? @"custom_refresh_pull_sound_path"
                                                   : @"custom_refresh_pop_sound_path";
    NSString* path = [[NSUserDefaults standardUserDefaults] stringForKey:pathKey];
    if (path.length > 0) {
        // Reload on every play so imports take effect without restarting the app.
        static AVAudioPlayer* players[2];
        players[type] = [[AVAudioPlayer alloc] initWithContentsOfURL:[NSURL fileURLWithPath:path]
                                                               error:nil];
        if (players[type] && [players[type] prepareToPlay] && [players[type] play]) {
            return;
        }
    }

    // SystemSoundIDs are a global audio resource, so cache one per sound type
    // instead of re-decoding.
    static SystemSoundID sounds[2] = {0, 0};
    static BOOL initialized[2] = {NO, NO};

    if (!initialized[type]) {
        NSString* soundFile = (type == RefreshSoundPull) ? @"psst2.aac" : @"pop.aac";
        NSURL* soundURL = [[BHTBundle sharedBundle] pathForFile:soundFile];

        if (soundURL && AudioServicesCreateSystemSoundID((__bridge CFURLRef)soundURL, &sounds[type]) ==
                            kAudioServicesNoError) {
            initialized[type] = YES;
        }
    }

    if (initialized[type]) {
        AudioServicesPlaySystemSound(sounds[type]);
    }
}
