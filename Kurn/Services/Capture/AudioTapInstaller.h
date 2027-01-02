//
//  AudioTapInstaller.h
//  Kurn
//
//  `installTapOnBus:` reports a format the hardware no longer has (a route
//  still changing) by raising an NSException, which Swift cannot catch: the
//  app aborted while resuming a recording. This turns it into an NSError.
//

#import <AVFAudio/AVFAudio.h>

NS_ASSUME_NONNULL_BEGIN

@interface KurnAudioTapInstaller : NSObject

/// Install a tap on bus 0 of `node`. Fails with the system's error (iOS 27),
/// or with the caught exception's name and reason.
+ (BOOL)installTapOnNode:(AVAudioNode *)node
              bufferSize:(AVAudioFrameCount)bufferSize
                  format:(AVAudioFormat *)format
                   block:(AVAudioNodeTapBlock)block
                   error:(NSError **)error
    NS_SWIFT_NAME(installTap(on:bufferSize:format:block:));

@end

NS_ASSUME_NONNULL_END
