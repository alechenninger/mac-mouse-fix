#import <Foundation/Foundation.h>

typedef NS_ENUM(NSUInteger, LiftActivationResult) {
    LiftActivationReady,
    LiftActivationRetry,
    LiftActivationUnavailable,
};

typedef LiftActivationResult (^LiftAttempt)(void);

/// One Bluetooth Lift's setup attempts, confined to the helper's I/O run loop.
@interface LiftActivation : NSObject
@property (nonatomic, readonly) NSTimer *pendingRetry;

- (void)start:(LiftAttempt)attempt;
- (void)cancel;
@end
