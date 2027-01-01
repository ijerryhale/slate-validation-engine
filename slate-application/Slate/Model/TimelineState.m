//
//  TimelineState.m
//  Slate
//
//  Copyright (c) 2026 Jerry Hale. All rights reserved.

#import "TimelineState.h"

#import <AVFoundation/AVFoundation.h>
#import "TimelineViewportState.h"
#import "../Slate/Timeline/TimelineGeometry.h"

static NSTimeInterval TimelineClampTime(NSTimeInterval value, NSTimeInterval duration)
{
    NSTimeInterval clampedDuration = MAX(duration, 0.0);
    return MIN(MAX(value, 0.0), clampedDuration);
}

static double TimelineSafeFrameRate(double frameRate)
{
    if (!isfinite(frameRate) || frameRate <= 0.0) {
        return 0.0;
    }

    return frameRate;
}

static CMTime TimelineRegionBoundary(CMTime time, AVAssetTrack *videoTrack, CMTime duration, BOOL nearest)
{
    if (!CMTIME_IS_NUMERIC(time) || !CMTIME_IS_NUMERIC(duration)
        || CMTimeCompare(duration, kCMTimeZero) <= 0 || videoTrack == nil) {
        return kCMTimeInvalid;
    }

    if (CMTimeCompare(time, kCMTimeZero) <= 0) {
        return kCMTimeZero;
    }
    if (CMTimeCompare(time, duration) >= 0) {
        return duration;
    }

    AVAssetTrackSegment *segment = [videoTrack segmentForTrackTime:time];
    if (segment == nil || segment.isEmpty || !CMTimeRangeContainsTime(segment.timeMapping.target, time)) {
        return kCMTimeInvalid;
    }

    // Cursors use media time. Map through the edit in both directions.
    CMTimeMapping edit = segment.timeMapping;
    CMTime mediaTime = CMTimeMapTimeFromRangeToRange(time, edit.target, edit.source);
    if (!CMTIME_IS_NUMERIC(mediaTime)) {
        return kCMTimeInvalid;
    }
    AVSampleCursor *cursor = [videoTrack makeSampleCursorWithPresentationTimeStamp:mediaTime];
    if (cursor == nil || !CMTIME_IS_NUMERIC(cursor.presentationTimeStamp)) {
        return kCMTimeInvalid;
    }

    CMTime sample = CMTimeMapTimeFromRangeToRange(cursor.presentationTimeStamp, edit.source, edit.target);
    if (!CMTIME_IS_NUMERIC(sample)) {
        return kCMTimeInvalid;
    }

    // Mapping can round down at a boundary. Also use the next sample for
    // a drag when it is closer to the pointer than the preceding sample.
    if ([cursor stepInPresentationOrderByCount:1] == 1) {
        CMTime next = CMTimeMapTimeFromRangeToRange(cursor.presentationTimeStamp, edit.source, edit.target);
        if (CMTIME_IS_NUMERIC(next) && CMTimeCompare(next, CMTimeRangeGetEnd(edit.target)) <= 0) {
            NSTimeInterval threshold = nearest ? CMTimeGetSeconds(CMTimeSubtract(next, sample)) / 2.0 : 1e-9;
            if (CMTimeGetSeconds(CMTimeSubtract(next, time)) <= threshold) {
                sample = next;
            }
        }
    }
    return CMTimeMinimum(duration, CMTimeMaximum(kCMTimeZero, CMTimeMaximum(sample, edit.target.start)));
}

@implementation TimelineState

@synthesize scrubbing = _scrubbing;
@synthesize currentTimecodeString = _currentTimecodeString;
@synthesize viewport = _viewport;

- (void)dealloc
{
    [_currentTimecodeString release];
    [_viewport release];
    [super dealloc];
}

- (instancetype)init
{
    self = [super init];

    if (self) {
        _viewport = [[TimelineViewportState alloc] init];
        [self resetForDuration:0.0];
    }

    return self;
}

- (NSTimeInterval)currentTime
{
    return _currentTime;
}

- (void)setCurrentTime:(NSTimeInterval)currentTime
{
    _currentTime = TimelineClampTime(currentTime, _duration);
}

- (NSTimeInterval)duration
{
    return _duration;
}

- (void)setDuration:(NSTimeInterval)duration
{
    _duration = isfinite(duration) ? MAX(duration, 0.0) : 0.0;
    [_viewport setMovieDuration:_duration];
    _currentTime = TimelineClampTime(_currentTime, _duration);
    if (_duration == 0.0) {
        [self clearRegion];
    }
}

