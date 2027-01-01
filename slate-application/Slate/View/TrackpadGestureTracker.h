//
//  TrackpadGestureTracker.h
//  Slate
//
//  Copyright (c) 2026 Jerry Hale. All rights reserved.
//
//  Proprietary and confidential.
//  This file is part of Slate and is not open source software.
//
//  No license is granted to copy, modify, distribute, sublicense, or use this
//  source code except under a written agreement with the copyright holder.
//  Unauthorized use, disclosure, reproduction, or distribution is prohibited.
//

#import <AppKit/AppKit.h>

typedef NS_ENUM(NSUInteger, SMTrackpadGestureState) {
    SMTrackpadGestureIdle,
    SMTrackpadGesturePending,
    SMTrackpadGestureActive
};

typedef struct {
    SMTrackpadGestureState state;
} SMTrackpadGestureTracker;

typedef NS_ENUM(NSUInteger, SMTrackpadGestureUpdate) {
    SMTrackpadGestureIgnored,
    SMTrackpadGestureStart,
    SMTrackpadGestureScroll,
    SMTrackpadGestureCancelled
};

// The window routes only precise scroll events with a gesture or momentum phase.
// A start leaves the tracker pending until that view sets its state to active or idle.
SMTrackpadGestureUpdate SMTrackpadGestureTrackerUpdate(SMTrackpadGestureTracker *tracker,
                                                     NSEvent *event,
                                                     BOOL enabled);
