// PetDFY 的宿主：SpringBoard 里一个透明窗口 + 全屏 WKWebView，
// 只把宠物所占的那块区域留给 Web，其余触摸全部穿透给系统。
#import <UIKit/UIKit.h>
#import <WebKit/WebKit.h>
#import <dlfcn.h>
#import "HTTPServer.h"

static NSString *const kDomain = @"com.local.dafeiyu";
static NSString *const kNotify = @"com.local.dafeiyu/saved";

static void DaFeiYuPrefsChanged(CFNotificationCenterRef center, void *observer, CFStringRef name,
                                const void *object, CFDictionaryRef userInfo);

static void PDLog(NSString *fmt, ...) {
    va_list ap; va_start(ap, fmt);
    NSString *line = [[NSString alloc] initWithFormat:fmt arguments:ap];
    va_end(ap);
    NSLog(@"[PetDFY] %@", line);
    static NSString *path; static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSString *dir = @"/var/mobile/Library/PetDFY";
        [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
        path = [dir stringByAppendingPathComponent:@"petdfy.log"];
    });
    NSDateFormatter *f = [NSDateFormatter new]; f.dateFormat = @"MM-dd HH:mm:ss";
    NSString *out = [NSString stringWithFormat:@"%@ %@\n", [f stringFromDate:[NSDate date]], line];
    NSFileHandle *h = [NSFileHandle fileHandleForWritingAtPath:path];
    if (!h) [out writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:nil];
    else { [h seekToEndOfFile]; [h writeData:[out dataUsingEncoding:NSUTF8StringEncoding]]; [h closeFile]; }
}

@class PetHost;

@interface PetHitView : UIView
@property (nonatomic, assign) CGRect hitRect;
@end

@implementation PetHitView
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    if (!CGRectContainsPoint(self.hitRect, point)) return nil;
    return [super hitTest:point withEvent:event];
}
- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event {
    return CGRectContainsPoint(self.hitRect, point);
}
@end

@interface PetRootVC : UIViewController
@property (nonatomic, strong) PetHitView *host;
@end

@implementation PetRootVC
- (void)loadView {
    PetHitView *v = [[PetHitView alloc] initWithFrame:UIScreen.mainScreen.bounds];
    v.backgroundColor = [UIColor clearColor];
    v.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.host = v;
    self.view = v;
}
@end

@interface PetHost : NSObject <WKScriptMessageHandler, WKNavigationDelegate>
@property (nonatomic, strong) UIWindow *window;
@property (nonatomic, strong) WKWebView *web;
@property (nonatomic, strong) HTTPServer *server;
@property (nonatomic, strong) NSDictionary *config;
+ (instancetype)shared;
- (void)start;
- (void)reloadConfig;
@end

@implementation PetHost

+ (instancetype)shared {
    static PetHost *s; static dispatch_once_t once;
    dispatch_once(&once, ^{ s = [PetHost new]; });
    return s;
}

#pragma mark - 找资源目录

- (NSString *)resourceRoot {
    NSMutableArray *candidates = [NSMutableArray array];
    // 1) 跟着 dylib 走：<dylib 所在目录>/../Application Support/PetDFY/web 之类
    Dl_info info;
    if (dladdr((__bridge void *)self.class, &info) && info.dli_fname) {
        NSString *dylibDir = [@(info.dli_fname) stringByDeletingLastPathComponent];
        [candidates addObject:[dylibDir stringByAppendingPathComponent:@"../PetDFY/web"]];
        [candidates addObject:[dylibDir stringByAppendingPathComponent:@"../../PetDFY/web"]];
        [candidates addObject:[dylibDir stringByAppendingPathComponent:@"../Application Support/PetDFY/web"]];
        [candidates addObject:[dylibDir stringByAppendingPathComponent:@"../../Application Support/PetDFY/web"]];
    }
    [candidates addObject:@"/var/jb/Library/PetDFY/web"];
    [candidates addObject:@"/Library/PetDFY/web"];
    [candidates addObject:@"/var/jb/Library/Application Support/PetDFY/web"];
    [candidates addObject:@"/Library/Application Support/PetDFY/web"];
    [candidates addObject:@"/var/containers/Bundle/Application/.jbroot/Library/Application Support/PetDFY/web"];
    for (NSString *c in candidates) {
        NSString *p = [c stringByStandardizingPath];
        BOOL isDir = NO;
        if ([[NSFileManager defaultManager] fileExistsAtPath:p isDirectory:&isDir] && isDir) {
            PDLog(@"resource root = %@", p);
            return p;
        }
    }
    PDLog(@"resource root NOT found, tried %@", candidates);
    return nil;
}

