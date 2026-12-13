#import "LogitechLiftButtons.h"
#import "LiftActivation.h"
#import "Device.h"
#import "Threads.h"
#import "UNIXSignals.h"
#import "Mac_Mouse_Fix_Helper-Swift.h"
#import <IOKit/hid/IOHIDKeys.h>

enum {
    liftVendorID = 0x046d,
    liftProductID = 0xb031,
    hidppReportID = 0x11,
    hidppReportLength = 20,
    directDeviceIndex = 0xff,
    softwareID = 0x0e,
    allThumbButtons = 0x03,
};

// Reprogrammable Controls V4 (HID++ feature 0x1b04).
static const uint16_t controlIDs[] = {0x0053, 0x0056};
static CFStringRef const reportingMode = CFSTR("MacMouseFix.LiftConfiguration");

static MFEventType listenedButtons;
static BOOL refreshScheduled, shuttingDown;

@interface LogitechLiftButtons ()
+ (void)scheduleRefresh;
@end

@interface LiftConnection : NSObject
- (instancetype)initWithDevice:(Device *)device;
- (void)updateReporting:(BOOL)enabled;
- (void)disconnect;
@end

static NSMapTable<Device *, LiftConnection *> *connections;

@implementation LiftConnection {
    Device *_device;
    LiftActivation *_activation;
    io_service_t _service;
    IOHIDDeviceRef _transport;
    CFStringRef _scheduledMode;
    NSMutableData *_inputBuffer;
    NSString *_ownershipKey;
    uint8_t _feature, _ownedButtons, _reportedButtons, _pressedButtons, _forwardedButtons;
    uint8_t _requestedFeature, _requestedFunction, _reply[hidppReportLength];
    BOOL _receivedReply, _waitingForReply, _configuring, _capturing;
    BOOL _sawNativeThumbPress, _requestFailed;
}

- (instancetype)initWithDevice:(Device *)device {
    if (!(self = [super init])) return nil;
    _device = device;
    _activation = [LiftActivation new];
    IOHIDDeviceRef hid = device.iohidDevice;
    if (!hid) return nil;
    _service = IOHIDDeviceGetService(hid);
    uint64_t registryID;
    if (IORegistryEntryGetRegistryEntryID(_service, &registryID) != KERN_SUCCESS) {
        return nil;
    }
    _ownershipKey = [NSString stringWithFormat:@"LiftHIDPP.%llu", (unsigned long long)registryID];
    return self;
}

- (void)recordOwnedButtons:(uint8_t)buttons {
    // Record ownership before writing the device so a restarted helper can recover a partial update.
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    if (buttons) [defaults setInteger:buttons forKey:_ownershipKey];
    else [defaults removeObjectForKey:_ownershipKey];
    [defaults synchronize];
    _ownedButtons = buttons;
}

static void receiveReport(void *context, IOReturn result, void *sender, IOHIDReportType type,
                          uint32_t reportID, uint8_t *report, CFIndex length) {
    if (result != kIOReturnSuccess) return;
    LiftConnection *connection = (__bridge LiftConnection *)context;
    if (reportID == hidppReportID && length >= 7 && length <= hidppReportLength) {
        [connection receiveReport:report length:length];
    } else if (reportID == 0x02 && length >= 3 && report[0] == reportID) {
        [connection observeNativeThumbButtons:report[1] & 0x18];
    }
}

- (BOOL)openTransport {
    if (_transport) return YES;
    IOHIDDeviceRef transport = IOHIDDeviceCreate(NULL, _service);
    if (!transport) return NO;
    IOReturn result = IOHIDDeviceOpen(transport, kIOHIDOptionsTypeNone);
    if (result != kIOReturnSuccess) {
        CFRelease(transport);
        DDLogInfo("Could not open the Bluetooth Lift for HID++ (0x%x)", result);
        return NO;
    }

    _transport = transport;
    NSNumber *reportLength = (__bridge NSNumber *)IOHIDDeviceGetProperty(transport, CFSTR(kIOHIDMaxInputReportSizeKey));
    _inputBuffer = [NSMutableData dataWithLength:MAX(hidppReportLength, reportLength.unsignedIntegerValue)];
    IOHIDDeviceRegisterInputReportCallback(transport, _inputBuffer.mutableBytes, (CFIndex)_inputBuffer.length,
                                          receiveReport, (__bridge void *)self);
    return YES;
}

