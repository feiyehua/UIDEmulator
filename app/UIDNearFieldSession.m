#import "UIDNearFieldSession.h"

// NearField is private API and its headers are not shipped in the public SDK.
// These declarations intentionally cover only the calls used by Aemulo's
// emulation startup path.
@class NFNdefTagSession, NFFieldDetectSession;

@interface NFHardwareManager : NSObject
+ (instancetype)sharedHardwareManager;
- (void)startNdefTagSession:(void (^)(NFNdefTagSession * _Nullable session, NSError * _Nullable error))completion;
- (void)startFieldDetectSession:(void (^)(NFFieldDetectSession * _Nullable session, NSError * _Nullable error))completion;
@end

@interface NFNdefTagSession : NSObject
- (void)setDidStartCallback:(void (^)(NFNdefTagSession *session, NSError * _Nullable error))callback;
- (void)setDidEndCallback:(void (^)(NFNdefTagSession *session, NSError * _Nullable error))callback;
- (void)prioritizeSession;
- (BOOL)enableWrite:(BOOL)enable error:(NSError * _Nullable * _Nullable)error;
- (void)endSession;
@end

@interface NFFieldDetectSession : NSObject
- (void)setDelegate:(id _Nullable)delegate;
- (void)endSession;
@end

@interface UIDNearFieldSession ()
@property(nonatomic, strong, nullable) NFNdefTagSession *ndefSession;
@property(nonatomic, strong, nullable) NFFieldDetectSession *fieldSession;
@property(nonatomic) NSUInteger generation;
@end

@implementation UIDNearFieldSession

+ (instancetype)sharedSession {
    static UIDNearFieldSession *session;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        session = [UIDNearFieldSession new];
    });
    return session;
}

- (void)prepareWithCompletion:(UIDNearFieldCompletion)completion {
    [self end];
    NSUInteger generation = ++self.generation;
    NFHardwareManager *manager = [NFHardwareManager sharedHardwareManager];
    if (!manager) {
        completion(NO, @"NFHardwareManager is unavailable");
        return;
    }

    __block BOOL finished = NO;
    __block BOOL ndefCompletionCalled = NO;
    __block BOOL fieldCompletionCalled = NO;
    __weak typeof(self) weakSelf = self;
    void (^finishOnce)(BOOL, NSString *) = ^(BOOL success, NSString *message) {
        @synchronized (weakSelf) {
            if (finished || !weakSelf || weakSelf.generation != generation) return;
            finished = YES;
        }
        completion(success, message);
    };
    void (^proceedWhenCreated)(void) = ^{
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 600 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) self = weakSelf;
            if (self && self.generation == generation && self.ndefSession && self.fieldSession) {
                finishOnce(YES, @"NearField sessions created; proceeding while didStart is pending");
            }
        });
    };

    [manager startFieldDetectSession:^(NFFieldDetectSession *session, NSError *error) {
        fieldCompletionCalled = YES;
        __strong typeof(weakSelf) self = weakSelf;
        if (!self || self.generation != generation) {
            [session endSession];
            return;
        }
        if (session && !error) {
            self.fieldSession = session;
            // Keeping a field-detect session alive mirrors Aemulo's controller
            // ownership path. No delegate callbacks are needed for UID-only mode.
            [session setDelegate:self];
            proceedWhenCreated();
        } else {
            NSLog(@"[UIDEmulator] Field-detect session failed: %@", error);
        }
    }];

    [manager startNdefTagSession:^(NFNdefTagSession *session, NSError *error) {
        ndefCompletionCalled = YES;
        __strong typeof(weakSelf) self = weakSelf;
        if (!self || self.generation != generation) {
            [session endSession];
            return;
        }
        if (!session || error) {
            finishOnce(NO, [NSString stringWithFormat:@"Unable to create NFC session: %@", error.localizedDescription ?: @"unknown error"]);
            return;
        }

        self.ndefSession = session;
        [session setDidStartCallback:^(NFNdefTagSession *startedSession, NSError *startError) {
            if (startError) {
                finishOnce(NO, [NSString stringWithFormat:@"NFC session start failed: %@", startError.localizedDescription]);
            } else {
                NSError *activationError = nil;
                BOOL activated = [startedSession enableWrite:YES error:&activationError];
                if (!activated || activationError) {
                    finishOnce(NO, [NSString stringWithFormat:@"NFC host-emulation activation failed: %@", activationError.localizedDescription ?: @"unknown error"]);
                } else {
                    finishOnce(YES, @"NFC controller session started");
                }
            }
        }];
        [session setDidEndCallback:^(NFNdefTagSession *endedSession, NSError *endError) {
            (void)endedSession;
            NSLog(@"[UIDEmulator] NFC session ended: %@", endError);
        }];
        [session prioritizeSession];
        proceedWhenCreated();
    }];

    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 4 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        NSString *detail = [NSString stringWithFormat:
            @"NDEF completion=%@, NDEF session=%@, field completion=%@, field session=%@",
            ndefCompletionCalled ? @"yes" : @"no",
            weakSelf.ndefSession ? @"yes" : @"no",
            fieldCompletionCalled ? @"yes" : @"no",
            weakSelf.fieldSession ? @"yes" : @"no"];
        finishOnce(NO, [NSString stringWithFormat:@"Timed out waiting for NFNdefTagSession to start (%@)", detail]);
    });
}

- (void)end {
    self.generation += 1;
    [self.ndefSession endSession];
    [self.fieldSession endSession];
    self.ndefSession = nil;
    self.fieldSession = nil;
}

// NFFieldDetectSession retains the delegate weakly. Keeping these callbacks in
// place prevents the session from running without a valid delegate while UID
// emulation owns the controller.
- (void)fieldDetectSession:(id)session didEnterFieldWithNotification:(id)notification {
    (void)session; (void)notification;
}

- (void)fieldDetectSessionDidExitField:(id)session {
    (void)session;
}

- (void)fieldDetectSession:(id)session didDetectField:(BOOL)fieldPresent {
    (void)session; (void)fieldPresent;
}

- (void)fieldDetectSession:(id)session didDetectTechnology:(id)technology {
    (void)session; (void)technology;
}

- (void)fieldDetectSessionDidEndUnexpectedly:(id)session {
    (void)session;
    NSLog(@"[UIDEmulator] Field-detect session ended unexpectedly");
}

@end
