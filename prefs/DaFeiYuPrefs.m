#import <Preferences/PSListController.h>
#import <Preferences/PSSpecifier.h>

@interface DaFeiYuPrefsListController : PSListController
@end

@implementation DaFeiYuPrefsListController

- (id)specifiers {
    if (!_specifiers) {
        _specifiers = [self loadSpecifiersFromPlistName:@"Root" target:self];
    }
    return _specifiers;
}

// 改完开关后让 SpringBoard 里的桌宠立刻读到新值
- (void)setPreferenceValue:(id)value specifier:(PSSpecifier *)specifier {
    [super setPreferenceValue:value specifier:specifier];
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                         CFSTR("com.local.dafeiyu/saved"), NULL, NULL, true);
}

@end