- (void)scheduleReportsInMode:(CFStringRef)mode {
    // IOKit tracks a single scheduling mode for an IOHIDDevice.
    if (_scheduledMode) IOHIDDeviceUnscheduleFromRunLoop(_transport, IOThread.runLoop, _scheduledMode);
    _scheduledMode = mode;
    if (mode) IOHIDDeviceScheduleWithRunLoop(_transport, IOThread.runLoop, mode);
}

- (void)closeTransport {
    if (!_transport) return;
    [self scheduleReportsInMode:NULL];
    IOHIDDeviceRegisterInputReportCallback(_transport, _inputBuffer.mutableBytes, (CFIndex)_inputBuffer.length, NULL, NULL);
    IOHIDDeviceClose(_transport, kIOHIDOptionsTypeNone);
    CFRelease(_transport);
    _transport = NULL;
    _inputBuffer = nil;
    _feature = 0;
    _reportedButtons = 0;
    _sawNativeThumbPress = NO;
}

- (BOOL)requestFeature:(uint8_t)feature function:(uint8_t)function argument:(uint16_t)argument flags:(uint8_t)flags {
    _requestedFeature = feature;
    _requestedFunction = (function << 4) | softwareID;
    _receivedReply = NO;
    _waitingForReply = YES;
    uint8_t request[hidppReportLength] = {
        hidppReportID, directDeviceIndex, feature, _requestedFunction, argument >> 8, argument & 0xff, flags
    };
    IOReturn result = IOHIDDeviceSetReport(_transport, kIOHIDReportTypeOutput, hidppReportID, request, sizeof(request));
    if (result == kIOReturnSuccess) {
        // Only the HID callback runs in this mode. The app's event handling resumes once the request finishes.
        CFAbsoluteTime deadline = CFAbsoluteTimeGetCurrent() + 0.25;
        CFTimeInterval remaining;
        while (!_receivedReply && (remaining = deadline - CFAbsoluteTimeGetCurrent()) > 0) {
            if (CFRunLoopRunInMode(reportingMode, remaining, true) == kCFRunLoopRunFinished) break;
        }
    }
    _waitingForReply = NO;
    BOOL success = _receivedReply && _reply[2] != 0xff;
    if (!success) _requestFailed = YES;
    return success;
}

- (void)receiveReport:(const uint8_t *)report length:(CFIndex)length {
    if (report[0] != hidppReportID || report[1] != directDeviceIndex) return;
    if (_waitingForReply) {
        BOOL reply = report[2] == _requestedFeature && report[3] == _requestedFunction;
        BOOL error = report[2] == 0xff && report[3] == _requestedFeature && report[4] == _requestedFunction;
        if (reply || error) {
            memset(_reply, 0, sizeof(_reply));
            memcpy(_reply, report, (size_t)length);
            _receivedReply = YES;
            return;
        }
    }
    if (!_feature || report[2] != _feature || report[3] != 0 || length < 12) return;

    // The notification lists every currently pressed diverted control.
    uint8_t pressed = 0;
    for (NSUInteger offset = 4; offset < 12; offset += 2) {
        uint16_t control = (report[offset] << 8) | report[offset + 1];
        for (NSUInteger button = 0; button < 2; button++) {
            if (control == controlIDs[button]) pressed |= 1 << button;
        }
    }
    _reportedButtons = pressed;
    if (!_configuring) [self deliverReportedButtons];
}

- (void)observeNativeThumbButtons:(BOOL)down {
    if (!_capturing || _configuring) return;
    if (down) {
        _sawNativeThumbPress = YES;
    } else if (_sawNativeThumbPress) {
        // The device can reset temporary diversion on reconnect. Wait for the native click to finish.
        _sawNativeThumbPress = NO;
        _capturing = NO;
        _reportedButtons = 0;
        [self cancelPressedButtons];
        [LogitechLiftButtons scheduleRefresh];
    }
}

- (BOOL)discoverControls {
    if (![self requestFeature:0 function:0 argument:0x1b04 flags:0] || !_reply[4]) return NO;
    _feature = _reply[4];
    if (![self requestFeature:_feature function:0 argument:0 flags:0]) return NO;
    uint8_t count = _reply[4], supported = 0;
    for (uint8_t i = 0; i < count && supported != allThumbButtons; i++) {
        if (![self requestFeature:_feature function:1 argument:(uint16_t)i << 8 flags:0]) return NO;
        uint16_t control = (_reply[4] << 8) | _reply[5];
        for (NSUInteger button = 0; button < 2; button++) {
            if (control == controlIDs[button] && (_reply[8] & 0x20)) supported |= 1 << button;
        }
    }
    return supported == allThumbButtons;
}

