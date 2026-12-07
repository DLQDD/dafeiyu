#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <AudioToolbox/AudioToolbox.h>
#import "PetHost.h"

// 不用 Logos：ctor 里直接起宿主，注入环境没有 substrate 也不会崩
__attribute__((constructor)) static void PetDFYInit(void) {
    @autoreleasepool {
        NSString *bundle = [NSBundle mainBundle].bundleIdentifier ?: @"?";
        NSLog(@"[PetDFY] ctor pid=%d bundle=%@", getpid(), bundle);
        dispatch_async(dispatch_get_main_queue(), ^{
            // 注入成功的物理回执：震两下（不依赖日志、不依赖界面）
            for (int i = 0; i < 2; i++) {
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(i * 0.4 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                    AudioServicesPlaySystemSound(kSystemSoundID_Vibrate);
                });
            }
            // 等 SpringBoard 把桌面装好再起窗口
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                [[PetHost shared] start];
            });
        });
    }
}
