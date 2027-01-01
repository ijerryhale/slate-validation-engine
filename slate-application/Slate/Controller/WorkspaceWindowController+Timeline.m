//
//  WorkspaceWindowController+Timeline.m
//  Slate
//
//  Copyright (c) 2026 Jerry Hale. All rights reserved.

#import "WorkspaceWindowController+Timeline.h"
#import "WorkspaceWindowController+Status.h"

#import "PlayerView.h"
#import "TimelineState.h"
#import "TimelineViewportState.h"
#import "TimelineView.h"
#import "SMMovie.h"
#import "MediaSupport/SMMediaTimeSupport.h"

static BOOL TimelineVerboseRefreshLoggingEnabled(void)
{
    return NO;
}

static CMTime TimelineRegionTime(NSTimeInterval seconds)
{
    return CMTimeMakeWithSeconds(seconds, 600000000);
}

@interface WorkspaceWindowController (TimelinePrivate)
- (void)updateTimelineTimecodeReadoutString;
- (void)markTimelineRegionOut:(BOOL)outMark;
@end

@implementation WorkspaceWindowController (Timeline)

- (void)configureTimelineView
{
    if (_timelineView == nil) {
        SMTimelineLog(@"Timeline configureTimelineView skipped timelineView=nil");
        return;
    }

    NSRect frame = [_timelineView frame];
    SMTimelineLog(@"Timeline configureTimelineView currentFrame=%@ superviewFrame=%@",
          NSStringFromRect(frame),
          NSStringFromRect([[_timelineView superview] frame]));
    _timelineView.workspaceController = self;
    [_timelineView setTimelineState:_timelineState];
    NSView *container = _timelineView.superview;
    if (container.subviews.lastObject != _timelineView) {
        [container addSubview:_timelineView positioned:NSWindowAbove relativeTo:nil];
    }
    SMTimelineLog(@"Timeline configureTimelineView end timelineFrame=%@ timelineHidden=%d timelineSuperview=%@ timelineState=%@",
          NSStringFromRect([_timelineView frame]),
          [_timelineView isHidden],
          [_timelineView superview],
          _timelineState);
}

- (NSTimeInterval)effectivePlaybackDuration
{
    NSTimeInterval duration = 0.0;

    if (_movie != nil) {
        SMGetTimeInterval([_movie duration], &duration);

        AVPlayerItem *playerItem = [[_movie player] currentItem];
        if (playerItem == nil) {
            playerItem = [_movie playerItem];
        }

        if (playerItem != nil) {
            CMTime playerItemDuration = [playerItem duration];
            if (CMTIME_IS_NUMERIC(playerItemDuration) &&
                !CMTIME_IS_INDEFINITE(playerItemDuration) &&
                CMTIME_COMPARE_INLINE(playerItemDuration, >, kCMTimeZero)) {
                duration = MAX(duration, CMTimeGetSeconds(playerItemDuration));
            }
        }
    }

    return MAX(duration, 0.0);
}

- (void)refreshTimelineDurationFromPlaybackState
{
    if (!_hasMovie) {
        return;
    }

    SMTimelineLog(@"Timeline refreshDuration begin duration(before)=%.3f effectiveDuration=%.3f movie=%@ playerMovie=%@",
          [_timelineState duration],
          [self effectivePlaybackDuration],
          _movie,
          [_playerView movie]);
    [_timelineState setDuration:[self effectivePlaybackDuration]];
    [_timelineView syncFromTimelineState];
    [self updateTimelineReadouts];
    SMTimelineLog(@"Timeline refreshDuration end duration(after)=%.3f currentTime=%.3f timelineFrame=%@",
          [_timelineState duration],
          [_timelineState currentTime],
          NSStringFromRect([_timelineView frame]));
}

- (void)syncTimelinePresentationFromState
{
    [self updateTimelineTimecodeReadoutString];
    if (TimelineVerboseRefreshLoggingEnabled()) {
        SMTimelineLog(@"Timeline syncViews begin timelineView=%@ timelineHidden=%d timelineFrame=%@ duration=%.3f currentTime=%.3f selectionStart=%.3f selectionEnd=%.3f",
                      _timelineView,
              [_timelineView isHidden],
              NSStringFromRect([_timelineView frame]),
              [_timelineState duration],
              [_timelineState currentTime],
              [_timelineState selectionStart],
              [_timelineState selectionEnd]);
    }
    [_timelineView setUsableMovie:(_hasMovie && _movie != nil)];
    [_timelineView syncFromTimelineState];
    if (TimelineVerboseRefreshLoggingEnabled()) {
        SMTimelineLog(@"Timeline syncViews end timelineFrame=%@",
              NSStringFromRect([_timelineView frame]));
    }
}

