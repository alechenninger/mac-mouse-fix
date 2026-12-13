// Run from the project root with
// xcrun clang -fobjc-arc -framework Foundation Tests/LiftActivationTests.m Helper/Core/Buttons/LiftActivation.m -o /tmp/lift-tests && /tmp/lift-tests
#import "../Helper/Core/Buttons/LiftActivation.h"
#include <assert.h>
#include <stdio.h>

// Fire the real run-loop timers manually, without waiting or opening a device.
static void reconnectBeforeBluetoothIsReady(void) {
    LiftActivation *activation = [LiftActivation new];
    __block NSUInteger attempts = 0;
    LiftAttempt configure = ^LiftActivationResult{
        return ++attempts < 3 ? LiftActivationRetry : LiftActivationReady;
    };
    [activation start:configure];
    assert(attempts == 1 && activation.pendingRetry.valid);
    NSTimer *first = activation.pendingRetry;
    [activation start:configure];
    assert(activation.pendingRetry == first && attempts == 1);
    [first fire];
    assert(attempts == 2 && activation.pendingRetry.valid);
    [activation.pendingRetry fire];
    assert(attempts == 3 && !activation.pendingRetry);
}

static void detachOrDisableCancelsRecovery(void) {
    LiftActivation *activation = [LiftActivation new];
    __block NSUInteger attempts = 0;
    [activation start:^LiftActivationResult{
        attempts++;
        return LiftActivationRetry;
    }];
    NSTimer *stale = activation.pendingRetry;
    [activation cancel];
    [stale fire];
    assert(attempts == 1 && !activation.pendingRetry && !stale.valid);
    [activation start:^LiftActivationResult{
        attempts++;
        return LiftActivationReady;
    }];
    assert(attempts == 2 && !activation.pendingRetry);
}

static void stopWhenAnotherDriverOwnsTheButtons(void) {
    LiftActivation *activation = [LiftActivation new];
    __block NSUInteger attempts = 0;
    [activation start:^LiftActivationResult{
        return ++attempts == 1 ? LiftActivationRetry : LiftActivationUnavailable;
    }];
    [activation.pendingRetry fire];
    assert(attempts == 2 && !activation.pendingRetry);
}

static void retriesAreBoundedPerConnection(void) {
    LiftActivation *activation = [LiftActivation new];
    __block NSUInteger attempts = 0;
    LiftAttempt unavailable = ^LiftActivationResult{
        attempts++;
        return LiftActivationRetry;
    };
    for (NSUInteger cycle = 1; cycle <= 2; cycle++) {
        [activation start:unavailable];
        for (NSUInteger i = 0; i < 5; i++) {
            assert(activation.pendingRetry.valid);
            [activation.pendingRetry fire];
        }
        assert(attempts == cycle * 6 && !activation.pendingRetry);
    }
}

int main(void) {
    @autoreleasepool {
        reconnectBeforeBluetoothIsReady();
        detachOrDisableCancelsRecovery();
        stopWhenAnotherDriverOwnsTheButtons();
        retriesAreBoundedPerConnection();
        puts("4 Lift activation tests passed");
    }
}
