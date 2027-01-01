//
//  PlayerView.h
//  Slate
//
//  Created by Jerry Hale on 3/20/26.
//  Copyright (c) 2026 Jerry Hale. All rights reserved.
//
//  Proprietary and confidential.
//  This file is part of Slate and is not open source software.
//
//  No license is granted to copy, modify, distribute, sublicense, or use this
//  source code except under a written agreement with the copyright holder.
//  Unauthorized use, disclosure, reproduction, or distribution is prohibited.
//

#import <AVKit/AVKit.h>
#import <QuartzCore/QuartzCore.h>
#import "MediaSupport/SMCropGeometry.h"

@class SMCropOverlayView;
@class SMSubtitleOverlayHostView;

@class WorkspaceWindowController;

@interface PlayerView : AVPlayerView
{
    NSCursor            *_cursEastWest,
                        *_cursNorthEastSouthWest,
                        *_cursNorthSouth,
                        *_cursNorthWestSouthEast;
    NSTrackingArea      *_trackingArea;

    SMMovie             *_movie;
    AVPlayerItem        *_observedPlayerItem;
    NSColor             *_playerBackgroundColor;
    float               _shuttleRate;

    NSTimer             *_shuttleTimer;

    NSTextField         *_timecodeLabel;
    NSTextField         *_messageLabel;
    SMSubtitleOverlayHostView *_subtitleOverlayView;
    SMCropOverlayView   *_cropOverlayView;
	
    IBOutlet NSButton   *_playButton;
    
    // View coordinates for crop drags.
    NSPoint             _dragReferencePoint;

    CGRect              _cropDragInitialRect;
    CGRect              _normalizedCropRect;
}

@property (nonatomic, assign) WorkspaceWindowController *workspaceController;
@property (nonatomic) CGRect   cropRect;
@property (retain) SMMovie      *movie;
@property (readonly) CAShapeLayer *cropLayer;

-(void)createCropRect;
-(void)deleteCropRect;

-(SMCropMargins)sourceCropMarginsFromOverlay;
-(CGRect)sourceCropRectFromOverlay;
-(CGSize)minimumSourceCropSize;
-(NSRect)movieBounds;
-(void)setPlayerLayerBackgroundColor:(NSColor *)color;
-(void)refreshSubtitleOverlay;
- (void)showMessage:(NSString *)message;
- (void)clearMessage;
- (void)stopMovie;
- (BOOL)handleTrackpadScroll:(NSEvent *)event;

-(IBAction)setVolume:(id)sender;
-(IBAction)togglePlayPause:(id)sender;
-(IBAction)stepForward:(id)sender;
-(IBAction)stepBackward:(id)sender;
-(IBAction)fastForward:(id)sender;
-(IBAction)fastBackward:(id)sender;

@end
