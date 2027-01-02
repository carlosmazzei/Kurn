//
//  AudioTapInstaller.m
//  Kurn
//

#import "AudioTapInstaller.h"

@implementation KurnAudioTapInstaller

+ (BOOL)installTapOnNode:(AVAudioNode *)node
              bufferSize:(AVAudioFrameCount)bufferSize
                  format:(AVAudioFormat *)format
                   block:(AVAudioNodeTapBlock)block
                   error:(NSError **)error {
    @try {
        if (@available(iOS 27.0, macOS 27.0, *)) {
            return [node installTapOnBus:0 bufferSize:bufferSize format:format error:error block:block];
        }
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
        [node installTapOnBus:0 bufferSize:bufferSize format:format block:block];
#pragma clang diagnostic pop
        return YES;
    } @catch (NSException *exception) {
        if (error) {
            *error = [NSError errorWithDomain:exception.name
                                         code:0
                                     userInfo:@{NSLocalizedDescriptionKey: exception.reason ?: exception.name}];
        }
        return NO;
    }
}

@end