- (void)updateTimelineReadouts
{
    if (_timelineView == nil) {
        return;
    }

    [self updateTimelineTimecodeReadoutString];

    BOOL hasUsableMovie = (_hasMovie && _movie != nil);
    if (TimelineVerboseRefreshLoggingEnabled()) {
        SMTimelineLog(@"Timeline updateReadouts begin hasUsableMovie=%d timelineFrame=%@ duration=%.3f currentTime=%.3f",
              hasUsableMovie,
              NSStringFromRect([_timelineView frame]),
              [_timelineState duration],
              [_timelineState currentTime]);
    }
    [_timelineView setUsableMovie:hasUsableMovie];
    if ([self isTimelineScrubbing]) {
        [_timelineView updatePlayheadReadoutPosition];
    } else {
        [_timelineView updateReadoutLabels];
    }
    if (TimelineVerboseRefreshLoggingEnabled()) {
        SMTimelineLog(@"Timeline updateReadouts end timelineFrame=%@",
              NSStringFromRect([_timelineView frame]));
    }
}

- (BOOL)isTimelineScrubbing
{
    return [_timelineState isScrubbing];
}

- (AVAssetTrack *)timelineRegionVideoTrack
{
    SMTrack *track = [[_movie tracksOfMediaType:SMMediaTypeVideo] firstObject];
    return [track assetTrack];
}

- (BOOL)canMarkTimelineRegion
{
    return _hasMovie && _timelineState.duration > 0.0
        && [self timelineRegionVideoTrack].canProvideSampleCursors;
}

- (void)markTimelineRegionOut:(BOOL)outMark
{
    if (![self canMarkTimelineRegion]) {
        return;
    }

    // Keep the playhead position, including its pending value while scrubbing.
    CMTime playhead = TimelineRegionTime(_timelineState.currentTime);
    if ([_timelineState setRegionMarkAtTime:playhead
                                    outMark:outMark
                                 videoTrack:[self timelineRegionVideoTrack]
                              movieDuration:CMTimeFromSMTime([_movie duration])]) {
        [self syncTimelinePresentationFromState];
        [self showStatusMessage:(outMark ? @"Region Out marked" : @"Region In marked") persist:NO];
    } else {
        NSBeep();
    }
}

- (IBAction)markRegionIn:(id)sender
{
    #pragma unused(sender)
    [self markTimelineRegionOut:NO];
}

- (IBAction)markRegionOut:(id)sender
{
    #pragma unused(sender)
    [self markTimelineRegionOut:YES];
}

- (IBAction)clearTimelineRegion:(id)sender
{
    #pragma unused(sender)
    [_timelineState clearRegion];
    [self syncTimelinePresentationFromState];
}

- (CMTime)resizeTimelineRegionToTime:(NSTimeInterval)time fixedBoundary:(CMTime)fixedBoundary
{
    if (!_hasMovie || _movie == nil) {
        return kCMTimeInvalid;
    }

    CMTime boundary = [_timelineState resizeRegionToTime:TimelineRegionTime(time)
                                           fixedBoundary:fixedBoundary
                                              videoTrack:[self timelineRegionVideoTrack]
                                           movieDuration:CMTimeFromSMTime([_movie duration])];
    if (CMTIME_IS_NUMERIC(boundary)) {
        [self syncTimelinePresentationFromState];
    }
    return boundary;
}

- (void)moveTimelineRegionToTime:(NSTimeInterval)time duration:(CMTime)duration
{
    if (_hasMovie && _movie != nil
        && [_timelineState moveRegionToTime:TimelineRegionTime(time)
                                    duration:duration
                                  videoTrack:[self timelineRegionVideoTrack]
                               movieDuration:CMTimeFromSMTime([_movie duration])]) {
        [self syncTimelinePresentationFromState];
    }
}

- (void)updateTimelineTimecodeReadoutString
{
    if (_timelineState == nil) {
        return;
    }

    NSString *timecodeString = nil;
    if (_hasMovie && [self movieHasTimecodeTrack]) {
        timecodeString = [_movie currentTimeCodeString];
    }

    [_timelineState setCurrentTimecodeString:timecodeString];
}

- (void)updateTimelineFromPlaybackTime:(NSTimeInterval)time rate:(float)rate
{
    [_timelineState setCurrentTime:time];
    TimelineViewportState *viewport = _timelineState.viewport;
    if (viewport.isCatchPlayheadEnabled && rate != 0.0f) {
        [viewport catchPlayheadAtTime:_timelineState.currentTime];
    }
    [self syncTimelinePresentationFromState];
}

@end
