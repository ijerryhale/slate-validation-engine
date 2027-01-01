//
//  TimelineController.m
//  Slate
//
//  Copyright (c) 2026 Jerry Hale. All rights reserved.

#import "TimelineController.h"

enum
{
    TimelineControllerDragModeNone = 0,
    TimelineControllerDragModePlayhead,
    TimelineControllerDragModeRulerSeek
};

static NSString *TimelineControllerDragModeName(NSInteger dragMode)
{
    switch (dragMode) {
        case TimelineControllerDragModePlayhead:
            return @"playhead";
        case TimelineControllerDragModeRulerSeek:
            return @"ruler-seek";
        default:
            return @"none";
    }
}

static NSTimeInterval TimelineRegionPointerTime(CGFloat x, TimelineLayoutSnapshot layout)
{
    CGFloat width = NSWidth(layout.rulerBandRect);
    if (width <= 0.0) {
        return layout.visibleStartTime;
    }
    return layout.visibleStartTime
        + ((x - NSMinX(layout.rulerBandRect)) / width) * layout.visibleDuration;
}

@interface TimelineController ()
{
    NSInteger _dragMode;
    BOOL _scrubSessionActive;
    NSPoint _mouseDownPoint;
    CGFloat _playheadGrabOffsetX;
    TimelineRegionPart _activeRegionPart;
    CMTime _regionFixedBoundary;
    CMTime _regionDragDuration;
    NSTimeInterval _regionGrabOffset;
}
@end

@implementation TimelineController

@synthesize delegate = _delegate;
@synthesize activeRegionPart = _activeRegionPart;

- (NSInteger)dragModeForPoint:(NSPoint)point layout:(TimelineLayoutSnapshot)layout
{
    if (NSPointInRect(point, TimelinePlayheadVisualRect(layout))
        || NSPointInRect(point, TimelinePlayheadHitRect(layout))) {
        return TimelineControllerDragModePlayhead;
    }

    if (NSPointInRect(point, layout.rulerBandRect)) {
        return TimelineControllerDragModeRulerSeek;
    }

    return TimelineControllerDragModeNone;
}

- (BOOL)isPlayheadDragging
{
    return _dragMode == TimelineControllerDragModePlayhead;
}

- (BOOL)isPointInInteractiveRegion:(NSPoint)point bounds:(NSRect)bounds layout:(TimelineLayoutSnapshot)layout
{
    return NSPointInRect(point, bounds)
        || NSPointInRect(point, TimelinePlayheadHitRect(layout));
}

- (void)handleMouseDownAtPoint:(NSPoint)point layout:(TimelineLayoutSnapshot)layout hasTimelineState:(BOOL)hasTimelineState
{
    if (!hasTimelineState) {
        return;
    }

    _dragMode = TimelineControllerDragModeNone;
    _scrubSessionActive = NO;
    _mouseDownPoint = point;
    _activeRegionPart = TimelineRegionPartAtPoint(point, layout);
    if (_activeRegionPart != TimelineRegionPartNone) {
        CMTimeRange range = [_delegate timelineControllerRegionRange:self];
        if (!CMTIMERANGE_IS_VALID(range)) {
            _activeRegionPart = TimelineRegionPartNone;
            return;
        }
        CMTime end = CMTimeRangeGetEnd(range);
        _regionFixedBoundary = (_activeRegionPart == TimelineRegionPartLeftEdge) ? end : range.start;
        _regionDragDuration = range.duration;
        CMTime grabbedTime = (_activeRegionPart == TimelineRegionPartRightEdge) ? end : range.start;
        _regionGrabOffset = TimelineRegionPointerTime(point.x, layout) - CMTimeGetSeconds(grabbedTime);
        return;
    }

    _dragMode = [self dragModeForPoint:point layout:layout];

    SMTimelineLog(@"Timeline mouseDown point=%@ dragMode=%@ playheadHit=%@ rulerBand=%@",
                  NSStringFromPoint(point),
                  TimelineControllerDragModeName(_dragMode),
                  NSStringFromRect(TimelinePlayheadHitRect(layout)),
                  NSStringFromRect(layout.rulerBandRect));
    SMTimelineLog(@"Timeline state mouseDown dragMode=%@ scrubActive=%d", TimelineControllerDragModeName(_dragMode), _scrubSessionActive);

    if (_dragMode == TimelineControllerDragModePlayhead) {
        _playheadGrabOffsetX = point.x - TimelinePlayheadCenterX(layout);
        if (_delegate != nil) {
            [_delegate timelineControllerBeginScrubSession:self];
        }
        _scrubSessionActive = YES;
        SMTimelineLog(@"Timeline state beginScrubFromPlayhead dragMode=%@ scrubActive=%d", TimelineControllerDragModeName(_dragMode), _scrubSessionActive);
        if (_delegate != nil) {
            NSTimeInterval grabbedPointTime = TimelineTimeForXPosition(point.x - _playheadGrabOffsetX, layout);
            [_delegate timelineControllerUpdatePlayheadToTime:self time:grabbedPointTime];
        }
    } else if (_dragMode == TimelineControllerDragModeRulerSeek) {
        if (_delegate != nil) {
            NSTimeInterval pointTime = TimelineTimeForXPosition(point.x, layout);
            [_delegate timelineControllerSeekImmediatelyToTime:self time:pointTime];
            [_delegate timelineControllerSyncFromState:self];
        }
    }
}

