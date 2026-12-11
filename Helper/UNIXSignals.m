//
// --------------------------------------------------------------------------
// UNIXSignals.m
// Created for Mac Mouse Fix (https://github.com/noah-nuebling/mac-mouse-fix)
// Created by Noah Nuebling in 2024
// Licensed under Licensed under the MMF License (https://github.com/noah-nuebling/mac-mouse-fix/blob/master/License)
// --------------------------------------------------------------------------
//

#import "UNIXSignals.h"
#import "LogitechLiftButtons.h"
#import "Threads.h"
#import <signal.h>

@implementation UNIXSignals

+ (void)handleTerminationWithDeviceCleanup {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        // launchd stops the helper with SIGTERM and does not run the app delegate's termination callback.
        signal(SIGTERM, SIG_IGN);
        static dispatch_source_t signalSource;
        signalSource = dispatch_source_create(DISPATCH_SOURCE_TYPE_SIGNAL, SIGTERM, 0, dispatch_get_main_queue());
        dispatch_source_set_event_handler(signalSource, ^{
            mfrun(IOThread.runLoop, ^{
                [LogitechLiftButtons restoreAll];
                exit(EXIT_SUCCESS);
            });
        });
        dispatch_activate(signalSource);
    });
}

@end