- (id)prefValue:(NSString *)key fallback:(id)fallback {
    CFPropertyListRef v = CFPreferencesCopyAppValue((__bridge CFStringRef)key, (__bridge CFStringRef)kDomain);
    id value = CFBridgingRelease(v);
    return value ?: fallback;
}

- (NSDictionary *)loadConfig {
    NSMutableDictionary *d = [NSMutableDictionary dictionary];
    d[@"enabled"] = [self prefValue:@"enabled" fallback:@YES];
    d[@"size"] = [self prefValue:@"size" fallback:@128];
    d[@"fps"] = [self prefValue:@"fps" fallback:@60];
    d[@"scheme"] = [self prefValue:@"scheme" fallback:@"deepseek"];
    d[@"outfit"] = [self prefValue:@"outfit" fallback:@"maid"];
    d[@"roam"] = [self prefValue:@"roam" fallback:@"free"];
    d[@"bottomInset"] = [self prefValue:@"bottomInset" fallback:@12];
    return d;
}

- (UIWindowScene *)pickScene {
    for (UIScene *s in [UIApplication sharedApplication].connectedScenes) {
        if ([s isKindOfClass:[UIWindowScene class]] && s.activationState == UISceneActivationStateForegroundActive)
            return (UIWindowScene *)s;
    }
    for (UIScene *s in [UIApplication sharedApplication].connectedScenes)
        if ([s isKindOfClass:[UIWindowScene class]]) return (UIWindowScene *)s;
    for (UIWindow *w in [UIApplication sharedApplication].windows)
        if (w.windowScene) return w.windowScene;
    id<UIApplicationDelegate> dg = [UIApplication sharedApplication].delegate;
    if ([dg respondsToSelector:@selector(window)]) return ((UIWindow *)[(id)dg window]).windowScene;
    return nil;
}

- (void)start {
    if ([[NSFileManager defaultManager] fileExistsAtPath:@"/var/mobile/Library/PetDFY/disable"]) { PDLog(@"disabled by flag file"); return; }
    @try {
        [self startImpl];
    } @catch (NSException *e) {
        PDLog(@"start crashed: %@", e);
    }
}

- (void)startImpl {
    if (self.window) return;
    NSString *root = [self resourceRoot];
    if (!root) return;

    self.config = [self loadConfig];
    if (![self.config[@"enabled"] boolValue]) { PDLog(@"disabled by prefs"); return; }

    self.server = [HTTPServer new];
    if (![self.server start:root]) { PDLog(@"http server failed"); return; }
    PDLog(@"http on 127.0.0.1:%u root=%@", self.server.port, root);

    UIWindowScene *scene = [self pickScene];
    if (!scene) { PDLog(@"no scene yet, retry"); dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [self start]; }); return; }

    WKWebViewConfiguration *cfg = [WKWebViewConfiguration new];
    cfg.allowsInlineMediaPlayback = YES;
    cfg.mediaTypesRequiringUserActionForPlayback = WKAudiovisualMediaTypeNone;
    WKUserContentController *ucc = [WKUserContentController new];
    [ucc addScriptMessageHandler:self name:@"petEvent"];
    cfg.userContentController = ucc;

    PetRootVC *vc = [PetRootVC new];
    UIWindow *w = [[UIWindow alloc] initWithWindowScene:scene];
    w.frame = scene.coordinateSpace.bounds;
    w.windowLevel = 20000000;
    w.backgroundColor = [UIColor clearColor];
    w.opaque = NO;
    w.rootViewController = vc;
    w.hidden = NO;

    WKWebView *web = [[WKWebView alloc] initWithFrame:vc.view.bounds configuration:cfg];
    web.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    web.backgroundColor = [UIColor clearColor];
    web.opaque = NO;
    web.scrollView.scrollEnabled = NO;
    web.scrollView.backgroundColor = [UIColor clearColor];
    web.navigationDelegate = self;
    if ([web respondsToSelector:NSSelectorFromString(@"setDrawsBackground:")]) {
        [web setValue:@NO forKey:@"drawsBackground"];
    }
    [vc.view addSubview:web];

    self.window = w;
    self.web = web;

    CGFloat size = [self.config[@"size"] doubleValue];
    CGFloat fps = [self.config[@"fps"] doubleValue];
    CGFloat inset = [self.config[@"bottomInset"] doubleValue];
    NSString *url = [NSString stringWithFormat:
        @"http://127.0.0.1:%u/index.html?size=%.0f&fps=%.0f&inset=%.0f&scheme=%@-%@&roam=%@&host=1",
        self.server.port, size, fps, inset, self.config[@"scheme"], self.config[@"outfit"], self.config[@"roam"]];
    PDLog(@"load %@", url);
    [web loadRequest:[NSURLRequest requestWithURL:[NSURL URLWithString:url]]];

    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(reloadConfig)
                                                 name:UIDeviceOrientationDidChangeNotification object:nil];

    CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(),
                                    (__bridge const void *)self, DaFeiYuPrefsChanged,
                                    CFSTR("com.local.dafeiyu/saved"), NULL,
                                    CFNotificationSuspensionBehaviorDeliverImmediately);
}

