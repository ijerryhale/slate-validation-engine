//
//  WorkspaceWindowController.m
//  Slate
//
//  Created by Jerry Hale on 3/20/26
//  Copyright (c) 2026 Jerry Hale. All rights reserved.

#import <Carbon/Carbon.h>
#import <math.h>

#import "Movie/SMMovie.h"
#import "AppController.h"
#import "SlateReviewDocument.h"

#import "DictionaryKeys.h"

#import "TimelineState.h"

#import "TimelineView.h"
#import "Runtime/SlateRuntimeBridge.h"

#import "ChapterViewController.h"
#import "TrackViewController.h"
#import "PackageViewController.h"
#import "PlayerView.h"
#import "SplitViewController.h"
#import "Window.h"

#import "WorkspaceWindowController+Private.h"

static NSString * const SMTimecodeOverlayDefaultsKey = @"SMTimecodeOverlayEnabled";
static const NSTimeInterval SMFullScreenControlsIdleDelay = 15.0;

static NSColor *StoredPlayerBackgroundColor(NSUserDefaults *defaults)
{
    id value = [defaults objectForKey:LAYER_BACK_COLOR];
    if (![value isKindOfClass:[NSDictionary class]]) return [NSColor darkGrayColor];

    NSData *colorData = [(NSDictionary *)value objectForKey:LAYER_BACK_COLOR];
    if (![colorData isKindOfClass:[NSData class]]) return  [NSColor darkGrayColor];

    id color = [NSKeyedUnarchiver unarchiveObjectWithData:colorData];
    if (![color isKindOfClass:[NSColor class]]) return  [NSColor darkGrayColor];

    return (NSColor *)color;
}

static void StorePlayerBackgroundColor(NSUserDefaults *defaults, NSColor *color)
{
    NSColor *storedColor = color ?:  [NSColor darkGrayColor];
    NSMutableDictionary *colorDict = [NSMutableDictionary dictionary];
    NSData *colorData = [NSKeyedArchiver archivedDataWithRootObject:storedColor];
    [colorDict setObject:colorData forKey:LAYER_BACK_COLOR];
    [defaults setObject:colorDict forKey:LAYER_BACK_COLOR];
}

static void LoadPlaybackStateForMovie(SMMovie *movie, void (^completion)(BOOL unsupported))
{
    NSURL *url = [movie URL];
    if (url == nil) {
        completion(YES);
        return;
    }

    AVURLAsset *asset = [AVURLAsset URLAssetWithURL:url options:nil];
    [asset loadValuesAsynchronouslyForKeys:[NSArray arrayWithObjects:@"playable", @"hasProtectedContent", nil]
                         completionHandler:^{
                             NSError *playableError = nil;
                             NSError *protectedError = nil;
                             AVKeyValueStatus playableStatus = [asset statusOfValueForKey:@"playable" error:&playableError];
                             AVKeyValueStatus protectedStatus = [asset statusOfValueForKey:@"hasProtectedContent" error:&protectedError];
                             BOOL unsupported = (playableStatus != AVKeyValueStatusLoaded
                                                 || protectedStatus != AVKeyValueStatusLoaded
                                                 || asset.hasProtectedContent
                                                 || !asset.playable);
                             #pragma unused(playableError, protectedError)
                             dispatch_async(dispatch_get_main_queue(), ^{
                                 completion(unsupported);
                             });
                         }];
}

#pragma mark - WorkspaceWindowController
NSString * const SlateWorkspaceReviewWorkDidChangeNotification = @"SlateWorkspaceReviewWorkDidChange";

void SlateScheduleReviewWorkOnMainRunLoop(dispatch_block_t block)
{
    // AppKit waits for NSTerminateLater in a modal run loop.
    CFRunLoopRef runLoop = CFRunLoopGetMain();
    NSArray *modes = @[NSDefaultRunLoopMode, NSModalPanelRunLoopMode];
    CFRunLoopPerformBlock(runLoop, (CFArrayRef)modes, block);
    CFRunLoopWakeUp(runLoop);
}

@implementation WorkspaceWindowController
{
    BOOL _trackingFullScreenActivity;
    BOOL _acceptedMouseMovedEventsBeforeFullScreen;
    NSTimeInterval _lastFullScreenActivity;
    NSUndoManager *_reviewUndoManager;
}

@synthesize movie = _movie;
@synthesize movieFrameRate = _movieFrameRate;
@synthesize hasMovie = _hasMovie;
@dynamic movieCurrentTime;

@synthesize playerView = _playerView;
@synthesize timelineView = _timelineView;

@synthesize timelineState = _timelineState;


@synthesize packageViewController = _packageViewController;
@synthesize chapterViewController = _chapterViewController;
@synthesize trackViewController = _trackViewController;

static NSString *TimelinePointerString(id object)
{
    return [NSString stringWithFormat:@"%@:%p", NSStringFromClass([object class]), object];
}

