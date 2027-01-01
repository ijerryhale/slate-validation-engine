//
//  TimelineGeometry.h
//  Slate
//
//  Created by Jerry Hale on 4/24/26.
//  Copyright (c) 2026 Jerry Hale. All rights reserved.
//
//  Proprietary and confidential.
//  This file is part of Slate and is not open source software.
//
//  No license is granted to copy, modify, distribute, sublicense, or use this
//  source code except under a written agreement with the copyright holder.
//  Unauthorized use, disclosure, reproduction, or distribution is prohibited.
//

#import <Cocoa/Cocoa.h>

typedef struct TimelineLayoutSnapshot {
    NSRect rulerBandRect;
    NSRect regionBandRect;
    NSTimeInterval duration;
    NSTimeInterval visibleStartTime;
    NSTimeInterval visibleDuration;
    NSTimeInterval currentTime;
    NSTimeInterval selectionStart;
    NSTimeInterval selectionEnd;
    double frameRate;
} TimelineLayoutSnapshot;

typedef NS_ENUM(NSInteger, TimelineRegionPart) {
    TimelineRegionPartNone,
    TimelineRegionPartLeftEdge,
    TimelineRegionPartBody,
    TimelineRegionPartRightEdge,
};

// Frame-clock readout for a timeline without an embedded timecode track.
NSString *TimelineFrameClockReadoutString(NSTimeInterval timeInterval, double frameRate);

NSRect TimelineRulerTickRect(NSRect rulerBandRect);
NSRect TimelineRulerLabelSafeRect(NSRect rulerBandRect);
NSUInteger TimelineRulerMaximumMajorTickCount(void);
NSUInteger TimelineRulerAdaptiveMajorTickCount(TimelineLayoutSnapshot layout);
NSUInteger TimelineRulerAdaptiveMinorTickCount(TimelineLayoutSnapshot layout, NSUInteger majorTickCount);
NSTimeInterval TimelineRulerMajorTickTime(TimelineLayoutSnapshot layout, NSUInteger tickIndex, NSUInteger majorTickCount);

void TimelineClampViewport(NSTimeInterval duration,
                           NSTimeInterval *visibleStartTime,
                           NSTimeInterval *visibleDuration);
NSTimeInterval TimelineViewportEndTime(NSTimeInterval duration,
                                      NSTimeInterval visibleStartTime,
                                      NSTimeInterval visibleDuration);
TimelineLayoutSnapshot TimelineMakeLayoutSnapshot(NSRect bounds,
                                                  NSTimeInterval duration,
                                                  NSTimeInterval visibleStartTime,
                                                  NSTimeInterval visibleDuration,
                                                  NSTimeInterval currentTime,
                                                  double frameRate,
                                                  NSTimeInterval selectionStart,
                                                  NSTimeInterval selectionEnd,
                                                  CGFloat sideReadoutWidth,
                                                  CGFloat contentTopInset);

CGFloat TimelineXPositionForTime(NSTimeInterval time, TimelineLayoutSnapshot layout);
NSTimeInterval TimelineTimeForXPosition(CGFloat xPosition, TimelineLayoutSnapshot layout);
CGFloat TimelinePlayheadCenterX(TimelineLayoutSnapshot layout);
BOOL TimelinePlayheadIsInViewport(TimelineLayoutSnapshot layout);

NSRect TimelinePlayheadCapRect(TimelineLayoutSnapshot layout);
NSRect TimelinePlayheadStemRect(TimelineLayoutSnapshot layout);
NSRect TimelinePlayheadVisualRect(TimelineLayoutSnapshot layout);
NSRect TimelinePlayheadHitRect(TimelineLayoutSnapshot layout);
NSRect TimelineRegionRectForLayout(TimelineLayoutSnapshot layout);
TimelineRegionPart TimelineRegionPartAtPoint(NSPoint point, TimelineLayoutSnapshot layout);

void TimelineAssertLayoutIntegrity(TimelineLayoutSnapshot layout);
