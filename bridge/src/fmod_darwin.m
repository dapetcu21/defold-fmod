#include "fmod_bridge.h"
#import <Foundation/Foundation.h>

#if TARGET_OS_IPHONE

#import <AVFoundation/AVFoundation.h>

#define AUDIO_RESUME_RETRY_COUNT 20
#define AUDIO_RESUME_RETRY_INTERVAL 0.2

static NSTimer * resumeTimer = nil;

// Configure the audio session with the appropriate category for iOS
static void configureAudioSession() {
    @autoreleasepool {
        NSError * error;
        
        // Set the category to AVAudioSessionCategoryAmbient to allow our app's audio
        // to mix with audio from other apps (like music players)
        BOOL categorySuccess = [[AVAudioSession sharedInstance] setCategory:AVAudioSessionCategoryAmbient error:&error];
        
        if (!categorySuccess) {
            if (error) {
                LOGW("Cannot set audio session category: %s", [[error localizedDescription] UTF8String]);
            } else {
                LOGW("Cannot set audio session category and no error was issued");
            }
        }
    }
}

// In case it doesn't work from the first try, retry activating the audio session
// a few times. For example, after dismissing a phone call, [AVAudioSession setActive: error:]
// errors out from the first try, but works on the second
static void resumeAudioSession(int retries) {
    @autoreleasepool {
        // Configure the audio session before activating it
        configureAudioSession();
        
        NSError * error;
        BOOL success = [[AVAudioSession sharedInstance] setActive:TRUE error: &error];
        if (success) {
            FMODBridge_resumeMixer();
            return;
        }

        if (error) {
            LOGW("Cannot activate audio session: %s", [[error localizedDescription] UTF8String]);
        } else {
            LOGW("Cannot activate audio session and no error was issued");
        }

        if (retries <= 0) {
            LOGE("Cannot activate audio session. Not retrying anymore.");
            return;
        }

        resumeTimer = [NSTimer
            scheduledTimerWithTimeInterval: AUDIO_RESUME_RETRY_INTERVAL
            repeats: NO
            block: ^(NSTimer *timer) {
                resumeTimer = nil;
                resumeAudioSession(retries - 1);
            }
        ];
    }
}

void FMODBridge_initIOSInterruptionHandler() {
    @autoreleasepool {
        // Configure the audio session during initialization
        configureAudioSession();
        
        [[NSNotificationCenter defaultCenter] addObserverForName:AVAudioSessionInterruptionNotification object:nil queue:nil usingBlock:^(NSNotification *notification) {
            NSUInteger typeValue = [[notification.userInfo valueForKey:AVAudioSessionInterruptionTypeKey] intValue];

            if (typeValue == AVAudioSessionInterruptionTypeBegan) {
                if (resumeTimer) {
                    [resumeTimer invalidate];
                    resumeTimer = nil;
                }
                FMODBridge_suspendMixer();

            } else if (typeValue == AVAudioSessionInterruptionTypeEnded) {
                NSUInteger optionsValue = [[notification.userInfo valueForKey:AVAudioSessionInterruptionOptionKey] intValue];
                if (optionsValue & AVAudioSessionInterruptionOptionShouldResume) {
                    resumeAudioSession(AUDIO_RESUME_RETRY_COUNT);
                }
            }
        }];
    }
}

#endif