static NSString *SMTransportFormatValue(NSString *format)
{
    if (![format isKindOfClass:[NSString class]]) {
        return @"Unknown format";
    }

    NSString *trimmedFormat = [format stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if ([trimmedFormat length] == 0) {
        return @"Unknown format";
    }

    return trimmedFormat;
}

static NSString *SMTransportFrameRateValue(double frameRate)
{
    if (!isfinite(frameRate) || frameRate <= 0.0) {
        return @"--.--- fps";
    }

    return [NSString stringWithFormat:@"%.3f fps", frameRate];
}

static NSString *SMTransportSizeValue(CGSize size)
{
    if (!isfinite(size.width) || !isfinite(size.height) || size.width <= 0.0 || size.height <= 0.0) {
        return @"-- x -- px";
    }

    return [NSString stringWithFormat:@"%.0f x %.0f px", size.width, size.height];
}

-(void)clearPlayerViewFirstResponderIfNeeded
{
    id firstResponder = [self.window firstResponder];

    if (![firstResponder isKindOfClass:[NSView class]])
        return;

    NSView *firstResponderView = (NSView *)firstResponder;
    if (firstResponderView == _playerView || [firstResponderView isDescendantOf:_playerView])
        [self.window makeFirstResponder:nil];
}

- (IBAction)togglePlayPause:(id)sender
{
    SMTimelineLog(@"Timeline playback appTogglePlayPause sender=%@ playerView=%@ movie=%@ hasMovie=%d currentTime=%.3f",
          sender,
          _playerView,
          _movie,
          _hasMovie,
          _timelineState.currentTime);
    [_playerView togglePlayPause:sender];
}

- (IBAction)toggleTimecodeOverlay:(id)sender
{
    #pragma unused(sender)
    if (![self movieHasTimecodeTrack]) {
        _timecodeOverlayVisible = [self timecodeOverlayPreferenceEnabled];
        [self updateTimecodeOverlayButtonState];
        [_playerView refreshSubtitleOverlay];
        return;
    }

    _timecodeOverlayVisible = !_timecodeOverlayVisible;
    [self setTimecodeOverlayPreferenceEnabled:_timecodeOverlayVisible];
    [self updateTimecodeOverlayButtonState];
    [_playerView refreshSubtitleOverlay];
}

-(BOOL)subtitleVisible
{
    return _subtitleVisible;
}

-(BOOL)closedCaptionVisible
{
    return _closedCaptionVisible;
}

- (BOOL)timecodeOverlayVisible
{
    return _timecodeOverlayVisible;
}

- (BOOL)movieHasTimecodeTrack
{
    return (_movie != nil && [[_movie tracksOfMediaType:SMMediaTypeTimeCode] count] > 0);
}

- (void)updateTimecodeOverlayButtonState
{
    if (_timecodeOverlayButton == nil) {
        return;
    }

    BOOL hasTimecodeTrack = _hasMovie && [self movieHasTimecodeTrack];
    BOOL timecodeVisible = (hasTimecodeTrack && _timecodeOverlayVisible);
    [_timecodeOverlayButton setEnabled:hasTimecodeTrack];
    [_timecodeOverlayButton setState:(timecodeVisible ? NSOnState : NSOffState)];

    [_timecodeOverlayButton setToolTip:(hasTimecodeTrack
                                        ? (timecodeVisible ? @"Hide timecode overlay" : @"Show timecode overlay")
                                        : @"No timecode track available in the loaded movie.")];
}

- (BOOL)timecodeOverlayPreferenceEnabled
{
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    if ([defaults objectForKey:SMTimecodeOverlayDefaultsKey] == nil) {
        [defaults setBool:YES forKey:SMTimecodeOverlayDefaultsKey];
    }

    return [defaults boolForKey:SMTimecodeOverlayDefaultsKey];
}

- (void)setTimecodeOverlayPreferenceEnabled:(BOOL)enabled
{
    [[NSUserDefaults standardUserDefaults] setBool:enabled forKey:SMTimecodeOverlayDefaultsKey];
}

-(NSSize)naturalSize { return ([[_movie attributeForKey:SMMovieNaturalSizeAttribute] sizeValue]); }
-(NSString *)codec:(SMMedia *)trackMedia
{
    NSString    *codec = nil;
    OSType cType = [trackMedia sampleFormatAtIndex:0];

    switch (cType)
    {
//        case kH264CodecType:
//            codec = MP42VideoFormatH264;
//        break;
//        case kMPEG4VisualCodecType:
//            codec = MP42VideoFormatMPEG4Visual;
//        break;
//        case kSorensonCodecType:
//            codec = MP42VideoFormatSorenson;
//        break;
//        case kSorenson3CodecType:
//            codec = MP42VideoFormatSorenson3;
//        break;
        case 'ap4h':
            codec = MP42VideoFormatProRes_4444;
            break;
        case 'apch':
            codec = MP42VideoFormatProRes_422HQ;
            break;
        case 'apcn':
            codec = MP42VideoFormatProRes_422SD;
            break;
        case 'apcs':
            codec = MP42VideoFormatProRes_422LT;
            break;
        case 'apco':
            codec = MP42VideoFormatProRes_422PR;
            break;
    }

    return  (codec);
}

#pragma mark - Playback Position and Seeking

- (NSTimeInterval)movieCurrentTime
{
    return _timelineState.currentTime;
}

- (void)setMovieCurrentTime:(NSTimeInterval)currentTime
{
    if (!_hasMovie || _movie == nil) {
        return;
    }

    NSTimeInterval previousTime = _timelineState.currentTime;
    _timelineState.currentTime = currentTime;
    if (_timelineState.currentTime == previousTime) {
        return;
    }

    if (![self isTimelineScrubbing]) {
        [_movie setCurrentTime:SMMakeTimeWithTimeInterval(_timelineState.currentTime)];
        [_playerView refreshSubtitleOverlay];
    } else if (_scrubSeekTimer == nil) {
        [self seekDuringTimelineScrub];
    } else {
        _hasPendingScrubSeek = YES;
    }
    [self updateTimelineReadouts];
}

- (void)beginTimelineScrubSession
{
    if ([self isTimelineScrubbing] || !_hasMovie || _movie == nil) {
        return;
    }

    _timelineState.scrubbing = YES;
    _playbackRateBeforeScrub = [_movie rate];
    if (_playbackRateBeforeScrub != 0.0f) {
        [_movie stop];
    }
}

- (void)endTimelineScrubSession
{
    if (![self isTimelineScrubbing]) {
        return;
    }

    _timelineState.scrubbing = NO;
    [_scrubSeekTimer invalidate];
    [_scrubSeekTimer release];
    _scrubSeekTimer = nil;
    _hasPendingScrubSeek = NO;
    [_movie setCurrentTime:SMMakeTimeWithTimeInterval(_timelineState.currentTime)];
    if (_playbackRateBeforeScrub != 0.0f) {
        [_movie setRate:_playbackRateBeforeScrub];
    }
    _playbackRateBeforeScrub = 0.0f;
    [_playerView refreshSubtitleOverlay];
    [self updateTimelineReadouts];
}

- (void)seekDuringTimelineScrub
{
    _hasPendingScrubSeek = NO;
    [_movie setCurrentTime:SMMakeTimeWithTimeInterval(_timelineState.currentTime)
                  tolerance:SMMakeTimeWithTimeInterval(0.1)];
    [_playerView refreshSubtitleOverlay];
    _scrubSeekTimer = [[NSTimer scheduledTimerWithTimeInterval:(1.0 / 15.0)
                                                       target:self
                                                     selector:@selector(flushPendingTimelineSeek:)
                                                     userInfo:nil
                                                      repeats:NO] retain];
}

- (void)flushPendingTimelineSeek:(NSTimer *)timer
{
    if (timer != _scrubSeekTimer) {
        return;
    }

    [_scrubSeekTimer release];
    _scrubSeekTimer = nil;
    if ([self isTimelineScrubbing] && _hasPendingScrubSeek) {
        [self seekDuringTimelineScrub];
    }
}

- (void)seekTimelineImmediatelyToTime:(NSTimeInterval)currentTime
{
    if (!_hasMovie || _movie == nil) {
        return;
    }

    _timelineState.currentTime = currentTime;
    _hasPendingScrubSeek = NO;
    [_movie setCurrentTime:SMMakeTimeWithTimeInterval(_timelineState.currentTime)];
    [_playerView refreshSubtitleOverlay];
    [self syncTimelinePresentationFromState];
}

- (void)updatePlaybackPosition:(NSTimer *)timer
{
    #pragma unused(timer)
    [self updateFullScreenControlsForPlayback];
    if (self.isTimelineScrubbing) {
        return;
    }

    NSTimeInterval currentTime = 0.0;
    SMGetTimeInterval([_movie currentTime], &currentTime);
    [self updateTimelineFromPlaybackTime:currentTime rate:[_movie rate]];
    [_playerView refreshSubtitleOverlay];
}

#pragma mark - Movie Loading

- (void)prepareLoadedMovieForPlayback
{
    SMTimelineLog(@"Timeline prepareLoadedMovieForPlayback begin movie=%@ playerView=%@ timelineFrame=%@ timelineHidden=%d windowVisible=%d duration(before)=%.3f currentTime(before)=%.3f",
          TimelinePointerString(_movie),
          TimelinePointerString(_playerView),
          NSStringFromRect([_timelineView frame]),
          [_timelineView isHidden],
          [self.window isVisible],
          [_timelineState duration],
          [_timelineState currentTime]);
    if (SMMovieLoadStateComplete == [[_movie attributeForKey:SMMovieLoadStateAttribute] longValue]) {
        if ([_playerView movie] != nil) {
            [self clearPlayerViewFirstResponderIfNeeded];
            SMTimelineLog(@"Timeline prepareLoadedMovieForPlayback clearing preexisting playerView=%@ appMovie=%@", _playerView, _movie);
            [_playerView setMovie:nil];
        }

        _movieFrameRate = 0.0;
        SMTrack *videoTrack = [[_movie tracksOfMediaType:SMMediaTypeVideo] firstObject];
        SMMedia *trackMedia = [videoTrack media];
        NSString *formatSummary = nil;
        if (videoTrack != nil) {
            formatSummary = [videoTrack attributeForKey:SMTrackFormatSummaryAttribute];
            if ([formatSummary length] == 0) {
                formatSummary = [self codec:trackMedia];
            }
            if ([trackMedia hasCharacteristic:SMMediaCharacteristicHasVideoFrameRate]) {
                _movieFrameRate = [[trackMedia attributeForKey:SMMediaSampleCountAttribute] doubleValue];
            }
        }

        [_trackViewController refreshTrackData];
        [self syncSidecarVisibilityState];
        [_trackViewController.tracks selectRowIndexes:[NSIndexSet indexSetWithIndex:0] byExtendingSelection:NO];

        SMTimelineLog(@"Timeline prepareLoadedMovieForPlayback attaching playerView appMovie=%@ playerView=%@", _movie, _playerView);
        [_playerView setMovie:_movie];
        SMTimelineLog(@"Timeline prepareLoadedMovieForPlayback attached playerView appMovie=%@ playerView=%@", _movie, _playerView);
        if (_packageContext != nil) {
            [self refreshPackageAdaptersFromCurrentContext];
        }
        [_timelineState resetForDuration:[self effectivePlaybackDuration]];
        [_timelineState setFrameRate:_movieFrameRate];
        [self syncTimelinePresentationFromState];

        [self startPlaybackTimerIfNeeded];

        [self updateTimecodeOverlayButtonState];
        [self synchronizeWindowTitleWithDocumentName];

        [_format setStringValue:SMTransportFormatValue(formatSummary)];
        [_frameRate setStringValue:SMTransportFrameRateValue(_movieFrameRate)];
        [_currentSize setStringValue:SMTransportSizeValue(NSRectToCGRect(_playerView.movieBounds).size)];
        // Push volume without installing an observer that would outlive the player item.
        [_volume setFloatValue:[_movie volume]];

        [self autoloadReferenceSidecarsIfNeeded];
        [self refreshValidationViewAdapters];
        SMMovie *loadedMovie = [_movie retain];
        LoadPlaybackStateForMovie(loadedMovie, ^(BOOL unsupported) {
            if (unsupported) {
                [self moviePlaybackDidFail:loadedMovie];
            }
            [loadedMovie release];
        });
    }
    SMTimelineLog(@"Timeline prepareLoadedMovieForPlayback end movie=%@ playerView=%@ timelineFrame=%@ timelineHidden=%d duration(after)=%.3f currentTime(after)=%.3f",
          TimelinePointerString(_movie),
          TimelinePointerString(_playerView),
          NSStringFromRect([_timelineView frame]),
          [_timelineView isHidden],
          [_timelineState duration],
          [_timelineState currentTime]);
}

- (void)moviePlaybackDidFail:(SMMovie *)movie
{
    if (movie == nil || _workspaceClosed || !_hasMovie || _movie != movie || _playerView.movie != movie) {
        return;
    }

    [self showFullScreenControls];
    [self stopPlaybackTimers];
    [self clearPlayerViewFirstResponderIfNeeded];
    [_playerView stopMovie];
    [_playerView setMovie:nil];
    [_playerView showMessage:@"The movie format is not supported for playback."];
    _movieFrameRate = 0.0;
    [_timelineState resetForDuration:0.0];
    [self setHasMovie:NO];
    [_trackViewController refreshInspectorGainControls];
    [self syncTimelinePresentationFromState];
    [self updateTimecodeOverlayButtonState];
    [_format setStringValue:@"Unsupported for playback"];
    [_frameRate setStringValue:SMTransportFrameRateValue(0.0)];
    [_currentSize setStringValue:SMTransportSizeValue(CGSizeZero)];
    [self refreshBottomPaneStatusGuidance];
    [self refreshValidationViewAdapters];
}

- (IBAction)addReferenceTrack:(id)sender
{
    #pragma unused(sender)
    if (_movie == nil) {
        return;
    }

    [self ensureTrackViewControllerLoaded];
    NSOpenPanel *openPanel = [NSOpenPanel openPanel];

    [openPanel setCanChooseFiles:YES];
    [openPanel setCanChooseDirectories:NO];
    [openPanel setAllowsOtherFileTypes:NO];
    [openPanel setAllowedFileTypes:[NSArray arrayWithObjects:@"scc", @"itt", @"srt", @"ttml", @"dfxp", @"mov", @"wav", @"aif", @"aiff", @"m4a", @"mp3", @"caf", nil]];
    [openPanel setAllowsMultipleSelection:YES];
    [openPanel beginSheetModalForWindow:self.window completionHandler:^(NSInteger result)
    {
        if (result != NSOKButton)
            return;

        [_trackViewController createReferenceTrack:openPanel.URLs];
    }];
}

- (BOOL)canReloadReferenceTrack
{
    return _movie != nil && _currentTag == cntrl_trak && [_trackViewController canReloadSelectedReferenceTrack];
}

- (IBAction)reloadReferenceTrack:(id)sender
{
    #pragma unused(sender)
    if ([self canReloadReferenceTrack]) {
        [_trackViewController reloadSelectedReferenceTrack];
    }
}

- (IBAction)deleteTrack:(id)sender
{
    [self ensureTrackViewControllerLoaded];
    [_trackViewController deleteSelectedTrack:sender];
    [self refreshValidationViewAdapters];
}

-(IBAction)setBackgroundColor:(id)sender
{
    NSColorWell *cw = (NSColorWell *)sender;

    [_playerView setPlayerLayerBackgroundColor:[cw color]];
    if (_chapterViewController != nil) {
        [_chapterViewController syncQuadrantBackgroundToPlayerView];
    }

    NSUserDefaults *prefs = [NSUserDefaults standardUserDefaults];
    StorePlayerBackgroundColor(prefs, [cw color]);
}

-(void)updateCurrentSize
{
    CGSize movieSize = _playerView.movie != nil ? _playerView.movieBounds.size : CGSizeZero;
    NSString *size = SMTransportSizeValue(movieSize);
    if (![_currentSize.stringValue isEqualToString:size]) {
        [_currentSize setStringValue:size];
    }
}

#pragma mark - Workspace window

- (instancetype)init
{
    return [super initWithWindowNibName:@"WorkspaceWindow"];
}

- (void)installReviewOpenButton
{
    NSButton *button = [NSButton buttonWithTitle:@"Open…" target:self action:@selector(openReviewInput:)];
    button.controlSize = NSControlSizeSmall;
    button.keyEquivalent = @"o";
    button.keyEquivalentModifierMask = NSEventModifierFlagCommand;
    button.toolTip = @"Open… (⌘O)";
    NSSize size = button.fittingSize;
    button.frame = NSMakeRect(8.0, 0.0, size.width, size.height);
    button.autoresizingMask = NSViewMinYMargin | NSViewMaxYMargin;

    NSView *view = [[[NSView alloc] initWithFrame:NSMakeRect(0, 0, size.width + 16.0, size.height)] autorelease];
    [view addSubview:button];
    NSTitlebarAccessoryViewController *accessory = [[NSTitlebarAccessoryViewController alloc] init];
    accessory.view = view;
    accessory.layoutAttribute = NSLayoutAttributeRight;
    [self.window addTitlebarAccessoryViewController:accessory];
    [accessory release];
}

- (IBAction)openReviewInput:(id)sender
{
    if (_workspaceClosed || self.window.attachedSheet != nil) {
        return;
    }

    NSOpenPanel *panel = [NSOpenPanel openPanel];
    panel.allowedFileTypes = [SlateReviewDocument.movieInputExtensions arrayByAddingObjectsFromArray:
                              SlateReviewDocument.packageInputExtensions];
    panel.treatsFilePackagesAsDirectories = NO;
    panel.allowsMultipleSelection = NO;
    [panel beginSheetModalForWindow:self.window completionHandler:^(NSModalResponse response) {
        if (response == NSModalResponseOK && panel.URL != nil) {
            [(AppController *)NSApp.delegate openInputAtURL:panel.URL inWorkspace:self];
        }
    }];
}

- (void)windowDidLoad
{
    [super windowDidLoad];
    [self installReviewOpenButton];
    _playerView.workspaceController = self;
    SMTimelineLog(@"Timeline workspace windowDidLoad begin timelineView=%@ playerView=%@ window=%@ timelineFrame=%@ timelineSuperview=%@",
          TimelinePointerString(_timelineView),
          TimelinePointerString(_playerView),
          TimelinePointerString(self.window),
          NSStringFromRect([_timelineView frame]),
          TimelinePointerString([_timelineView superview]));
    _hasPendingScrubSeek = NO;
    _playbackRateBeforeScrub = 0.0f;
    _movieFrameRate = 0.0;
    _subtitleVisible = NO;
    _closedCaptionVisible = NO;
    _timecodeOverlayVisible = [self timecodeOverlayPreferenceEnabled];
    _timelineState = [[TimelineState alloc] init];
    [_timecodeOverlayButton setAccessibilityLabel:@"Timecode overlay"];
    [self updateTimecodeOverlayButtonState];

    [_splitViewController attachToWindow:self.window];
    NSView *playerPaneView = _splitViewController.playerPaneView;
    NSView *workspacePaneView = _splitViewController.workspacePaneView;
    [self configureTimelineView];
    [_format setStringValue:@"No movie loaded"];
    [_frameRate setStringValue:SMTransportFrameRateValue(0.0)];
    [_currentSize setStringValue:SMTransportSizeValue(CGSizeZero)];
    [self configureCropModeControl];

    [self clearPlayerViewFirstResponderIfNeeded];

    NSUserDefaults *prefs = [NSUserDefaults standardUserDefaults];
    NSColor *c = StoredPlayerBackgroundColor(prefs);
    StorePlayerBackgroundColor(prefs, c);

    [_colorWell setColor:c];
    [_playerView setPlayerLayerBackgroundColor:c];

    [playerPaneView setWantsLayer:YES];
    playerPaneView.layer.backgroundColor = [[NSColor quinaryLabelColor] CGColor];
    [workspacePaneView setWantsLayer:YES];
    workspacePaneView.layer.backgroundColor = [[NSColor quinaryLabelColor] CGColor];

    _currentTag = -1;
    _modeSwitchContextByTag = [[NSMutableDictionary alloc] init];

    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(refreshCropValues:)
                                                 name:REFRESH_CROP_VALUES object:_playerView];

    [self selectBottomPane:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(playerPaneFrameDidChange:)
                                                 name:NSViewFrameDidChangeNotification
                                               object:playerPaneView];
    [workspacePaneView setPostsFrameChangedNotifications:YES];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(workspacePaneFrameDidChange:)
                                                 name:NSViewFrameDidChangeNotification
                                               object:workspacePaneView];
    SMTimelineLog(@"Timeline workspace windowDidLoad end timelineView=%@ playerView=%@ windowVisible=%d timelineFrame=%@ timelineHidden=%d btmViewFrame=%@",
          TimelinePointerString(_timelineView),
          TimelinePointerString(_playerView),
          [self.window isVisible],
          NSStringFromRect([_timelineView frame]),
          [_timelineView isHidden],
          NSStringFromRect([workspacePaneView frame]));
}

