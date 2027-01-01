//
//  TimelineViewportState.h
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

#import <Foundation/Foundation.h>

@interface TimelineViewportState : NSObject

@property (nonatomic, readonly) NSTimeInterval visibleStartTime;
@property (nonatomic, readonly) NSTimeInterval visibleDuration;
@property (nonatomic, readonly) double horizontalZoomValue;
@property (nonatomic, readonly, getter=isCatchPlayheadEnabled) BOOL catchPlayheadEnabled;

- (void)setMovieDuration:(NSTimeInterval)duration;
- (void)resetToFullDuration;
- (void)setVisibleStartTime:(NSTimeInterval)startTime duration:(NSTimeInterval)duration;

- (BOOL)canZoomHorizontally;
- (void)setHorizontalZoomValue:(double)value aroundTime:(NSTimeInterval)anchorTime;
- (BOOL)canPanHorizontally;
- (BOOL)panByTimeOffset:(NSTimeInterval)offset;

- (void)setCatchPlayheadEnabled:(BOOL)enabled playheadTime:(NSTimeInterval)playheadTime;
- (void)catchPlayheadAtTime:(NSTimeInterval)playheadTime;
- (void)revealPlayheadAtTime:(NSTimeInterval)playheadTime;

@end
