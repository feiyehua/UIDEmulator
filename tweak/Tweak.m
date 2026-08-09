#import <Foundation/Foundation.h>
#import <IOKit/IOKitLib.h>
#import <substrate.h>
#import "XPCShim.h"
#import <sys/socket.h>
#import <unistd.h>
#import <stdatomic.h>
#import <objc/runtime.h>
#import <stdarg.h>

static const char *kMarkerKey = "UIDEmulatorXPC";
static const char *kMessageTypeKey = "MessageType";
static const char *kUIDKey = "UID";
static const char *kSuccessKey = "Success";
static const char *kMessageKey = "Message";

static _Atomic(int) gNFCSocket = -1;
static _Atomic(bool) gEmulationActive = false;
static _Atomic(bool) gRequiresCRC = false;
static io_connect_t gStockholmConnection = IO_OBJECT_NULL;
static dispatch_queue_t gCommandQueue;
static dispatch_semaphore_t gResponseSemaphore;
static NSMutableArray<NSString *> *gDiagnosticLines;
static NSMutableData *gRXBuffer;
static _Atomic(uint16_t) gExpectedResponse = 0;
static _Atomic(int) gResponseStatus = -1;

static int (*orig_socket)(int, int, int);
static ssize_t (*orig_write)(int, const void *, size_t);
static ssize_t (*orig_read)(int, void *, size_t);
static void (*orig_xpc_connection_set_event_handler)(xpc_connection_t, xpc_handler_t);
static void (*orig_background_start)(id, SEL);
static id (*orig_controller_info_init)(id, SEL, NSDictionary *);
static BOOL gBackgroundHookInstalled = NO;
static BOOL gReaderModeHookInstalled = NO;
static BOOL gProtectionHookInstalled = NO;
static BOOL gControllerInfoHookInstalled = NO;

static void RecordDiagnostic(NSString *format, ...) NS_FORMAT_FUNCTION(1, 2);
static void RecordDiagnostic(NSString *format, ...) {
    va_list arguments;
    va_start(arguments, format);
    NSString *line = [[NSString alloc] initWithFormat:format arguments:arguments];
    va_end(arguments);
    NSString *stamped = [NSString stringWithFormat:@"%.3f %@", CFAbsoluteTimeGetCurrent(), line];
    @synchronized (gDiagnosticLines) {
        [gDiagnosticLines addObject:stamped];
        while (gDiagnosticLines.count > 80) [gDiagnosticLines removeObjectAtIndex:0];
    }
    NSLog(@"[UIDEmulatorNFCD] %@", line);
}

static NSString *DiagnosticSnapshot(void) {
    @synchronized (gDiagnosticLines) {
        return gDiagnosticLines.count ? [gDiagnosticLines componentsJoinedByString:@"\n"] : @"No nfcd diagnostics recorded";
    }
}

static NSString *DiagnosticHex(const void *bytes, size_t length) {
    const uint8_t *values = bytes;
    NSMutableString *hex = [NSMutableString stringWithCapacity:length * 2];
    for (size_t index = 0; index < length; index++) [hex appendFormat:@"%02X", values[index]];
    return hex;
}

static uint16_t CRCCCITT(const uint8_t *bytes, size_t length) {
    uint16_t crc = 0xFFFF;
    for (size_t index = 0; index < length; index++) {
        crc ^= (uint16_t)bytes[index] << 8;
        for (NSUInteger bit = 0; bit < 8; bit++) {
            crc = (crc & 0x8000) ? (uint16_t)((crc << 1) ^ 0x1021) : (uint16_t)(crc << 1);
        }
    }
    return crc;
}

static int replacement_socket(int domain, int type, int protocol) {
    int result = orig_socket(domain, type, protocol);
    if (domain == AF_SYSTEM && result >= 0) {
        atomic_store(&gNFCSocket, result);
        @synchronized (gRXBuffer) {
            [gRXBuffer setLength:0];
        }
        RecordDiagnostic(@"Captured NFC AF_SYSTEM socket: %d", result);
    }
    return result;
}

