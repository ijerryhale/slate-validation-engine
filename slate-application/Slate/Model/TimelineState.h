//
//  TimelineState.h
//  Slate
//
//  Created by Jerry Hale on 3/25/26.
//  Copyright (c) 2026 Jerry Hale. All rights reserved.
//
//  Proprietary and confidential.
//  This file is part of Slate and is not open source software.
//
//  No license is granted to copy, modify, distribute, sublicense, or use this
//  source code except under a written agreement with the copyright holder.
//  Unauthorized use, disclosure, reproduction, or distribution is prohibited.
//

#import <Foundation/Foundation.h>
#import <CoreMedia/CoreMedia.h>

@class AVAssetTrack;
@class TimelineViewportState;

@interface TimelineState : NSObject
{
    NSTimeInterval  _currentTime;
    NSTimeInterval  _duration;
    NSString        *_currentTimecodeString;
    double          _frameRate;
    BOOL            _scrubbing;

    TimelineViewportState *_viewport;

    CMTime _regionIn;
    CMTime _regionOut;
}

@property NSTimeInterval currentTime;
@property NSTimeInterval duration;
@property (nonatomic, copy) NSString *currentTimecodeString;
@property double frameRate;
@property (getter=isScrubbing) BOOL scrubbing;

@property (nonatomic, readonly) TimelineViewportState *viewport;

@property (nonatomic, readonly) NSTimeInterval selectionStart;
@property (nonatomic, readonly) NSTimeInterval selectionEnd;
@property (nonatomic, readonly) BOOL hasRegionMarks;
// The half-open source movie range, or kCMTimeRangeInvalid until both marks define a region.
@property (nonatomic, readonly) CMTimeRange regionRange;

- (BOOL)setRegionMarkAtTime:(CMTime)time
                    outMark:(BOOL)outMark
                 videoTrack:(AVAssetTrack *)videoTrack
              movieDuration:(CMTime)movieDuration;
- (CMTime)resizeRegionToTime:(CMTime)time
               fixedBoundary:(CMTime)fixedBoundary
                  videoTrack:(AVAssetTrack *)videoTrack
               movieDuration:(CMTime)movieDuration;
- (BOOL)moveRegionToTime:(CMTime)time
               duration:(CMTime)duration
             videoTrack:(AVAssetTrack *)videoTrack
          movieDuration:(CMTime)movieDuration;
- (void)clearRegion;
- (void)resetForDuration:(NSTimeInterval)duration;

@end
