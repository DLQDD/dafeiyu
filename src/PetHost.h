#import <Foundation/Foundation.h>

@interface PetHost : NSObject
+ (instancetype)shared;
- (void)start;
@end
