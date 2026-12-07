#import <Foundation/Foundation.h>

@interface HTTPServer : NSObject
@property (nonatomic, copy) NSString *root;
@property (nonatomic, assign, readonly) uint16_t port;
- (BOOL)start:(NSString *)root;
- (void)stop;
@end
