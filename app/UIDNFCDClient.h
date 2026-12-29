#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef void (^UIDNFCDCompletion)(BOOL success, NSString *message);

@interface UIDNFCDClient : NSObject
+ (instancetype)sharedClient NS_SWIFT_NAME(shared());
- (void)ping:(UIDNFCDCompletion)completion;
- (void)diagnostics:(UIDNFCDCompletion)completion;
- (void)startWithUID:(NSData *)uid completion:(UIDNFCDCompletion)completion NS_SWIFT_NAME(start(uid:completion:));
- (void)stop:(UIDNFCDCompletion)completion;
@end

NS_ASSUME_NONNULL_END