static ssize_t replacement_write(int fd, const void *buffer, size_t length) {
    ssize_t result = orig_write(fd, buffer, length);
    if (result > 0 && fd == atomic_load(&gNFCSocket) && length >= 5 && !atomic_load(&gRequiresCRC)) {
        const uint8_t *bytes = buffer;
        uint16_t expected = CRCCCITT(bytes, length - 2);
        uint16_t trailing = ((uint16_t)bytes[length - 2] << 8) | bytes[length - 1];
        if (expected == trailing) {
            atomic_store(&gRequiresCRC, true);
            RecordDiagnostic(@"Detected CRC-framed NFC transport from stock nfcd write %@", DiagnosticHex(buffer, length));
        }
    }
    return result;
}

static void ProcessRXChunk(const void *buffer, size_t length) {
    @synchronized (gRXBuffer) {
        [gRXBuffer appendBytes:buffer length:length];
        while (gRXBuffer.length >= 3) {
            const uint8_t *bytes = gRXBuffer.bytes;
            size_t nciLength = 3 + bytes[2];
            size_t wireLength = nciLength + (atomic_load(&gRequiresCRC) ? 2 : 0);
            if (gRXBuffer.length < wireLength) return;

            NSData *frame = [gRXBuffer subdataWithRange:NSMakeRange(0, wireLength)];
            [gRXBuffer replaceBytesInRange:NSMakeRange(0, wireLength) withBytes:NULL length:0];
            const uint8_t *frameBytes = frame.bytes;
            RecordDiagnostic(@"NCI FRAME RX %@", DiagnosticHex(frameBytes, frame.length));

            if (atomic_load(&gRequiresCRC)) {
                uint16_t expectedCRC = CRCCCITT(frameBytes, nciLength);
                uint16_t actualCRC = ((uint16_t)frameBytes[nciLength] << 8) | frameBytes[nciLength + 1];
                if (expectedCRC != actualCRC) {
                    RecordDiagnostic(@"NCI RX CRC mismatch: expected %04X, received %04X", expectedCRC, actualCRC);
                    continue;
                }
            }

            if (frameBytes[2] < 1) continue;
            uint16_t actual = ((uint16_t)frameBytes[0] << 8) | frameBytes[1];
            uint16_t expected = atomic_load(&gExpectedResponse);
            if (expected != 0 && actual == expected) {
                atomic_store(&gResponseStatus, frameBytes[3]);
                atomic_store(&gExpectedResponse, 0);
                dispatch_semaphore_signal(gResponseSemaphore);
            }
        }
    }
}

static ssize_t replacement_read(int fd, void *buffer, size_t length) {
    ssize_t result = orig_read(fd, buffer, length);
    if (result > 0 && fd == atomic_load(&gNFCSocket) && atomic_load(&gEmulationActive)) {
        RecordDiagnostic(@"NCI RX %@", DiagnosticHex(buffer, (size_t)result));
        ProcessRXChunk(buffer, (size_t)result);
    }
    return result;
}

static void replacement_background_start(id self, SEL command) {
    if (atomic_load(&gEmulationActive)) {
        RecordDiagnostic(@"Suppressed background tag reading while emulating");
        return;
    }
    if (orig_background_start) orig_background_start(self, command);
}

static BOOL replacement_reader_mode_supported(id self, SEL command) {
    (void)self; (void)command;
    return YES;
}

static BOOL replacement_requires_reader_protection(id self, SEL command) {
    (void)self; (void)command;
    return NO;
}

static id replacement_controller_info_init(id self, SEL command, NSDictionary *dictionary) {
    NSMutableDictionary *patched = [dictionary mutableCopy];
    patched[@"hasLPCDSupport"] = @YES;
    return orig_controller_info_init ? orig_controller_info_init(self, command, patched) : self;
}

static BOOL SetGPIO(uint64_t state) {
    if (gStockholmConnection == IO_OBJECT_NULL) return NO;
    uint64_t output = 0;
    uint32_t outputCount = 1;
    kern_return_t result = IOConnectCallScalarMethod(
        gStockholmConnection, 3, &state, 1, &output, &outputCount
    );
    return result == KERN_SUCCESS;
}

