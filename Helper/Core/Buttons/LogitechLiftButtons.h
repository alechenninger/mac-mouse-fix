#import <Foundation/Foundation.h>
#import "MFEventTap.h"

@class Device;

@interface LogitechLiftButtons : NSObject

+ (void)deviceDidAttach:(Device *)device;
+ (void)deviceDidDetach:(Device *)device;
+ (void)listenToButtons:(MFEventType)buttons;
+ (void)restoreAll;

@end