+ (void)installWorkspaceMenus
{
    [self createTrackMenuIfNeeded];
    [self createValidationMenuIfNeeded];
}

- (BOOL)isWorkspaceClosed
{
    return _workspaceClosed;
}

- (void)stopPlaybackTimers
{
    [_playbackTimer invalidate];
    [_playbackTimer release];
    _playbackTimer = nil;
    [_scrubSeekTimer invalidate];
    [_scrubSeekTimer release];
    _scrubSeekTimer = nil;
    _hasPendingScrubSeek = NO;
    _playbackRateBeforeScrub = 0.0f;
    _timelineState.scrubbing = NO;
}

- (void)startPlaybackTimerIfNeeded
{
    if (_playbackTimer == nil) {
        _playbackTimer = [[NSTimer scheduledTimerWithTimeInterval:(1.0 / 30.0)
                                                          target:self
                                                        selector:@selector(updatePlaybackPosition:)
                                                        userInfo:nil repeats:YES] retain];
    }
}

- (void)showWindow:(id)sender
{
    [super showWindow:sender];
    if (_workspaceClosed) {
        _workspaceClosed = NO;
        if (_hasMovie) {
            [_playerView setMovie:_movie];
            [self startPlaybackTimerIfNeeded];
        }
        [self refreshValidationViewAdapters];
    }
}