static BOOL SendBytes(NSData *data, NSString **error) {
    int socketFD = atomic_load(&gNFCSocket);
    if (socketFD < 0) {
        if (error) *error = @"NFC socket has not been captured yet; restart nfcd and try again";
        return NO;
    }
    if (data.length < 2) {
        if (error) *error = @"Refusing to send an empty NCI command";
        return NO;
    }

    const uint8_t *command = data.bytes;
    uint8_t responseByte0 = (command[0] & 0x0F) | 0x40;
    uint16_t expectedResponse = ((uint16_t)responseByte0 << 8) | command[1];
    atomic_store(&gResponseStatus, -1);
    atomic_store(&gExpectedResponse, expectedResponse);
    while (dispatch_semaphore_wait(gResponseSemaphore, DISPATCH_TIME_NOW) == 0) {}

    NSData *wireData = data;
    if (atomic_load(&gRequiresCRC)) {
        NSMutableData *framed = [data mutableCopy];
        uint16_t crc = CRCCCITT(data.bytes, data.length);
        const uint8_t crcBytes[] = {(uint8_t)(crc >> 8), (uint8_t)(crc & 0xFF)};
        [framed appendBytes:crcBytes length:sizeof(crcBytes)];
        wireData = framed;
    }

    SetGPIO(1);
    ssize_t written = orig_write(socketFD, wireData.bytes, wireData.length);
    SetGPIO(0);
    RecordDiagnostic(@"NCI TX %@ (%ld, CRC=%@)", DiagnosticHex(wireData.bytes, wireData.length), (long)written,
                     atomic_load(&gRequiresCRC) ? @"yes" : @"no");
    if (written != (ssize_t)wireData.length) {
        atomic_store(&gExpectedResponse, 0);
        if (error) *error = [NSString stringWithFormat:@"NCI write failed (%ld/%lu)", (long)written, (unsigned long)wireData.length];
        return NO;
    }

    long waitResult = dispatch_semaphore_wait(
        gResponseSemaphore,
        dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1500 * NSEC_PER_MSEC))
    );
    atomic_store(&gExpectedResponse, 0);
    if (waitResult != 0 && !atomic_load(&gRequiresCRC)) {
        NSMutableData *retryData = [data mutableCopy];
        uint16_t crc = CRCCCITT(data.bytes, data.length);
        const uint8_t crcBytes[] = {(uint8_t)(crc >> 8), (uint8_t)(crc & 0xFF)};
        [retryData appendBytes:crcBytes length:sizeof(crcBytes)];

        atomic_store(&gResponseStatus, -1);
        atomic_store(&gExpectedResponse, expectedResponse);
        while (dispatch_semaphore_wait(gResponseSemaphore, DISPATCH_TIME_NOW) == 0) {}
        SetGPIO(1);
        ssize_t retryWritten = orig_write(socketFD, retryData.bytes, retryData.length);
        SetGPIO(0);
        RecordDiagnostic(@"NCI retry with CRC %@ (%ld)", DiagnosticHex(retryData.bytes, retryData.length), (long)retryWritten);
        if (retryWritten == (ssize_t)retryData.length) {
            waitResult = dispatch_semaphore_wait(
                gResponseSemaphore,
                dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1500 * NSEC_PER_MSEC))
            );
            if (waitResult == 0) {
                atomic_store(&gRequiresCRC, true);
                RecordDiagnostic(@"CRC retry succeeded; enabling CRC framing");
            }
        }
        atomic_store(&gExpectedResponse, 0);
    }
    if (waitResult != 0) {
        if (error) *error = [NSString stringWithFormat:@"No NCI response for %02X %02X", command[0], command[1]];
        return NO;
    }
    int status = atomic_load(&gResponseStatus);
    if (status != 0) {
        if (error) *error = [NSString stringWithFormat:@"NCI command %02X %02X rejected with status 0x%02X", command[0], command[1], status & 0xFF];
        return NO;
    }
    return YES;
}

static NSData *DataFromHex(NSString *hex) {
    if ((hex.length % 2) != 0) return nil;
    NSMutableData *result = [NSMutableData dataWithCapacity:hex.length / 2];
    NSCharacterSet *invalid = [[NSCharacterSet characterSetWithCharactersInString:@"0123456789abcdefABCDEF"] invertedSet];
    if ([hex rangeOfCharacterFromSet:invalid].location != NSNotFound) return nil;

    for (NSUInteger index = 0; index < hex.length; index += 2) {
        unsigned int byte = 0;
        NSString *pair = [hex substringWithRange:NSMakeRange(index, 2)];
        if (![[NSScanner scannerWithString:pair] scanHexInt:&byte]) return nil;
        uint8_t value = (uint8_t)byte;
        [result appendBytes:&value length:1];
    }
    return result;
}