- (BOOL)readReportingForButton:(NSUInteger)button {
    if (![self requestFeature:_feature function:2 argument:controlIDs[button] flags:0]) return NO;
    return ((_reply[4] << 8) | _reply[5]) == controlIDs[button];
}

- (BOOL)canCaptureButtons {
    for (NSUInteger button = 0; button < 2; button++) {
        if (![self readReportingForButton:button]) return NO;
        BOOL alreadyDiverted = (_reply[6] & 0x01) && !(_ownedButtons & (1 << button));
        // Leave buttons claimed or remapped by another driver alone.
        uint16_t mapping = (_reply[7] << 8) | _reply[8];
        if (alreadyDiverted || (_reply[6] & 0x14) || (mapping && mapping != controlIDs[button])) return NO;
    }
    return YES;
}

- (BOOL)setDiversion:(BOOL)divert forButton:(NSUInteger)button {
    // Bit 1 updates temporary diversion. Persistent diversion, raw motion and remapping are untouched.
    uint8_t flags = 0x02 | (divert ? 0x01 : 0);
    return [self requestFeature:_feature function:3 argument:controlIDs[button] flags:flags] &&
           [self readReportingForButton:button] && !!(_reply[6] & 0x01) == divert;
}

- (BOOL)captureButtons {
    if (![self canCaptureButtons]) return NO;
    [UNIXSignals handleTerminationWithDeviceCleanup];
    for (NSUInteger button = 0; button < 2; button++) {
        [self recordOwnedButtons:_ownedButtons | (1 << button)];
        if (![self setDiversion:YES forButton:button]) return NO;
    }
    DDLogInfo("Using HID++ for the Bluetooth Lift's thumb buttons");
    return YES;
}

- (void)restoreButtons {
    for (NSUInteger button = 0; button < 2; button++) {
        uint8_t bit = 1 << button;
        if (!(_ownedButtons & bit)) continue;
        if ([self setDiversion:NO forButton:button] || [self setDiversion:NO forButton:button]) {
            [self recordOwnedButtons:_ownedButtons & ~bit];
        } else {
            DDLogWarn("Could not restore normal reporting for Lift button %lu", (unsigned long)button + 4);
        }
    }
}

- (void)updateReporting:(BOOL)enabled {
    if (!enabled) {
        [_activation cancel];
        [self configureReporting:NO];
        return;
    }
    if (_capturing) return;

    __weak LiftConnection *owner = self;
    [_activation start:^LiftActivationResult{
        LiftConnection *connection = owner;
        // Detach removes the connection before its deferred cleanup runs.
        if (!connection || shuttingDown || !listenedButtons ||
            [connections objectForKey:connection->_device] != connection) return LiftActivationUnavailable;
        return [connection configureReporting:YES];
    }];
}

- (LiftActivationResult)configureReporting:(BOOL)enabled {
    _requestFailed = NO;
    if (!_transport) {
        _ownedButtons = [NSUserDefaults.standardUserDefaults integerForKey:_ownershipKey] & allThumbButtons;
        if (!enabled && !_ownedButtons) return LiftActivationReady;
        if (![self openTransport]) return LiftActivationRetry;
    }

    _configuring = YES;
    [self scheduleReportsInMode:reportingMode];
    BOOL ready = _feature || [self discoverControls];
    // On startup, restore any interrupted transfer even if the current remaps are disabled.
    _capturing = enabled && ready && [self captureButtons];
    // A valid reply indicating another owner or an unsupported control is final.
    // Decide before cleanup so a failed restore cannot turn a refusal into a retry.
    BOOL retry = _requestFailed;
    if (!_capturing) {
        if (enabled) DDLogWarn("Could not activate HID++ thumb buttons on the Bluetooth Lift");
        if (ready) [self restoreButtons];
        [self cancelPressedButtons];
    }
    _configuring = NO;

    if (!_ownedButtons || !ready) {
        [self closeTransport];
    } else {
        [self scheduleReportsInMode:kCFRunLoopDefaultMode];
        [self deliverReportedButtons];
    }
    if (!enabled || _capturing) return LiftActivationReady;
    return retry ? LiftActivationRetry : LiftActivationUnavailable;
}