- (void)dealloc
{
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [self stopPlaybackTimers];
    _playerView.workspaceController = nil;
    _timelineView.workspaceController = nil;
    _trackViewController.workspaceController = nil;
    _chapterViewController.workspaceController = nil;

    [_packageContext release];
    [_packagePath release];
    [_validationCompletions release];
    [_activeValidationCompletions release];
    [_packageValidationFindings release];
    [_snippetExportProgress release];
    [_reviewUndoManager release];
    [_movie release];
    [_timelineState release];
    [_modeSwitchContextByTag release];
    [_trackViewController release];
    [_packageViewController release];
    [_chapterViewController release];
    [super dealloc];
}

- (void)loadReviewMovie:(SMMovie *)movie
{
    [self window];
    [self noteFullScreenActivity];
    SMMovie *previousMovie = _movie;
    if (previousMovie != nil) {
        [self stopPlaybackTimers];
        [_playerView stopMovie];
        if (_playerView.cropLayer != nil) {
            [_playerView deleteCropRect];
        }
        [_reviewUndoManager removeAllActions];
        [self clearValidationViewAdapters];
    }
    _movie = [movie retain];
    _autoloadedSidecarMovie = nil;
    [previousMovie release];
    [_trackViewController.tracks registerForDraggedTypes:@[NSFilenamesPboardType]];
    [self setHasMovie:YES];
    [self refreshBottomPaneStatusGuidance];
    [self prepareLoadedMovieForPlayback];
}

