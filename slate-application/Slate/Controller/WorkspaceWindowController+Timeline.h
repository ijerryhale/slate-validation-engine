//
//  WorkspaceWindowController+Timeline.h
//  Slate
//
//  Created by Jerry Hale on 3/27/26.
//  Copyright (c) 2026 Jerry Hale. All rights reserved.
//
//  Proprietary and confidential.
//  This file is part of Slate and is not open source software.
//
//  No license is granted to copy, modify, distribute, sublicense, or use this
//  source code except under a written agreement with the copyright holder.
//  Unauthorized use, disclosure, reproduction, or distribution is prohibited.
//

#import "WorkspaceWindowController.h"

@interface WorkspaceWindowController (Timeline)

- (void)configureTimelineView;
- (NSTimeInterval)effectivePlaybackDuration;
- (void)refreshTimelineDurationFromPlaybackState;
- (void)syncTimelinePresentationFromState;
- (void)updateTimelineReadouts;
- (void)updateTimelineFromPlaybackTime:(NSTimeInterval)time rate:(float)rate;
- (BOOL)isTimelineScrubbing;
- (BOOL)canMarkTimelineRegion;
- (IBAction)markRegionIn:(id)sender;
- (IBAction)markRegionOut:(id)sender;
- (IBAction)clearTimelineRegion:(id)sender;
- (CMTime)resizeTimelineRegionToTime:(NSTimeInterval)time fixedBoundary:(CMTime)fixedBoundary;
- (void)moveTimelineRegionToTime:(NSTimeInterval)time duration:(CMTime)duration;

@end