static BOOL SendHex(NSString *hex, NSString **error) {
    NSData *data = DataFromHex(hex);
    if (!data) {
        if (error) *error = @"Internal invalid hexadecimal NCI command";
        return NO;
    }
    return SendBytes(data, error);
}

static NSString *HexFromData(NSData *data) {
    const uint8_t *bytes = data.bytes;
    NSMutableString *result = [NSMutableString stringWithCapacity:data.length * 2];
    for (NSUInteger index = 0; index < data.length; index++) {
        [result appendFormat:@"%02X", bytes[index]];
    }
    return result;
}

static BOOL StartUIDEmulation(NSData *uid, NSString **error) {
    NSUInteger length = uid.length;
    if (length != 4 && length != 7 && length != 10) {
        if (error) *error = @"UID must contain exactly 4, 7, or 10 bytes";
        return NO;
    }

    uint8_t payloadLength = (uint8_t)(3 + length);
    NSMutableData *setConfig = [NSMutableData data];
    const uint8_t header[] = {0x20, 0x02, payloadLength, 0x01, 0x33, (uint8_t)length};
    [setConfig appendBytes:header length:sizeof(header)];
    [setConfig appendData:uid];

    atomic_store(&gEmulationActive, true);
    if (!SendHex(@"21060100", error)) {
        atomic_store(&gEmulationActive, false);
        return NO;
    } // RF_DEACTIVATE_CMD (idle)
    usleep(30000);
    if (!SendBytes(setConfig, error)) {
        atomic_store(&gEmulationActive, false);
        return NO;
    } // CORE_SET_CONFIG: LA_NFCID1
    usleep(30000);
    if (!SendHex(@"21030703800181018201", error)) {
        atomic_store(&gEmulationActive, false);
        return NO;
    } // RF_DISCOVER listen A/B/F

    return YES;
}

static BOOL StopUIDEmulation(NSString **error) {
    BOOL result = SendHex(@"21060100", error);
    atomic_store(&gEmulationActive, false);
    return result;
}

static void SendReply(xpc_object_t event, BOOL success, NSString *message) {
    xpc_object_t reply = xpc_dictionary_create_reply(event);
    if (!reply) return;
    xpc_dictionary_set_bool(reply, kSuccessKey, success);
    xpc_dictionary_set_string(reply, kMessageKey, message.UTF8String ?: "");

    xpc_connection_t remote = xpc_dictionary_get_remote_connection(event);
    if (remote) xpc_connection_send_message(remote, reply);
}

static BOOL IsUIDEmulatorRequest(xpc_object_t event) {
    return xpc_get_type(event) == XPC_TYPE_DICTIONARY &&
           xpc_dictionary_get_bool(event, kMarkerKey);
}

static void HandleUIDEmulatorRequest(xpc_object_t event) {
    dispatch_async(gCommandQueue, ^{
        int64_t type = xpc_dictionary_get_int64(event, kMessageTypeKey);
        BOOL success = NO;
        NSString *message = nil;

        switch (type) {
            case 1:
                success = atomic_load(&gNFCSocket) >= 0 && gStockholmConnection != IO_OBJECT_NULL;
                message = success
                    ? [NSString stringWithFormat:@"nfcd injection is active (CRC=%@)", atomic_load(&gRequiresCRC) ? @"yes" : @"no"]
                    : @"Injected, but NFC driver/socket is unavailable";
                break;
            case 2: {
                size_t length = 0;
                const void *bytes = xpc_dictionary_get_data(event, kUIDKey, &length);
                NSData *uid = bytes ? [NSData dataWithBytes:bytes length:length] : nil;
                if (!uid) {
                    message = @"Missing UID data";
                    break;
                }
                success = StartUIDEmulation(uid, &message);
                if (success) message = [NSString stringWithFormat:@"Emulating UID %@", HexFromData(uid)];
                else message = [NSString stringWithFormat:@"%@\n\n%@", message ?: @"UID emulation failed", DiagnosticSnapshot()];
                break;
            }
            case 3:
                success = StopUIDEmulation(&message);
                if (success) message = @"UID emulation stopped";
                break;
            case 4:
                success = YES;
                message = DiagnosticSnapshot();
                break;
            default:
                message = @"Unsupported message type";
                break;
        }

        SendReply(event, success, message ?: (success ? @"OK" : @"Failed"));
    });
}