- (BOOL)hasPendingReviewWork
{
    return _snippetExportProgress != nil || _validationRunning || _readinessRepliesInFlight > 0;
}

- (void)reviewWorkDidChange
{
    [[NSNotificationCenter defaultCenter] postNotificationName:SlateWorkspaceReviewWorkDidChangeNotification
                                                        object:self];
}

- (void)endReviewSession
{
    if (_workspaceClosed) {
        return;
    }

    _workspaceClosed = YES;
    [self showFullScreenControls];
    ++_validationGeneration;
    _validationRefreshPending = NO;
    NSArray *completions = [_validationCompletions autorelease];
    _validationCompletions = nil;
    NSArray *activeCompletions = [_activeValidationCompletions autorelease];
    _activeValidationCompletions = nil;
    [self clearPlayerViewFirstResponderIfNeeded];
    [_playerView stopMovie];
    [_playerView setMovie:nil];
    [self stopPlaybackTimers];
    [self cancelSnippetExport:nil];

    // Resolve suspended Apple Events before the workers finish draining.
    for (void (^completion)(NSDictionary *) in activeCompletions) {
        completion(nil);
    }
    for (void (^completion)(NSDictionary *) in completions) {
        completion(nil);
    }
}

#pragma mark - NSWindowDelegate
- (NSUndoManager *)windowWillReturnUndoManager:(NSWindow *)window
{
    #pragma unused(window)
    if (_reviewUndoManager == nil) {
        // Undo belongs to the review window. The read-only document rejects edit groups.
        _reviewUndoManager = [[NSUndoManager alloc] init];
    }
    return _reviewUndoManager;
}