- (void)handleMouseDraggedAtPoint:(NSPoint)point layout:(TimelineLayoutSnapshot)layout hasTimelineState:(BOOL)hasTimelineState
{
    if (!hasTimelineState) {
        return;
    }

    if (_activeRegionPart != TimelineRegionPartNone) {
        NSTimeInterval time = TimelineRegionPointerTime(point.x, layout) - _regionGrabOffset;
        if (_activeRegionPart == TimelineRegionPartBody) {
            [_delegate timelineController:self moveRegionToTime:time duration:_regionDragDuration];
        } else {
            CMTime boundary = [_delegate timelineController:self resizeRegionToTime:time fixedBoundary:_regionFixedBoundary];
            if (CMTIME_IS_NUMERIC(boundary)) {
                int comparison = CMTimeCompare(boundary, _regionFixedBoundary);
                if (comparison != 0) {
                    _activeRegionPart = (comparison < 0) ? TimelineRegionPartLeftEdge : TimelineRegionPartRightEdge;
                }
            }
        }
        return;
    }

    SMTimelineLog(@"Timeline mouseDragged point=%@ dragMode=%@ scrubActive=%d",
                  NSStringFromPoint(point),
                  TimelineControllerDragModeName(_dragMode),
                  _scrubSessionActive);

    switch (_dragMode) {
        case TimelineControllerDragModePlayhead:
            if (_delegate != nil) {
                NSTimeInterval grabbedPointTime = TimelineTimeForXPosition(point.x - _playheadGrabOffsetX, layout);
                [_delegate timelineControllerUpdatePlayheadToTime:self time:grabbedPointTime];
            }
            break;
        case TimelineControllerDragModeRulerSeek:
            if (!_scrubSessionActive) {
                const CGFloat rulerSeekDragThreshold = 4.0;
                CGFloat deltaX = point.x - _mouseDownPoint.x;
                CGFloat deltaY = point.y - _mouseDownPoint.y;
                CGFloat dragDistance = hypot(deltaX, deltaY);
                if (dragDistance < rulerSeekDragThreshold) {
                    break;
                }
                if (_delegate != nil) {
                    [_delegate timelineControllerBeginScrubSession:self];
                }
                _scrubSessionActive = YES;
                SMTimelineLog(@"Timeline state promoteRulerSeekToScrub dragDistance=%.3f dragMode=%@ scrubActive=%d",
                              dragDistance,
                              TimelineControllerDragModeName(_dragMode),
                              _scrubSessionActive);
            }
            if (_delegate != nil) {
                NSTimeInterval pointTime = TimelineTimeForXPosition(point.x, layout);
                [_delegate timelineControllerUpdatePlayheadToTime:self time:pointTime];
            }
            break;
        default:
            break;
    }
}

- (void)handleMouseUp
{
    SMTimelineLog(@"Timeline handleMouseUp dragMode=%@ scrubActive=%d",
                  TimelineControllerDragModeName(_dragMode),
                  _scrubSessionActive);
    if (_scrubSessionActive && _delegate != nil) {
        [_delegate timelineControllerEndScrubSession:self];
    }

    _scrubSessionActive = NO;
    _dragMode = TimelineControllerDragModeNone;
    _activeRegionPart = TimelineRegionPartNone;
    SMTimelineLog(@"Timeline state resetAfterMouseUp dragMode=%@ scrubActive=%d",
                  TimelineControllerDragModeName(_dragMode),
                  _scrubSessionActive);
    if (_delegate != nil) {
        [_delegate timelineControllerSyncFromState:self];
    }
}

@end
