#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef void (^UIDNFCDCompletion)(BOOL success, NSString *message);

@interface UIDNFCDClient : NSObject
+ (instancetype)sharedClient;
- (void)ping:(UIDNFCDCompletion)completion;
- (void)diagnostics:(UIDNFCDCompletion)completion;
- (void)startWithUID:(NSData *)uid completion:(UIDNFCDCompletion)completion;
- (void)stop:(UIDNFCDCompletion)completion;
@end

NS_ASSUME_NONNULL_END
