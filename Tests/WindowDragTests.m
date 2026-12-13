// Run from the project root with
// xcrun clang -fobjc-arc -IShared -framework Foundation Tests/WindowDragTests.m -o /tmp/window-drag-tests && /tmp/window-drag-tests
#import "../Helper/Core/Drag/Output/ThreeFingerSwipe/WindowDrag.h"
#include <assert.h>
#include <stdio.h>

static void verticalDragsUseThePhysicalDirection(void) {
    assert(MFWindowDragShortcut(YES, kMFAxisVertical, -8) == kMFSHMissionControl);
    assert(MFWindowDragShortcut(YES, kMFAxisVertical,  8) == kMFSHAppExpose);
}

static void horizontalDragsKeepSwitchingSpaces(void) {
    // A sideways drag can have some vertical movement, too.
    assert(MFWindowDragShortcut(YES, kMFAxisHorizontal, -3) == kMFSHNone);
    assert(MFWindowDragShortcut(YES, kMFAxisHorizontal,  3) == kMFSHNone);
}

static void disabledOptionKeepsTrackpadGestures(void) {
    assert(MFWindowDragShortcut(NO, kMFAxisVertical, -8) == kMFSHNone);
    assert(MFWindowDragShortcut(NO, kMFAxisVertical,  8) == kMFSHNone);
}

int main(void) {
    verticalDragsUseThePhysicalDirection();
    horizontalDragsKeepSwitchingSpaces();
    disabledOptionKeepsTrackpadGestures();
    puts("3 window drag tests passed");
}