static void replacement_xpc_connection_set_event_handler(xpc_connection_t connection, xpc_handler_t handler) {
    xpc_handler_t originalHandler = [handler copy];
    orig_xpc_connection_set_event_handler(connection, ^(xpc_object_t event) {
        if (IsUIDEmulatorRequest(event)) {
            HandleUIDEmulatorRequest(event);
        } else {
            originalHandler(event);
        }
    });
}

static BOOL OpenStockholmControl(void) {
    io_service_t service = IOServiceGetMatchingService(kIOMasterPortDefault, IOServiceNameMatching("AppleStockholmControl"));
    if (service == IO_OBJECT_NULL) return NO;
    kern_return_t result = IOServiceOpen(service, mach_task_self(), 0, &gStockholmConnection);
    IOObjectRelease(service);
    return result == KERN_SUCCESS;
}

static BOOL HookInstanceMethod(NSString *className, SEL selector, IMP replacement, IMP *original) {
    Class cls = objc_getClass(className.UTF8String);
    if (!cls || !class_getInstanceMethod(cls, selector)) {
        RecordDiagnostic(@"Optional hook unavailable: %@ %@", className, NSStringFromSelector(selector));
        return NO;
    }
    MSHookMessageEx(cls, selector, replacement, original);
    RecordDiagnostic(@"Installed hook: %@ %@", className, NSStringFromSelector(selector));
    return YES;
}

static void InstallCompatibilityHooks(void) {
    if (!gBackgroundHookInstalled) {
        gBackgroundHookInstalled = HookInstanceMethod(
            @"NFBackgroundTagReadingManager", @selector(start),
            (IMP)replacement_background_start, (IMP *)&orig_background_start
        );
    }
    if (!gReaderModeHookInstalled) {
        gReaderModeHookInstalled = HookInstanceMethod(
            @"_NFHardwareManager", @selector(isReaderModeSupported),
            (IMP)replacement_reader_mode_supported, NULL
        );
        if (!gReaderModeHookInstalled) {
            gReaderModeHookInstalled = HookInstanceMethod(
                @"NFHardwareManager", @selector(isReaderModeSupported),
                (IMP)replacement_reader_mode_supported, NULL
            );
        }
    }
    if (!gProtectionHookInstalled) {
        gProtectionHookInstalled = HookInstanceMethod(
            @"NFDriverWrapper", @selector(requiresReaderModeProtection),
            (IMP)replacement_requires_reader_protection, NULL
        );
    }
    if (!gControllerInfoHookInstalled) {
        gControllerInfoHookInstalled = HookInstanceMethod(
            @"NFHardwareControllerInfo", @selector(initWithDictionary:),
            (IMP)replacement_controller_info_init, (IMP *)&orig_controller_info_init
        );
    }
}

__attribute__((constructor)) static void UIDEmulatorInitialize(void) {
    @autoreleasepool {
        gDiagnosticLines = [NSMutableArray array];
        RecordDiagnostic(@"UIDEmulatorNFCD build 0.6.0");
        gRXBuffer = [NSMutableData data];
        gCommandQueue = dispatch_queue_create("com.example.uidemulator.nfcd", DISPATCH_QUEUE_SERIAL);
        gResponseSemaphore = dispatch_semaphore_create(0);

        if (!OpenStockholmControl()) {
            RecordDiagnostic(@"Failed to open AppleStockholmControl");
        } else {
            RecordDiagnostic(@"Opened AppleStockholmControl");
        }

        MSHookFunction((void *)socket, (void *)replacement_socket, (void **)&orig_socket);
        MSHookFunction((void *)write, (void *)replacement_write, (void **)&orig_write);
        MSHookFunction((void *)read, (void *)replacement_read, (void **)&orig_read);
        MSHookFunction((void *)xpc_connection_set_event_handler,
                       (void *)replacement_xpc_connection_set_event_handler,
                       (void **)&orig_xpc_connection_set_event_handler);

        InstallCompatibilityHooks();
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 1 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
            InstallCompatibilityHooks();
        });
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 4 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
            InstallCompatibilityHooks();
        });

        RecordDiagnostic(@"Loaded into nfcd");
    }
}
