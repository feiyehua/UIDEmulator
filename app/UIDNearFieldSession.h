#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef void (^UIDNearFieldCompletion)(BOOL success, NSString *message);

@interface UIDNearFieldSession : NSObject
+ (instancetype)sharedSession;
- (void)prepareWithCompletion:(UIDNearFieldCompletion)completion;
- (void)end;
@end

NS_ASSUME_NONNULL_END