- (NSTimeInterval)selectionStart
{
    if (CMTIME_IS_NUMERIC(_regionIn)) {
        return CMTimeGetSeconds(_regionIn);
    }
    return CMTIME_IS_NUMERIC(_regionOut) ? CMTimeGetSeconds(_regionOut) : 0.0;
}

- (NSTimeInterval)selectionEnd
{
    return CMTIME_IS_NUMERIC(_regionOut) ? CMTimeGetSeconds(_regionOut) : self.selectionStart;
}

- (BOOL)hasRegionMarks
{
    return CMTIME_IS_NUMERIC(_regionIn) || CMTIME_IS_NUMERIC(_regionOut);
}

- (CMTimeRange)regionRange
{
    if (!CMTIME_IS_NUMERIC(_regionIn) || !CMTIME_IS_NUMERIC(_regionOut)
        || CMTimeCompare(_regionIn, _regionOut) >= 0) {
        return kCMTimeRangeInvalid;
    }
    return CMTimeRangeFromTimeToTime(_regionIn, _regionOut);
}

- (BOOL)setRegionMarkAtTime:(CMTime)time
                    outMark:(BOOL)outMark
                 videoTrack:(AVAssetTrack *)videoTrack
              movieDuration:(CMTime)movieDuration
{
    CMTime boundary = TimelineRegionBoundary(time, videoTrack, movieDuration, NO);
    if (!CMTIME_IS_NUMERIC(boundary)) {
        return NO;
    }

    if (outMark) {
        _regionOut = boundary;
        if (CMTIME_IS_NUMERIC(_regionIn) && CMTimeCompare(_regionIn, boundary) > 0) {
            _regionIn = kCMTimeInvalid;
        }
    } else {
        _regionIn = boundary;
        if (CMTIME_IS_NUMERIC(_regionOut) && CMTimeCompare(_regionOut, boundary) < 0) {
            _regionOut = kCMTimeInvalid;
        }
    }
    return YES;
}

- (CMTime)resizeRegionToTime:(CMTime)time
               fixedBoundary:(CMTime)fixedBoundary
                  videoTrack:(AVAssetTrack *)videoTrack
               movieDuration:(CMTime)movieDuration
{
    CMTime boundary = TimelineRegionBoundary(time, videoTrack, movieDuration, YES);
    if (!self.hasRegionMarks || !CMTIME_IS_NUMERIC(boundary) || !CMTIME_IS_NUMERIC(fixedBoundary)
        || CMTimeCompare(fixedBoundary, kCMTimeZero) < 0 || CMTimeCompare(fixedBoundary, movieDuration) > 0) {
        return kCMTimeInvalid;
    }

    _regionIn = CMTimeMinimum(boundary, fixedBoundary);
    _regionOut = CMTimeMaximum(boundary, fixedBoundary);
    return boundary;
}

- (BOOL)moveRegionToTime:(CMTime)time
               duration:(CMTime)duration
             videoTrack:(AVAssetTrack *)videoTrack
          movieDuration:(CMTime)movieDuration
{
    if (!self.hasRegionMarks || !CMTIME_IS_NUMERIC(time) || !CMTIME_IS_NUMERIC(duration)
        || !CMTIME_IS_NUMERIC(movieDuration) || CMTimeCompare(duration, kCMTimeZero) <= 0
        || CMTimeCompare(duration, movieDuration) > 0 || videoTrack == nil) {
        return NO;
    }

    // Snap the leading edge while preserving the exact length of the region.
    // At the right limit, pin the trailing edge to the movie's end.
    CMTime latestStart = CMTimeSubtract(movieDuration, duration);
    if (CMTimeCompare(time, latestStart) >= 0) {
        _regionIn = latestStart;
        _regionOut = movieDuration;
        return YES;
    }

    CMTime start = TimelineRegionBoundary(time, videoTrack, movieDuration, YES);
    if (!CMTIME_IS_NUMERIC(start)) {
        return NO;
    }
    _regionIn = CMTimeMinimum(start, latestStart);
    _regionOut = CMTimeAdd(_regionIn, duration);
    return YES;
}

- (void)clearRegion
{
    _regionIn = kCMTimeInvalid;
    _regionOut = kCMTimeInvalid;
}

- (double)frameRate
{
    return _frameRate;
}

