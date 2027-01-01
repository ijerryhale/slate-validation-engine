//
//  WorkspaceWindowController.h
//  Slate
//
//  Created by Jerry Hale on 5/6/26.
//  Copyright (c) 2026 Jerry Hale. All rights reserved.
//
//  Proprietary and confidential.
//  This file is part of Slate and is not open source software.
//
//  No license is granted to copy, modify, distribute, sublicense, or use this
//  source code except under a written agreement with the copyright holder.
//  Unauthorized use, disclosure, reproduction, or distribution is prohibited.
//

enum	// popup tag choices
{
	cntrl_chap = 0,
    cntrl_trak = 1,
    cntrl_pdata = 2
};

@class PlayerView;
@class SplitViewController;
@class TrackViewController;
@class PackageViewController;
@class ChapterViewController;
@class TimelineState;
@class TimelineView;

extern NSString * const SlateWorkspaceReviewWorkDidChangeNotification;

@interface WorkspaceWindowController : NSWindowController <NSWindowDelegate, NSMenuItemValidation>
{
    BOOL                            _hasMovie,
                                    _subtitleVisible,
                                    _closedCaptionVisible,
                                    _timecodeOverlayVisible,
                                    _statusMessagePinned;

    double                          _movieFrameRate;
    float                           _playbackRateBeforeScrub;
    SMMovie                         *_movie;
    SMMovie                         *_autoloadedSidecarMovie;
    NSString                        *_packagePath;
    NSDictionary                    *_packageContext;
    NSUInteger                      _validationGeneration;
    BOOL                            _validationRunning;
    BOOL                            _validationRefreshPending;
    NSMutableArray                  *_validationCompletions;
    NSArray                         *_activeValidationCompletions;
    NSArray                         *_packageValidationFindings;
    NSUInteger                      _readinessRepliesInFlight;

    NSRect                          _frameForNonFullScreenMode;
    NSProgress                      *_snippetExportProgress;
    BOOL                            _workspaceClosed;

    // Timeline playback and scrubbing
    NSTimer                         *_playbackTimer,
                                    *_scrubSeekTimer;
    BOOL                            _hasPendingScrubSeek;
    TimelineState                   *_timelineState;
    NSMutableDictionary             *_modeSwitchContextByTag;

    NSInteger                       _currentTag;

    IBOutlet PlayerView             *_playerView;
    IBOutlet SplitViewController   *_splitViewController;
    PackageViewController          *_packageViewController;
    TrackViewController            *_trackViewController;
    ChapterViewController           *_chapterViewController;

    IBOutlet NSProgressIndicator    *_progressIndicator;
    IBOutlet NSButton               *_cancelSnippetExportButton;
    IBOutlet NSTextField            *_status;
    IBOutlet TimelineView           *_timelineView;
    IBOutlet NSSlider               *_volume;

    IBOutlet NSTextField            *_format;
    IBOutlet NSTextField            *_frameRate;
    IBOutlet NSTextField            *_currentSize;

    IBOutlet NSSegmentedControl     *_cropModeControl;
    IBOutlet NSTextField            *_rawCropLeft;
    IBOutlet NSTextField            *_rawCropTop;
    IBOutlet NSTextField            *_rawCropRght;
    IBOutlet NSTextField            *_rawCropBtm;
    IBOutlet NSTextField            *_cropWidth;
    IBOutlet NSTextField            *_cropHeight;
    NSTextField                     *_changedCropField;
    BOOL                            _cropUsesSourcePixels;

    IBOutlet NSColorWell            *_colorWell;
    IBOutlet NSButton               *_timecodeOverlayButton;
    IBOutlet NSMatrix               *_views;
}

@property double                            movieFrameRate;
@property (assign) SMMovie                  *movie;
@property BOOL                              hasMovie;
@property NSTimeInterval                    movieCurrentTime;

@property (assign) PlayerView               *playerView;
@property (nonatomic, readonly) TimelineView *timelineView;
@property (retain) TimelineState                *timelineState;


@property (assign) PackageViewController *packageViewController;
@property (assign) TrackViewController   *trackViewController;
@property (assign) ChapterViewController *chapterViewController;

-(NSSize)naturalSize;
-(NSString *)codec:(SMMedia *)trackMedia;

-(void)updateCurrentSize;
- (void)windowDidResize:(NSNotification *)notification;
- (IBAction)setBackgroundColor:(id)sender;

- (IBAction)toggleTimecodeOverlay:(id)sender;
- (IBAction)togglePlayPause:(id)sender;
- (void)noteFullScreenActivity;
- (void)beginTimelineScrubSession;
- (void)endTimelineScrubSession;
- (void)seekTimelineImmediatelyToTime:(NSTimeInterval)currentTime;
- (void)moviePlaybackDidFail:(SMMovie *)movie;

-(BOOL)subtitleVisible;
-(BOOL)closedCaptionVisible;
- (BOOL)timecodeOverlayVisible;
- (BOOL)movieHasTimecodeTrack;
- (IBAction)addReferenceTrack:(id)sender;
- (IBAction)reloadReferenceTrack:(id)sender;
- (IBAction)deleteTrack:(id)sender;

+ (void)installWorkspaceMenus;
- (void)endReviewSession;
- (BOOL)hasPendingReviewWork;
- (void)reviewWorkDidChange;
@property (nonatomic, readonly, getter=isWorkspaceClosed) BOOL workspaceClosed;
- (void)loadReviewMovie:(SMMovie *)movie;

@end
