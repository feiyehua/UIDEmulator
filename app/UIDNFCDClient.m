#import "UIDNFCDClient.h"
#import "UIDNearFieldSession.h"
#import "XPCShim.h"

static const char *kServiceName = "com.apple.nfcd.hwmanager";
static const char *kMarkerKey = "UIDEmulatorXPC";
static const char *kMessageTypeKey = "MessageType";
static const char *kUIDKey = "UID";
static const char *kSuccessKey = "Success";
static const char *kMessageKey = "Message";

@interface UIDNFCDClient ()
@property(nonatomic) xpc_connection_t connection;
@property(nonatomic) dispatch_queue_t queue;
@end


@implementation UIDNFCDClient

+ (instancetype)sharedClient {
    static UIDNFCDClient *client;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        client = [UIDNFCDClient new];
    });
    return client;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _queue = dispatch_queue_create("com.feiyehua.uidemulator.client", DISPATCH_QUEUE_SERIAL);
        _connection = xpc_connection_create_mach_service(kServiceName, _queue, 0);
        if (_connection) {
            xpc_connection_set_event_handler(_connection, ^(xpc_object_t event) {
                if (xpc_get_type(event) == XPC_TYPE_ERROR) {
                    NSLog(@"[UIDEmulator] XPC connection error");
                }
            });
            xpc_connection_resume(_connection);
        }
    }
    return self;
}

- (void)ping:(UIDNFCDCompletion)completion {
    [self sendType:1 uid:nil completion:completion];
}

- (void)diagnostics:(UIDNFCDCompletion)completion {
    [self sendType:4 uid:nil completion:completion];
}

- (void)startWithUID:(NSData *)uid completion:(UIDNFCDCompletion)completion {
    [[UIDNearFieldSession sharedSession] prepareWithCompletion:^(BOOL success, NSString *message) {
        if (!success) {
            [self finish:completion success:NO message:message];
            return;
        }
        [self sendType:2 uid:uid completion:completion];
    }];
}

- (void)stop:(UIDNFCDCompletion)completion {
    [self sendType:3 uid:nil completion:^(BOOL success, NSString *message) {
        [[UIDNearFieldSession sharedSession] end];
        if (completion) completion(success, message);
    }];
}

- (void)sendType:(int64_t)type uid:(NSData * _Nullable)uid completion:(UIDNFCDCompletion)completion {
    dispatch_async(self.queue, ^{
        if (!self.connection) {
            [self finish:completion success:NO message:@"Unable to create nfcd connection"];
            return;
        }

        xpc_object_t request = xpc_dictionary_create(NULL, NULL, 0);
        xpc_dictionary_set_bool(request, kMarkerKey, true);
        xpc_dictionary_set_int64(request, kMessageTypeKey, type);
        if (uid) {
            xpc_dictionary_set_data(request, kUIDKey, uid.bytes, uid.length);
        }

        xpc_object_t reply = xpc_connection_send_message_with_reply_sync(self.connection, request);
        if (!reply) {
            [self finish:completion success:NO message:@"No reply from nfcd"];
            return;
        }

        if (xpc_get_type(reply) == XPC_TYPE_ERROR) {
            [self finish:completion success:NO message:@"XPC error; verify entitlements and nfcd injection"];
            return;
        }

        BOOL success = xpc_dictionary_get_bool(reply, kSuccessKey);
        const char *rawMessage = xpc_dictionary_get_string(reply, kMessageKey);
        NSString *message = rawMessage ? [NSString stringWithUTF8String:rawMessage] : (success ? @"OK" : @"Failed");
        [self finish:completion success:success message:message];
    });
}

- (void)finish:(UIDNFCDCompletion)completion success:(BOOL)success message:(NSString *)message {
    if (!completion) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        completion(success, message);
    });
}

@end