static void DaFeiYuPrefsChanged(CFNotificationCenterRef center, void *observer, CFStringRef name,
                                const void *object, CFDictionaryRef userInfo) {
    dispatch_async(dispatch_get_main_queue(), ^{
        [[PetHost shared] reloadConfig];
    });
}

- (void)reloadConfig {
    self.config = [self loadConfig];
    BOOL on = [self.config[@"enabled"] boolValue];
    self.window.hidden = !on;
    if (!on) { PDLog(@"pet hidden by prefs"); return; }
    CGFloat size = [self.config[@"size"] doubleValue];
    CGFloat fps = [self.config[@"fps"] doubleValue];
    CGFloat inset = [self.config[@"bottomInset"] doubleValue];
    NSString *url = [NSString stringWithFormat:
        @"http://127.0.0.1:%u/index.html?size=%.0f&fps=%.0f&inset=%.0f&scheme=%@-%@&roam=%@&host=1",
        self.server.port, size, fps, inset, self.config[@"scheme"], self.config[@"outfit"], self.config[@"roam"]];
    PDLog(@"reload %@", url);
    [self.web loadRequest:[NSURLRequest requestWithURL:[NSURL URLWithString:url]]];
}

#pragma mark - 桥

- (void)userContentController:(WKUserContentController *)ucc didReceiveScriptMessage:(WKScriptMessage *)message {
    id body = message.body;
    if (![body isKindOfClass:[NSDictionary class]]) return;
    NSDictionary *d = body;
    NSString *t = d[@"type"] ?: d[@"t"];

    if ([t isEqualToString:@"rect"]) {
        CGRect r = CGRectMake([d[@"x"] doubleValue], [d[@"y"] doubleValue],
                              [d[@"w"] doubleValue], [d[@"h"] doubleValue]);
        PetRootVC *vc = (PetRootVC *)self.window.rootViewController;
        CGFloat pad = 10;
        vc.host.hitRect = CGRectInset(r, -pad, -pad);
    } else if ([t isEqualToString:@"ready"]) {
        PDLog(@"web ready");
        [self reloadConfig];
    } else if ([t isEqualToString:@"log"]) {
        PDLog(@"[web] %@", d[@"msg"]);
    } else if ([t isEqualToString:@"save"]) {
        NSDictionary *s = d[@"settings"];
        if ([s isKindOfClass:[NSDictionary class]]) {
            CFPreferencesSetAppValue((__bridge CFPropertyListRef)s, CFSTR("settings"), (__bridge CFStringRef)kDomain);
            CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);
            PDLog(@"settings saved: %@", s);
        }
    }
}

- (void)webView:(WKWebView *)webView didFinishNavigation:(WKNavigation *)navigation {
    PDLog(@"didFinish");
}

- (void)webView:(WKWebView *)webView didFailNavigation:(WKNavigation *)navigation withError:(NSError *)error {
    PDLog(@"nav fail %@", error.localizedDescription);
}

@end