- (void)windowWillClose:(NSNotification *)notification
{
    #pragma unused(notification)
    [self endReviewSession];
}

-(void)windowDidResize:(NSNotification *)notification
{
    #pragma unused (notification)
    [self updateCurrentSize];
    [self refreshCropValues:nil];
}

- (void)playerPaneFrameDidChange:(NSNotification *)notification
{
    [self windowDidResize:notification];
    // AVKit updates the displayed video bounds after the pane's frame changes.
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!_workspaceClosed) {
            [_playerView layoutSubtreeIfNeeded];
            [self updateCurrentSize];
        }
    });
}

- (void)workspacePaneFrameDidChange:(NSNotification *)notification
{
    #pragma unused (notification)
    [self applyModeWorkspaceResponsiveLayout];
}

#pragma mark - Full Screen
+ (NSArray *)restorableStateKeyPaths { return [[NSResponder restorableStateKeyPaths] arrayByAddingObject:@"_frameForNonFullScreenMode"]; }
-(NSSize)window:(NSWindow *)window willUseFullScreenContentSize:(NSSize)proposedSize
{
    #pragma unused (window)
return (NSMakeSize(proposedSize.width, proposedSize.height)); }

-(NSApplicationPresentationOptions)window:(NSWindow *)window willUseFullScreenPresentationOptions:(NSApplicationPresentationOptions)proposedOptions
{
    #pragma unused (window, proposedOptions)
    // customize our appearance when entering full screen:
    // we don't want the dock to appear but we want the menubar to hide/show automatically
    return (NSApplicationPresentationFullScreen |       // support full screen for this window (required)
            NSApplicationPresentationHideDock |         // completely hide the dock
            NSApplicationPresentationAutoHideMenuBar);  // yes we want the menu bar to show/hide
}