- (void)setFrameRate:(double)frameRate
{
    _frameRate = TimelineSafeFrameRate(frameRate);
}

- (void)resetForDuration:(NSTimeInterval)duration
{
    self.duration = duration;
    [_viewport resetToFullDuration];
    self.currentTime = 0.0;
    [self clearRegion];
    self.currentTimecodeString = nil;
    self.frameRate = 0.0;
    self.scrubbing = NO;
}

@end

static const NSTimeInterval TimelineMinimumZoomDuration = 1.0;

@implementation TimelineViewportState
{
    NSTimeInterval _movieDuration;
}

@synthesize visibleStartTime = _visibleStartTime;
@synthesize visibleDuration = _visibleDuration;
@synthesize catchPlayheadEnabled = _catchPlayheadEnabled;

- (void)setMovieDuration:(NSTimeInterval)duration
{
    BOOL showingFullDuration = ![self canPanHorizontally];
    _movieDuration = isfinite(duration) ? MAX(duration, 0.0) : 0.0;
    [self setVisibleStartTime:_visibleStartTime duration:(showingFullDuration ? _movieDuration : _visibleDuration)];
}

- (void)resetToFullDuration
{
    [self setVisibleStartTime:0.0 duration:_movieDuration];
}

- (void)setVisibleStartTime:(NSTimeInterval)visibleStartTime duration:(NSTimeInterval)visibleDuration
{
    TimelineClampViewport(_movieDuration, &visibleStartTime, &visibleDuration);
    _visibleStartTime = visibleStartTime;
    _visibleDuration = visibleDuration;
}

- (BOOL)canZoomHorizontally
{
    return _movieDuration > TimelineMinimumZoomDuration;
}

- (double)horizontalZoomValue
{
    if (![self canZoomHorizontally]) {
        return 0.0;
    }

    NSTimeInterval visibleDuration = MAX(_visibleDuration, TimelineMinimumZoomDuration);
    return log(_movieDuration / visibleDuration) / log(_movieDuration / TimelineMinimumZoomDuration);
}

- (void)setHorizontalZoomValue:(double)horizontalZoomValue aroundTime:(NSTimeInterval)anchorTime
{
    if (![self canZoomHorizontally] || !isfinite(horizontalZoomValue)) {
        return;
    }

    double zoom = MIN(MAX(horizontalZoomValue, 0.0), 1.0);
    NSTimeInterval visibleDuration = TimelineMinimumZoomDuration * pow(_movieDuration / TimelineMinimumZoomDuration, 1.0 - zoom);
    NSTimeInterval playheadOffset = anchorTime - _visibleStartTime;
    NSTimeInterval visibleEndTime = TimelineViewportEndTime(_movieDuration, _visibleStartTime, _visibleDuration);
    double anchorFraction = 0.5;
    if (playheadOffset >= 0.0 && anchorTime <= visibleEndTime) {
        anchorFraction = MIN(playheadOffset / _visibleDuration, 1.0);
    }

    NSTimeInterval visibleStartTime = anchorTime - (anchorFraction * visibleDuration);
    [self setVisibleStartTime:visibleStartTime duration:visibleDuration];
}

- (BOOL)canPanHorizontally
{
    return _visibleDuration < _movieDuration;
}

- (BOOL)panByTimeOffset:(NSTimeInterval)offset
{
    if (![self canPanHorizontally] || !isfinite(offset)) {
        return NO;
    }

    NSTimeInterval start = _visibleStartTime;
    [self setVisibleStartTime:start + offset duration:_visibleDuration];
    return _visibleStartTime != start;
}

- (void)setCatchPlayheadEnabled:(BOOL)enabled playheadTime:(NSTimeInterval)playheadTime
{
    _catchPlayheadEnabled = enabled;
    [self catchPlayheadAtTime:playheadTime];
}

- (void)catchPlayheadAtTime:(NSTimeInterval)playheadTime
{
    if (_catchPlayheadEnabled) {
        [self revealPlayheadAtTime:playheadTime];
    }
}

- (void)revealPlayheadAtTime:(NSTimeInterval)playheadTime
{
    if (![self canPanHorizontally]) {
        return;
    }

    NSTimeInterval end = TimelineViewportEndTime(_movieDuration, _visibleStartTime, _visibleDuration);
    if (playheadTime < _visibleStartTime || playheadTime > end) {
        [self setVisibleStartTime:playheadTime - (_visibleDuration / 2.0) duration:_visibleDuration];
    }
}

@end
