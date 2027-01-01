//
//  TrackpadGestureTracker.m
//  Slate
//
//  Copyright (c) 2026 Jerry Hale. All rights reserved.

#import "TrackpadGestureTracker.h"
#import <math.h>

SMTrackpadGestureUpdate SMTrackpadGestureTrackerUpdate(SMTrackpadGestureTracker *tracker,
                                                     NSEvent *event,
                                                     BOOL enabled)
{
    NSEventPhase phase = event.phase;
    NSEventPhase momentum = event.momentumPhase;
    if (!enabled || phase == NSEventPhaseMayBegin) {
        tracker->state = SMTrackpadGestureIdle;
        return SMTrackpadGestureIgnored;
    }
    if (phase == NSEventPhaseBegan) {
        tracker->state = SMTrackpadGesturePending;
    }
    if (tracker->state == SMTrackpadGestureIdle) {
        return SMTrackpadGestureIgnored;
    }
    if (phase == NSEventPhaseCancelled || momentum == NSEventPhaseCancelled) {
        BOOL wasActive = tracker->state == SMTrackpadGestureActive;
        tracker->state = SMTrackpadGestureIdle;
        return wasActive ? SMTrackpadGestureCancelled : SMTrackpadGestureIgnored;
    }

    if (tracker->state == SMTrackpadGesturePending) {
        if (phase == NSEventPhaseEnded || momentum != NSEventPhaseNone) {
            tracker->state = SMTrackpadGestureIdle;
            return SMTrackpadGestureIgnored;
        }
        CGFloat deltaX = event.scrollingDeltaX;
        CGFloat deltaY = event.scrollingDeltaY;
        if (deltaX == 0.0 && deltaY == 0.0) {
            return SMTrackpadGestureIgnored;
        }
        if (fabs(deltaX) <= fabs(deltaY)) {
            tracker->state = SMTrackpadGestureIdle;
            return SMTrackpadGestureIgnored;
        }
        return SMTrackpadGestureStart;
    }

    return SMTrackpadGestureScroll;
}