- (void)refreshFullscreenLayoutForWindow:(NSWindow *)window
{
    #pragma unused(window)
    [self updateCurrentSize];
    [_playerView setNeedsLayout:YES];
    [_playerView layoutSubtreeIfNeeded];
    [_playerView refreshSubtitleOverlay];
    [self syncTimelinePresentationFromState];
}

- (void)showFullScreenControls
{
    if (_splitViewController.isPlayerFillingWindow) {
        _splitViewController.playerFillsWindow = NO;
        [NSCursor setHiddenUntilMouseMoves:NO];
        [self refreshFullscreenLayoutForWindow:self.window];
    }
}

- (void)updateFullScreenControlsForPlayback
{
    if (!_trackingFullScreenActivity) {
        return;
    }

    if (_playerView.player.timeControlStatus != AVPlayerTimeControlStatusPlaying || [self isTimelineScrubbing]) {
        [self noteFullScreenActivity];
        return;
    }

    if (_splitViewController.isPlayerFillingWindow || !_hasMovie || !_playerView.isReadyForDisplay
        || NSProcessInfo.processInfo.systemUptime - _lastFullScreenActivity < SMFullScreenControlsIdleDelay) {
        return;
    }

    NSWindow *window = self.window;
    NSResponder *firstResponder = window.firstResponder;
    BOOL editingField = [firstResponder isKindOfClass:NSTextView.class] && [(NSTextView *)firstResponder isFieldEditor];
    if (!window.isKeyWindow || window.attachedSheet != nil || editingField || NSEvent.pressedMouseButtons != 0) {
        return;
    }

    _splitViewController.playerFillsWindow = YES;
    if (_splitViewController.isPlayerFillingWindow) {
        [NSCursor setHiddenUntilMouseMoves:YES];
        [self refreshFullscreenLayoutForWindow:window];
    }
}