static void postButton(NSUInteger button, BOOL down) {
    CGEventRef position = CGEventCreate(NULL);
    if (!position) return;
    CGEventRef event = CGEventCreateMouseEvent(NULL, down ? kCGEventOtherMouseDown : kCGEventOtherMouseUp,
                                              CGEventGetLocation(position), (CGMouseButton)(button - 1));
    CFRelease(position);
    if (!event) return;
    CGEventSetFlags(event, CGEventSourceFlagsState(kCGEventSourceStateCombinedSessionState));
    [MFEventTap postCGEvent:event];
    CFRelease(event);
}

- (void)deliverReportedButtons {
    uint8_t pressed = _reportedButtons & _ownedButtons;
    uint8_t changed = pressed ^ _pressedButtons;
    if (changed) DDLogDebug("Lift thumb-button state: %u", pressed);
    _pressedButtons = pressed;
    for (NSUInteger button = 0; button < 2; button++) {
        uint8_t bit = 1 << button;
        if (!(changed & bit)) continue;
        NSUInteger number = button + 4;
        BOOL down = pressed & bit;
        if (down) {
            BOOL capture = _capturing && (listenedButtons & kMFEventType_Button(number - 1));
            if (!capture || [Buttons handleInputWithDevice:_device button:@(number) downNotUp:YES event:NULL] == kMFEventPassThroughApproval) {
                _forwardedButtons |= bit;
                postButton(number, YES);
            }
        } else if (_forwardedButtons & bit) {
            _forwardedButtons &= ~bit;
            postButton(number, NO);
        } else {
            (void)[Buttons handleInputWithDevice:_device button:@(number) downNotUp:NO event:NULL];
        }
    }
}

- (void)cancelPressedButtons {
    for (NSUInteger button = 0; button < 2; button++) {
        uint8_t bit = 1 << button;
        if (!(_pressedButtons & bit)) continue;
        if (_forwardedButtons & bit) postButton(button + 4, NO);
        else [Buttons cancelInputWithDevice:_device button:@(button + 4)];
    }
    _pressedButtons = _forwardedButtons = 0;
}

- (void)disconnect {
    [_activation cancel];
    [self cancelPressedButtons];
    [self closeTransport];
}

@end

@implementation LogitechLiftButtons

+ (void)scheduleRefresh {
    if (refreshScheduled || shuttingDown || !connections.count) return;
    refreshScheduled = YES;
    mfrun(IOThread.runLoop, ^{
        refreshScheduled = NO;
        if (shuttingDown) return;
        for (LiftConnection *connection in connections.objectEnumerator) {
            [connection updateReporting:listenedButtons != 0];
        }
    });
}

+ (void)deviceDidAttach:(Device *)device {
    IOHIDDeviceRef hid = device.iohidDevice;
    NSNumber *vendor = (__bridge NSNumber *)IOHIDDeviceGetProperty(hid, CFSTR(kIOHIDVendorIDKey));
    NSNumber *product = (__bridge NSNumber *)IOHIDDeviceGetProperty(hid, CFSTR(kIOHIDProductIDKey));
    if (vendor.unsignedIntValue != liftVendorID || product.unsignedIntValue != liftProductID) return;
    NSString *transport = (__bridge NSString *)IOHIDDeviceGetProperty(hid, CFSTR(kIOHIDTransportKey));
    if (![transport hasPrefix:@"Bluetooth"]) return;

    LiftConnection *connection = [[LiftConnection alloc] initWithDevice:device];
    if (!connection) return;
    if (!connections) connections = [NSMapTable strongToStrongObjectsMapTable];
    [connections setObject:connection forKey:device];
    [self scheduleRefresh];
}

+ (void)deviceDidDetach:(Device *)device {
    LiftConnection *connection = [connections objectForKey:device];
    if (!connection) return;
    [connections removeObjectForKey:device];
    mfrun(IOThread.runLoop, ^{ [connection disconnect]; });
}

+ (void)listenToButtons:(MFEventType)buttons {
    MFEventType thumbButtons = buttons & (kMFEventType_Button(3) | kMFEventType_Button(4));
    BOOL enabledChanged = (listenedButtons != 0) != (thumbButtons != 0);
    listenedButtons = thumbButtons;
    if (enabledChanged) [self scheduleRefresh];
}

+ (void)restoreAll {
    shuttingDown = YES;
    for (LiftConnection *connection in connections.objectEnumerator) {
        [connection updateReporting:NO];
    }
}

@end
