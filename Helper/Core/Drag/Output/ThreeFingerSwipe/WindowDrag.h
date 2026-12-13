#pragma once

#import "Constants.h"

/// Choose the shortcut once when the drag crosses its activation threshold.
/// kMFSHNone keeps the continuous three-finger swipe.
static inline MFSymbolicHotkey MFWindowDragShortcut(BOOL enabled, MFAxis axis, double offsetY) {
    if (!enabled || axis != kMFAxisVertical) return kMFSHNone;

    // Core Graphics reports negative Y for physical upward movement. Use the
    // accumulated offset before ModifiedDrag inverts deltas for scroll direction.
    return offsetY < 0 ? kMFSHMissionControl : kMFSHAppExpose;
}