- (void)noteFullScreenActivity
{
    if (_trackingFullScreenActivity) {
        _lastFullScreenActivity = NSProcessInfo.processInfo.systemUptime;
        [self showFullScreenControls];
    }
}

- (void)startTrackingFullScreenActivityInWindow:(NSWindow *)window
{
    if (!_trackingFullScreenActivity) {
        _acceptedMouseMovedEventsBeforeFullScreen = window.acceptsMouseMovedEvents;
        window.acceptsMouseMovedEvents = YES;
        _trackingFullScreenActivity = YES;
    }
    [self noteFullScreenActivity];
}

- (void)windowDidBecomeKey:(NSNotification *)notification
{
    #pragma unused(notification)
    [self noteFullScreenActivity];
}

- (void)windowDidResignKey:(NSNotification *)notification
{
    #pragma unused(notification)
    [self noteFullScreenActivity];
}

- (void)windowWillBeginSheet:(NSNotification *)notification
{
    #pragma unused(notification)
    [self noteFullScreenActivity];
}

- (void)windowDidEndSheet:(NSNotification *)notification
{
    #pragma unused(notification)
    [self noteFullScreenActivity];
}

- (void)windowWillEnterFullScreen:(NSNotification *)notification
{
    NSWindow *window = [notification object];
    _frameForNonFullScreenMode = [window frame];
    [self.window invalidateRestorableState];
    [self refreshFullscreenLayoutForWindow:window];
}

- (void)windowDidEnterFullScreen:(NSNotification *)notification
{
    NSWindow *window = notification.object;
    [self startTrackingFullScreenActivityInWindow:window];
    [self refreshFullscreenLayoutForWindow:window];
}

- (void)windowWillExitFullScreen:(NSNotification *)notification
{
    NSWindow *window = notification.object;
    if (_trackingFullScreenActivity) {
        _trackingFullScreenActivity = NO;
        window.acceptsMouseMovedEvents = _acceptedMouseMovedEventsBeforeFullScreen;
        [self showFullScreenControls];
    }
    [self refreshFullscreenLayoutForWindow:window];
}

- (void)windowDidFailToExitFullScreen:(NSWindow *)window
{
    [self startTrackingFullScreenActivityInWindow:window];
}

- (void)windowDidExitFullScreen:(NSNotification *)notification
{
    [self refreshFullscreenLayoutForWindow:[notification object]];
}

-(BOOL)validateMenuItem:(NSMenuItem *)item
{
    if (_workspaceClosed || !self.isWindowLoaded || !self.window.visible || self.window.miniaturized) {
        return NO;
    }

    if (item.action == @selector(exportSnippet:)) {
        return [self canExportSnippet];
    }

    if ([item action] == @selector(toggleClosedCaption:))
    {
        BOOL hasClosedCaptionTracks = [self movieHasClosedCaptionSidecarTracks];
        [item setState:(hasClosedCaptionTracks && _closedCaptionVisible) ? NSOnState : NSOffState];
        return (_movie != nil && hasClosedCaptionTracks);
    }

    if ([item action] == @selector(toggleSubtitles:))
    {
        BOOL hasSubtitleTracks = [self movieHasSubtitleSidecarTracks];
        [item setState:(hasSubtitleTracks && _subtitleVisible) ? NSOnState : NSOffState];
        return (_movie != nil && hasSubtitleTracks);
    }

    if ([item action] == @selector(addReferenceTrack:))
    {
        return (_movie != nil);
    }

    if ([item action] == @selector(reloadReferenceTrack:))
    {
        return [self canReloadReferenceTrack];
    }

    if ([item action] == @selector(deleteTrack:))
    {
        return (_movie != nil && [_trackViewController canDeleteSelectedTrack]);
    }

    if ([item action] == @selector(showValidationReadiness:))
    {
        return (_movie != nil || _packageContext != nil);
    }

    if ([item action] == @selector(showPackageSummary:))
    {
        return (_packageContext != nil);
    }

    return YES;
}

@end
