#import "LiftActivation.h"

@implementation LiftActivation

- (void)start:(LiftAttempt)attempt {
    if (!_pendingRetry) [self runAttempt:attempt retry:0];
}

- (void)cancel {
    [_pendingRetry invalidate];
    _pendingRetry = nil;
}

- (void)runAttempt:(LiftAttempt)attempt retry:(NSUInteger)index {
    // macOS can announce the Lift before its HID++ channel answers after sleep.
    // Use the default mode so a retry cannot interrupt a synchronous HID++ reply.
    static const NSTimeInterval delays[] = {0.5, 1, 2, 4, 8};
    if (attempt() != LiftActivationRetry || index >= sizeof(delays) / sizeof(delays[0])) return;

    __weak LiftActivation *owner = self;
    _pendingRetry = [NSTimer scheduledTimerWithTimeInterval:delays[index] repeats:NO block:^(NSTimer *timer) {
        LiftActivation *activation = owner;
        if (activation.pendingRetry != timer) return;
        activation->_pendingRetry = nil;
        [activation runAttempt:attempt retry:index + 1];
    }];
}

@end
