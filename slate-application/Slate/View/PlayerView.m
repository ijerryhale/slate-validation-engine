//
//  PlayerView.m
//  Slate
//
//  Created by Jerry Hale on 3/20/26
//  Copyright (c) 2026 Jerry Hale. All rights reserved.

#import "DictionaryKeys.h"

#import "WorkspaceWindowController.h"
#import "AppController.h"

#import "PlayerView.h"
#import "TrackpadGestureTracker.h"
#import "MediaSupport/SMTimecodeSupport.h"
#import "Subtitle/SMSubtitleSupport.h"

static NSString *const SMCropHandlesLayerName = @"Crop resize handles";

@interface SMCropOverlayView : NSView
@property (readonly) CAShapeLayer *shapeLayer;
@end

@implementation SMCropOverlayView

- (instancetype)initWithFrame:(NSRect)frame
{
    self = [super initWithFrame:frame];
    if (self) {
        self.wantsLayer = YES;
        _shapeLayer = [[CAShapeLayer alloc] init];
        _shapeLayer.fillColor = [NSColor colorWithDeviceRed:1.0 green:1.0 blue:0.8 alpha:0.4].CGColor;
        _shapeLayer.strokeColor = [NSColor colorWithDeviceRed:1.0 green:0.0 blue:0.0 alpha:1.0].CGColor;
        _shapeLayer.lineWidth = 1.0f;
        _shapeLayer.lineJoin = kCALineJoinMiter;
        _shapeLayer.lineDashPattern = @[@10, @5];

        CAShapeLayer *handlesLayer = [CAShapeLayer layer];
        handlesLayer.name = SMCropHandlesLayerName;
        handlesLayer.fillColor = NULL;
        handlesLayer.strokeColor = _shapeLayer.strokeColor;
        [_shapeLayer addSublayer:handlesLayer];

        CABasicAnimation *animation = [CABasicAnimation animationWithKeyPath:@"lineDashPhase"];
        animation.fromValue = @0.0f;
        animation.toValue = @15.0f;
        animation.duration = 0.50;
        animation.repeatCount = 1e10f;
        [_shapeLayer addAnimation:animation forKey:@"linePhase"];
    }
    return self;
}

- (void)dealloc
{
    [_shapeLayer release];
    [super dealloc];
}

- (BOOL)isFlipped { return YES; }

- (NSView *)hitTest:(NSPoint)point
{
    #pragma unused (point)
    return nil;
}

@end

@interface SMSubtitleLabel : NSTextField
- (void)updateText:(NSAttributedString *)text content:(NSRect)content alignment:(SMSubtitleBlockAlignment)alignment;
- (void)clearLayout;
@property (nonatomic) NSRect textBlock;
@end

@interface SMSubtitleOverlayHostView : NSView
@property (nonatomic, copy) NSArray<SMSubtitleBackgroundFill *> *backgroundFills;
- (void)applyComposition:(SMSubtitleOverlayComposition *)composition;
@end

@implementation SMSubtitleOverlayHostView {
    NSMutableDictionary<NSString *, SMSubtitleLabel *> *_regionLabels;
}

- (SMSubtitleLabel *)subtitleLabelForKey:(NSString *)key
{
    if (_regionLabels == nil) {
        _regionLabels = [[NSMutableDictionary alloc] init];
    }
    SMSubtitleLabel *label = [_regionLabels objectForKey:key];
    if (label != nil) {
        return label;
    }

    SMSubtitleOverlayHostView *clipView = [[SMSubtitleOverlayHostView alloc] initWithFrame:NSZeroRect];
    clipView.wantsLayer = YES;
    clipView.layer.masksToBounds = YES;
    [self addSubview:clipView];

    label = [[SMSubtitleLabel alloc] initWithFrame:NSZeroRect];
    [label setBezeled:NO];
    [label setBordered:NO];
    [label setEditable:NO];
    [label setSelectable:NO];
    [label setUsesSingleLineMode:NO];
    [clipView addSubview:label];
    [_regionLabels setObject:label forKey:key];
    [label release];
    [clipView release];
    return label;
}

- (void)applyComposition:(SMSubtitleOverlayComposition *)composition
{
    NSArray<SMSubtitleRenderEntry *> *entries = composition.entries;
    self.backgroundFills = composition.backgroundFills;
    [self setNeedsDisplay:YES];
    NSMutableSet *activeKeys = [NSMutableSet set];
    NSMutableArray<NSView *> *clipViews = [NSMutableArray arrayWithCapacity:entries.count];
    for (SMSubtitleRenderEntry *entry in entries) {
        SMSubtitleLabel *label = [self subtitleLabelForKey:entry.key];
        NSView *clipView = label.superview;
        [activeKeys addObject:entry.key];
        [clipViews addObject:clipView];

        clipView.frame = entry.clipRect;
        if (entry.mode == SMSubtitleRenderModeMeasured) {
            label.frame = clipView.bounds;
            NSRect content = [label convertRect:entry.contentRect fromView:self];
            [label updateText:entry.text content:content alignment:entry.blockAlignment];
        } else {
            [label clearLayout];
            label.frame = [clipView convertRect:entry.contentRect fromView:self];
            SMConfigureSubtitleTextFieldCell((NSTextFieldCell *)label.cell, entry);
        }
        [label setNeedsDisplay:YES];
    }

    // A cue can return after a gap with a new view. Apply composition
    // order to every active clip so overlapping cues stack consistently.
    if (![self.subviews isEqualToArray:clipViews]) {
        self.subviews = clipViews;
    }
    for (NSString *entryKey in _regionLabels.allKeys) {
        if (![activeKeys containsObject:entryKey]) {
            [_regionLabels removeObjectForKey:entryKey];
        }
    }
    self.hidden = entries.count == 0 && composition.backgroundFills.count == 0;
}

- (void)drawRect:(NSRect)dirtyRect
{
    [super drawRect:dirtyRect];
    for (SMSubtitleBackgroundFill *fill in _backgroundFills)
        [fill drawInContext:NSGraphicsContext.currentContext.CGContext];
}

- (void)dealloc
{
    [_regionLabels release];
    [_backgroundFills release];
    [super dealloc];
}

- (NSView *)hitTest:(NSPoint)point
{
    #pragma unused(point)
    return nil;
}

@end

@implementation SMSubtitleLabel {
    SMSubtitleTextLayout *_textLayout;
    NSAttributedString *_layoutText;
    NSSize _layoutSize;
}

- (void)updateText:(NSAttributedString *)text content:(NSRect)content alignment:(SMSubtitleBlockAlignment)alignment
{
    if (!NSEqualSizes(_layoutSize, content.size) || ![_layoutText isEqualToAttributedString:text]) {
        [self clearLayout];
        _layoutSize = content.size;
        _layoutText = [text copy];
        _textLayout = [[SMSubtitleTextLayout alloc] initWithText:_layoutText contentSize:_layoutSize];
        [self setStringValue:text.string];
    }
    self.textBlock = [_textLayout blockInFlippedRect:content alignment:alignment];
}

- (void)clearLayout
{
    [_layoutText release];
    _layoutText = nil;
    [_textLayout release];
    _textLayout = nil;
}

- (BOOL)isFlipped { return YES; }
- (BOOL)isOpaque { return NO; }

- (void)drawRect:(NSRect)dirtyRect
{
    if (!_textLayout) {
        [super drawRect:dirtyRect];
        return;
    }
    CGContextRef context = NSGraphicsContext.currentContext.CGContext;
    CGContextSaveGState(context);
    CGContextTranslateCTM(context, NSMinX(_textBlock), NSMinY(_textBlock));
    [_textLayout drawInFlippedContext:context];
    CGContextRestoreGState(context);
}

- (void)dealloc
{
    [_layoutText release];
    [_textLayout release];
    [super dealloc];
}
@end

@interface SMMessageLabel : NSTextField
@end

@implementation SMMessageLabel

- (void)drawRect:(NSRect)dirtyRect
{
    #pragma unused(dirtyRect)
    NSRect textFrame = NSInsetRect(self.bounds, 16.0, 14.0);
    [self.cell drawWithFrame:textFrame inView:self];
}

@end

typedef NS_ENUM(NSInteger, SMCropDragMode) {
    SMCropDragModeIdle,
    SMCropDragModeMove,
    // The resize modes follow the order of the rectangles in SMCropResizeRectsForRect.
    SMCropDragModeResizeTopLeft,
    SMCropDragModeResizeTop,
    SMCropDragModeResizeTopRight,
    SMCropDragModeResizeLeft,
    SMCropDragModeResizeRight,
    SMCropDragModeResizeBottomLeft,
    SMCropDragModeResizeBottom,
    SMCropDragModeResizeBottomRight,
};

@interface PlayerView ()
- (void)layoutCropOverlay;
- (void)removeCropOverlay;
@end

@implementation PlayerView {
    SMCropDragMode _cropDragMode;
    SMSubtitleOverlayCache *_subtitleOverlayCache;
    SMTrackpadGestureTracker _trackpadGesture;
    NSTimeInterval _trackpadScrubTarget;
    BOOL _trackpadSeekInProgress;
    NSUInteger _trackpadSeekGeneration;
}

static void *CurrentPlayerItemContext = &CurrentPlayerItemContext;
static void *PlayerItemStatusContext = &PlayerItemStatusContext;
static void *CropVideoBoundsContext = &CropVideoBoundsContext;
static const CGRect SMNormalizedVideoBounds = {{0.0, 0.0}, {1.0, 1.0}};
static const CGFloat SMCropHandleHitOutset = 7.0f;
static const CGFloat SMCropEdgeHitTolerance = 10.0f;
static const CGFloat SMCropMinimumOverlayExtent = 3.0 * WIDTH;
static const NSTimeInterval SMTrackpadScrubSecondsPerPoint = 0.04;

static void SMCropResizeRectsForRect(CGRect cropRect, CGRect *resizeRects)
{
    if (resizeRects == NULL) {
        return;
    }

    CGFloat extent = MIN(WIDTH, MIN(CGRectGetWidth(cropRect), CGRectGetHeight(cropRect)) / 3.0);

    // top row
    resizeRects[0] = CGRectMake(CGRectGetMinX(cropRect), CGRectGetMinY(cropRect), extent, extent);
    resizeRects[1] = CGRectMake(CGRectGetMidX(cropRect) - extent / 2.0, CGRectGetMinY(cropRect), extent, extent);
    resizeRects[2] = CGRectMake(CGRectGetMaxX(cropRect) - extent, CGRectGetMinY(cropRect), extent, extent);

    // middle row
    resizeRects[3] = CGRectMake(CGRectGetMinX(cropRect), CGRectGetMidY(cropRect) - extent / 2.0, extent, extent);
    resizeRects[4] = CGRectMake(CGRectGetMaxX(cropRect) - extent, CGRectGetMidY(cropRect) - extent / 2.0, extent, extent);

    // bottom row
    resizeRects[5] = CGRectMake(CGRectGetMinX(cropRect), CGRectGetMaxY(cropRect) - extent, extent, extent);
    resizeRects[6] = CGRectMake(CGRectGetMidX(cropRect) - extent / 2.0, CGRectGetMaxY(cropRect) - extent, extent, extent);
    resizeRects[7] = CGRectMake(CGRectGetMaxX(cropRect) - extent, CGRectGetMaxY(cropRect) - extent, extent, extent);
}

static CGPoint SMCropRectCenter(CGRect rect)
{
    return CGPointMake(CGRectGetMidX(rect), CGRectGetMidY(rect));
}

static SMCropDragMode SMCropResizeModeForPoint(CGPoint point, CGRect cropRect)
{
    CGRect resizeRects[8];
    SMCropResizeRectsForRect(cropRect, resizeRects);

    NSInteger bestIndex = -1;
    CGFloat bestDistance = CGFLOAT_MAX;
    for (NSInteger index = 0; index < 8; index++) {
        CGRect hitRect = CGRectInset(resizeRects[index], -SMCropHandleHitOutset, -SMCropHandleHitOutset);
        if (CGRectContainsPoint(hitRect, point)) {
            CGPoint center = SMCropRectCenter(resizeRects[index]);
            CGFloat dx = point.x - center.x;
            CGFloat dy = point.y - center.y;
            CGFloat distance = (dx * dx) + (dy * dy);
            if (distance < bestDistance) {
                bestDistance = distance;
                bestIndex = index;
            }
        }
    }

    if (bestIndex > -1) {
        return (SMCropDragMode)(SMCropDragModeResizeTopLeft + bestIndex);
    }

    BOOL nearLeft = fabs(point.x - CGRectGetMinX(cropRect)) <= SMCropEdgeHitTolerance;
    BOOL nearRight = fabs(point.x - CGRectGetMaxX(cropRect)) <= SMCropEdgeHitTolerance;
    BOOL nearTop = fabs(point.y - CGRectGetMinY(cropRect)) <= SMCropEdgeHitTolerance;
    BOOL nearBottom = fabs(point.y - CGRectGetMaxY(cropRect)) <= SMCropEdgeHitTolerance;

    if (nearTop && nearLeft) {
        return SMCropDragModeResizeTopLeft;
    }
    if (nearTop && nearRight) {
        return SMCropDragModeResizeTopRight;
    }
    if (nearBottom && nearLeft) {
        return SMCropDragModeResizeBottomLeft;
    }
    if (nearBottom && nearRight) {
        return SMCropDragModeResizeBottomRight;
    }
    if (nearTop) {
        return SMCropDragModeResizeTop;
    }
    if (nearBottom) {
        return SMCropDragModeResizeBottom;
    }
    if (nearLeft) {
        return SMCropDragModeResizeLeft;
    }
    if (nearRight) {
        return SMCropDragModeResizeRight;
    }

    return SMCropDragModeIdle;
}

static NSURL *PlayerViewDraggedMovieURL(NSPasteboard *pasteboard)
{
    NSArray *urls = [pasteboard readObjectsForClasses:[NSArray arrayWithObject:[NSURL class]] options:nil];
    NSURL *url = [urls count] > 0 ? [urls objectAtIndex:0] : nil;
    if (url == nil) {
        return nil;
    }

    return ([[url pathExtension] caseInsensitiveCompare:@"mov"] == NSOrderedSame) ? url : nil;
}

static AVPlayerLayer *SMResolvedPlayerLayerForView(AVPlayerView *playerView)
{
    @try {
        id candidate = [playerView valueForKey:@"playerLayer"];
        if ([candidate isKindOfClass:[AVPlayerLayer class]]) {
            return (AVPlayerLayer *)candidate;
        }
    } @catch (NSException *exception) {
        #pragma unused(exception)
    }

    return nil;
}

- (void)stopObservingPlayerItem
{
    if (_observedPlayerItem != nil) {
        [_observedPlayerItem removeObserver:self forKeyPath:@"status" context:PlayerItemStatusContext];
        [_observedPlayerItem release];
        _observedPlayerItem = nil;
    }
}

- (void)observePlayerItem:(AVPlayerItem *)playerItem
{
    if (_observedPlayerItem == playerItem) {
        return;
    }

    [self stopObservingPlayerItem];
    _observedPlayerItem = [playerItem retain];
    [_observedPlayerItem addObserver:self
                          forKeyPath:@"status"
                             options:(NSKeyValueObservingOptionInitial | NSKeyValueObservingOptionNew)
                             context:PlayerItemStatusContext];
}

- (void)updatePlayButtonTitleForRate:(float)rate
{
    [_playButton setTitle:(rate == 1.0f ? @"Pause" : @"Play")];
}

- (void)stopShuttle
{
    if (_shuttleTimer != nil) {
        [_shuttleTimer invalidate];
        [_shuttleTimer release];
        _shuttleTimer = nil;
    }

    _shuttleRate = 0.0f;
}

- (void)playMovieAtRate:(float)rate
{
    [self resetTrackpadScrub];
    [self stopShuttle];
    [[self movie] setRate:rate];
    [self updatePlayButtonTitleForRate:rate];
}

- (void)shuttleBackwardTick:(NSTimer *)timer
{
    #pragma unused(timer)
    NSInteger stepCount = MAX(1, (NSInteger)lroundf(fabsf(_shuttleRate)));

    for (NSInteger index = 0; index < stepCount; index++) {
        [[self movie] stepBackward];
    }
}

- (void)startBackwardShuttleWithRate:(float)rate
{
    [self resetTrackpadScrub];
    [self stopShuttle];
    _shuttleRate = rate;
    _shuttleTimer = [[NSTimer scheduledTimerWithTimeInterval:(1.0 / 30.0)
                                                      target:self
                                                    selector:@selector(shuttleBackwardTick:)
                                                    userInfo:nil
                                                     repeats:YES] retain];
    [self updatePlayButtonTitleForRate:rate];
}

- (void)resetTrackpadScrub
{
    _trackpadGesture.state = SMTrackpadGestureIdle;
    _trackpadSeekInProgress = NO;
    _trackpadSeekGeneration++;
}

- (void)seekToTrackpadScrubTarget
{
    AVPlayer *player = self.player;
    AVPlayerItem *item = player.currentItem;
    NSTimeInterval target = _trackpadScrubTarget;
    NSUInteger generation = _trackpadSeekGeneration;

    // Let each seek finish and keep accumulating deltas for the next target.
    _trackpadSeekInProgress = YES;
    [player seekToTime:CMTimeMakeWithSeconds(target, 60000) toleranceBefore:kCMTimeZero toleranceAfter:kCMTimeZero
     completionHandler:^(BOOL finished) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (generation != self->_trackpadSeekGeneration) {
                return;
            }
            self->_trackpadSeekInProgress = NO;
            if (!finished || self.player != player || player.currentItem != item) {
                [self resetTrackpadScrub];
                return;
            }
            if (target != self->_trackpadScrubTarget) {
                [self seekToTrackpadScrubTarget];
            }
        });
    }];
}

- (BOOL)handleTrackpadScroll:(NSEvent *)event
{
    if (_movie == nil) return NO;

    SMTrackpadGestureUpdate update = SMTrackpadGestureTrackerUpdate(&_trackpadGesture, event, YES);
    if (update == SMTrackpadGestureIgnored) {
        return NO;
    }
    if (update == SMTrackpadGestureCancelled) {
        return YES;
    }

    CGFloat deltaX = event.scrollingDeltaX;
    if (deltaX == 0.0) {
        return YES;
    }

    AVPlayerItem *item = self.player.currentItem;
    NSTimeInterval duration = CMTimeGetSeconds(item.duration);
    BOOL durationIsValid = isfinite(duration) && duration > 0.0;
    if (update == SMTrackpadGestureStart) {
        NSTimeInterval start = _trackpadSeekInProgress ? _trackpadScrubTarget : CMTimeGetSeconds(self.player.currentTime);
        if (item.status != AVPlayerItemStatusReadyToPlay || !isfinite(start) || !durationIsValid) {
            _trackpadGesture.state = SMTrackpadGestureIdle;
            return NO;
        }
        [self stopMovie];
        _trackpadScrubTarget = start;
        // Stopping playback resets gesture tracking.
        _trackpadGesture.state = SMTrackpadGestureActive;
    }

    if (durationIsValid) {
        CGFloat deviceDeltaX = event.isDirectionInvertedFromDevice ? -deltaX : deltaX;
        NSTimeInterval target = MIN(MAX(_trackpadScrubTarget - deviceDeltaX * SMTrackpadScrubSecondsPerPoint, 0.0), duration);
        if (target != _trackpadScrubTarget) {
            _trackpadScrubTarget = target;
            if (!_trackpadSeekInProgress) {
                [self seekToTrackpadScrubTarget];
            }
        }
    }
    return YES;
}

- (void)ensurePlayerLayer
{
    if (!self.wantsLayer) {
        self.wantsLayer = YES;
    }
    if (![self.videoGravity isEqualToString:AVLayerVideoGravityResizeAspect]) {
        self.videoGravity = AVLayerVideoGravityResizeAspect;
    }
}

- (void)updatePlayerBackgroundColor
{
    NSColor *backgroundColor = _movie == nil
        ? [NSColor colorWithCalibratedWhite:0.12 alpha:1.0]
        : (_playerBackgroundColor ?: NSColor.darkGrayColor);
    self.layer.backgroundColor = backgroundColor.CGColor;
    SMResolvedPlayerLayerForView(self).backgroundColor = backgroundColor.CGColor;

    // AVKit paints an empty player above the view's backing layer.
    NSView *contentView = self.contentOverlayView;
    if (_movie == nil) {
        if (!contentView.wantsLayer) {
            contentView.wantsLayer = YES;
        }
        contentView.layer.backgroundColor = backgroundColor.CGColor;
    } else {
        contentView.layer.backgroundColor = nil;
    }
}

- (void)ensureTimecodeLabel
{
    if (_timecodeLabel != nil) return;

    NSView *containerView = self.contentOverlayView ?: self;

    _timecodeLabel = [[NSTextField alloc] initWithFrame:SMTimecodeOverlayFrame(self.bounds)];
    _timecodeLabel.wantsLayer = YES;
    _timecodeLabel.hidden = YES;
    SMConfigureTimecodeOverlayCell(_timecodeLabel.cell, NO);
    NSView *aboveTimecode = _subtitleOverlayView.superview == containerView ? _subtitleOverlayView : nil;
    [containerView addSubview:_timecodeLabel positioned:NSWindowBelow relativeTo:aboveTimecode];
}

- (void)ensureSubtitleOverlayView
{
    if (_subtitleOverlayView == nil) {
        _subtitleOverlayView = [[SMSubtitleOverlayHostView alloc] initWithFrame:NSZeroRect];
        _subtitleOverlayView.wantsLayer = YES;
        _subtitleOverlayView.layer.masksToBounds = YES;
        _subtitleOverlayView.hidden = YES;
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(subtitlePlaybackTimeJumped:)
                                                     name:AVPlayerItemTimeJumpedNotification object:nil];
    }
}

- (void)ensureMessageLabel
{
    if (_messageLabel != nil) {
        return;
    }

    NSView *containerView = self.contentOverlayView ?: self;
    _messageLabel = [[SMMessageLabel alloc] initWithFrame:NSZeroRect];
    _messageLabel.wantsLayer = YES;
    _messageLabel.layer.backgroundColor = [[NSColor colorWithCalibratedWhite:0.0 alpha:0.55] CGColor];
    _messageLabel.layer.cornerRadius = 10.0;
    _messageLabel.hidden = YES;
    [_messageLabel setBezeled:NO];
    [_messageLabel setBordered:NO];
    [_messageLabel setEditable:NO];
    [_messageLabel setSelectable:NO];
    [_messageLabel setDrawsBackground:NO];
    [_messageLabel setAlignment:NSTextAlignmentCenter];
    [_messageLabel setTextColor:[NSColor whiteColor]];
    [_messageLabel setFont:[NSFont boldSystemFontOfSize:18.0]];
    [_messageLabel setLineBreakMode:NSLineBreakByWordWrapping];
    [_messageLabel setUsesSingleLineMode:NO];
    [containerView addSubview:_messageLabel];
}

- (void)updateTimecodeOverlayFrame
{
    if (_timecodeLabel == nil) {
        return;
    }

    [_timecodeLabel setFrame:SMTimecodeOverlayFrame(self.bounds)];
}

- (void)updateSubtitleOverlayFrame
{
    if (_subtitleOverlayView == nil) {
        return;
    }

    NSView *containerView = self.contentOverlayView ?: self;
    if (_subtitleOverlayView.superview != containerView) {
        [_subtitleOverlayView removeFromSuperview];
        [containerView addSubview:_subtitleOverlayView];
    }

    NSRect overlayFrame = [containerView convertRect:self.bounds fromView:self];
    if (!NSEqualRects(_subtitleOverlayView.frame, overlayFrame))
        [_subtitleOverlayView setFrame:overlayFrame];
}

- (void)updateMessageOverlayFrame
{
    if (_messageLabel == nil) {
        return;
    }

    NSRect bounds = self.bounds;
    CGFloat overlayWidth = MIN(MAX(320.0, NSWidth(bounds) * 0.6), MAX(320.0, NSWidth(bounds) - 40.0));
    CGFloat overlayHeight = MIN(120.0, MAX(90.0, NSHeight(bounds) * 0.22));
    NSRect overlayFrame = NSMakeRect(NSMidX(bounds) - (overlayWidth / 2.0),
                                     NSMidY(bounds) - (overlayHeight / 2.0),
                                     overlayWidth,
                                     overlayHeight);

    [_messageLabel setFrame:overlayFrame];
}

@synthesize movie = _movie;

- (CAShapeLayer *)cropLayer
{
    return _cropOverlayView.shapeLayer;
}

- (SMMovie *)movie
{
    return _movie;
}

- (void)clearFirstResponderIfNeededForWindow:(NSWindow *)window
{
    id firstResponder = [window firstResponder];

    if (![firstResponder isKindOfClass:[NSView class]])
        return;

    NSView *firstResponderView = (NSView *)firstResponder;
    if (firstResponderView == self || [firstResponderView isDescendantOf:self])
        [window makeFirstResponder:nil];
}

- (void)setMovie:(SMMovie *)movie
{
    SMTimelineLog(@"Timeline playback playerSetMovie begin oldMovie=%@ newMovie=%@ currentPlayer=%@ currentItem=%@",
          _movie,
          movie,
          self.player,
          self.player.currentItem);
    if (_movie == movie) {
        if (movie == nil) {
            [self ensurePlayerLayer];
            [self updatePlayerBackgroundColor];
        }
        [self refreshSubtitleOverlay];
        SMTimelineLog(@"Timeline playback playerSetMovie skipped sameMovie=%@", movie);
        return;
    }

    [[_movie player] removeObserver:self forKeyPath:@"currentItem" context:CurrentPlayerItemContext];
    [self stopObservingPlayerItem];
    [self resetTrackpadScrub];
    _cropDragMode = SMCropDragModeIdle;
    [_subtitleOverlayCache release];
    _subtitleOverlayCache = nil;
    NSNotificationCenter *notifications = [NSNotificationCenter defaultCenter];
    if (_movie != nil) {
        [notifications removeObserver:self name:SMMovieDidEndNotification object:_movie];
    }
    [_movie release];
    _movie = [movie retain];
    if (_movie != nil) {
        [notifications addObserver:self selector:@selector(playerItemDidPlayToEndTime:)
                               name:SMMovieDidEndNotification object:_movie];
        [_subtitleOverlayView applyComposition:nil];
    } else {
        [notifications removeObserver:self name:AVPlayerItemTimeJumpedNotification object:nil];
        [_subtitleOverlayView removeFromSuperview];
        [_subtitleOverlayView release];
        _subtitleOverlayView = nil;
        [_timecodeLabel removeFromSuperview];
        [_timecodeLabel release];
        _timecodeLabel = nil;
        [self removeCropOverlay];
    }
    [self ensurePlayerLayer];
    self.player = movie.player;
    [movie.player addObserver:self forKeyPath:@"currentItem" options:0 context:CurrentPlayerItemContext];
    [self observePlayerItem:movie.player.currentItem];
    [self updatePlayerBackgroundColor];
    [self clearMessage];
    [self refreshSubtitleOverlay];
    if (_cropOverlayView != nil) {
        [self layoutCropOverlay];
        [[NSNotificationCenter defaultCenter] postNotificationName:REFRESH_CROP_VALUES object:self];
    }
    SMTimelineLog(@"Timeline playback playerSetMovie end movie=%@ player=%@ currentItem=%@ rate=%.3f playButtonTitle=%@",
          _movie,
          self.player,
          self.player.currentItem,
          [_movie rate],
          [_playButton title]);
}

- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(id)object change:(NSDictionary *)change context:(void *)context
{
    #pragma unused(change)
    if (context == CropVideoBoundsContext) {
        // AVKit can update the video bounds after the view's layout pass.
        dispatch_async(dispatch_get_main_queue(), ^{
            if (self->_cropOverlayView != nil) {
                [self layoutCropOverlay];
                [[NSNotificationCenter defaultCenter] postNotificationName:REFRESH_CROP_VALUES object:self];
            }
        });
        return;
    }
    if (context == CurrentPlayerItemContext) {
        AVPlayer *player = object;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (player == self.player) {
                [self observePlayerItem:player.currentItem];
            }
        });
        return;
    }
    if (context == PlayerItemStatusContext) {
        AVPlayerItem *playerItem = object;
        if (playerItem.status == AVPlayerItemStatusFailed) {
            dispatch_async(dispatch_get_main_queue(), ^{
                if (playerItem == self.player.currentItem && playerItem == _observedPlayerItem) {
                    [_workspaceController moviePlaybackDidFail:_movie];
                }
            });
        }
        return;
    }

    [super observeValueForKeyPath:keyPath ofObject:object change:change context:context];
}

- (NSRect)movieBounds
{
    if (!NSIsEmptyRect(self.videoBounds)) {
        return self.videoBounds;
    }
    return self.bounds;
}

- (void)setPlayerLayerBackgroundColor:(NSColor *)color
{
    [self ensurePlayerLayer];
    [color retain];
    [_playerBackgroundColor release];
    _playerBackgroundColor = color;
    [self updatePlayerBackgroundColor];
}

- (void)subtitlePlaybackTimeJumped:(NSNotification *)notification
{
    AVPlayerItem *item = notification.object;
    // Controller seeks are asynchronous. Refresh once AVPlayer has landed,
    // and ignore queued notifications from the previous movie or player item.
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self->_movie && item == self.player.currentItem && !_workspaceController.isWorkspaceClosed) {
            [self refreshSubtitleOverlay];
        }
    });
}

- (void)refreshSubtitleOverlay
{
    if (_movie == nil) return;

    if ([_workspaceController timecodeOverlayVisible] && [[_movie tracksOfMediaType:SMMediaTypeTimeCode] count] > 0) {
        [self ensureTimecodeLabel];
        NSString *timecodeString = [_movie currentTimeCodeString];
        [_timecodeLabel setStringValue:(timecodeString ?: SMTimecodeOverlayPlaceholder)];
        [_timecodeLabel setHidden:NO];
    } else {
        [_timecodeLabel setHidden:YES];
        [_timecodeLabel setStringValue:@""];
    }

    [self ensureSubtitleOverlayView];
    [self updateSubtitleOverlayFrame];
    NSRect videoRect = self.movieBounds;
    if (NSIsEmptyRect(videoRect)) {
        videoRect = self.bounds;
    }
    NSRect overlayVideo = [_subtitleOverlayView convertRect:videoRect fromView:self];
    if (!_subtitleOverlayCache) _subtitleOverlayCache = [[SMSubtitleOverlayCache alloc] init];
    if ([_subtitleOverlayCache updateWithSidecars:_movie.subtitleSidecarTracks time:_movie.currentTime
                                       videoRect:overlayVideo flipped:_subtitleOverlayView.isFlipped
                                   showSubtitles:[_workspaceController subtitleVisible]
                              showClosedCaptions:[_workspaceController closedCaptionVisible]]) {
        [_subtitleOverlayView applyComposition:_subtitleOverlayCache.composition];
    }
}

- (void)showMessage:(NSString *)message
{
    if (message.length == 0) {
        [self clearMessage];
        return;
    }

    [self ensureMessageLabel];
    [self updateMessageOverlayFrame];
    [_messageLabel setStringValue:message];
    [_messageLabel setHidden:NO];
}

- (void)clearMessage
{
    [_messageLabel removeFromSuperview];
    [_messageLabel release];
    _messageLabel = nil;
}

- (void)layout
{
    [super layout];
    [self updatePlayerBackgroundColor];
    [self updateTimecodeOverlayFrame];
    [self updateMessageOverlayFrame];
    [self refreshSubtitleOverlay];

    if (_cropOverlayView != nil) {
        [self layoutCropOverlay];
        [[NSNotificationCenter defaultCenter] postNotificationName:REFRESH_CROP_VALUES object:self];
    }
}

- (void)viewDidEndLiveResize
{
    [super viewDidEndLiveResize];
    if (_cropOverlayView != nil) {
        [self layoutCropOverlay];
        [[NSNotificationCenter defaultCenter] postNotificationName:REFRESH_CROP_VALUES object:self];
        [self setNeedsLayout:YES];
    }
}

#pragma mark -
#pragma mark Player Controls

- (void)stopMovie
{
    [self resetTrackpadScrub];
    [self stopShuttle];
    [[self movie] stop];
    [self updatePlayButtonTitleForRate:0.0f];
}

-(IBAction)setVolume:(id)sender
{
    [[self movie] setVolume:[sender floatValue]];
}

-(void)playerItemDidPlayToEndTime:(NSNotification *)notification
{
    #pragma unused (notification)
    [self stopMovie];
}

-(IBAction)togglePlayPause:(id)sender
{
    #pragma unused (sender)
    float rate = [[self movie] rate];
    SMTimelineLog(@"Timeline playback playerTogglePlayPause begin movie=%@ player=%@ currentItem=%@ itemStatus=%ld rate=%.3f shuttleTimer=%@ buttonTitle=%@",
          [self movie],
          self.player,
          self.player.currentItem,
          (long)self.player.currentItem.status,
          rate,
          _shuttleTimer,
          [_playButton title]);

    if (rate == 1.0f && _shuttleTimer == nil)
        [self stopMovie];
    else
        [self playMovieAtRate:1.0f];
    SMTimelineLog(@"Timeline playback playerTogglePlayPause end movie=%@ player=%@ currentItem=%@ itemStatus=%ld rate=%.3f buttonTitle=%@",
          [self movie],
          self.player,
          self.player.currentItem,
          (long)self.player.currentItem.status,
          [[self movie] rate],
          [_playButton title]);
}

-(IBAction)stepForward:(id)sender
{
    #pragma unused (sender)
    [self stopMovie];
    [[self movie] stepForward];
}

-(IBAction)stepBackward:(id)sender
{
    #pragma unused (sender)
    [self stopMovie];
    [[self movie] stepBackward];
}

-(IBAction)fastForward:(id)sender
{
    #pragma unused (sender)
    [self playMovieAtRate:2.0f];
}

-(IBAction)fastBackward:(id)sender
{
    #pragma unused (sender)
    AVPlayerItem *playerItem = self.movie.player.currentItem;

    if ([playerItem canPlayFastReverse]) {
        [self playMovieAtRate:-2.0f];
    } else if ([playerItem canPlayReverse]) {
        [self playMovieAtRate:-1.0f];
    } else {
        [self startBackwardShuttleWithRate:-2.0f];
    }
}

- (CGSize)cropSourceSize
{
    return NSSizeToCGSize([[_movie attributeForKey:SMMovieNaturalSizeAttribute] sizeValue]);
}

- (SMCropMargins)sourceCropMarginsFromOverlay
{
    if (_cropOverlayView == nil) {
        return SMCropMarginsZero();
    }

    return SMCropMarginsFromOverlayRect(_normalizedCropRect, SMNormalizedVideoBounds, [self cropSourceSize]);
}

- (CGRect)sourceCropRectFromOverlay
{
    return SMCropRectFromMargins([self sourceCropMarginsFromOverlay], [self cropSourceSize]);
}

- (CGRect)cropRect
{
    CGRect movieBounds = NSRectToCGRect(self.movieBounds);
    if (CGRectIsEmpty(movieBounds) || (_cropOverlayView == nil && CGRectEqualToRect(_normalizedCropRect, CGRectZero))) {
        return CGRectZero;
    }

    return CGRectMake(movieBounds.origin.x + _normalizedCropRect.origin.x * movieBounds.size.width,
                      movieBounds.origin.y + _normalizedCropRect.origin.y * movieBounds.size.height,
                      _normalizedCropRect.size.width * movieBounds.size.width,
                      _normalizedCropRect.size.height * movieBounds.size.height);
}

- (void)setCropRect:(CGRect)cropRect
{
    CGRect movieBounds = NSRectToCGRect(self.movieBounds);
    if (!CGRectIsEmpty(movieBounds)) {
        _normalizedCropRect = CGRectMake((cropRect.origin.x - movieBounds.origin.x) / movieBounds.size.width,
                                         (cropRect.origin.y - movieBounds.origin.y) / movieBounds.size.height,
                                         cropRect.size.width / movieBounds.size.width,
                                         cropRect.size.height / movieBounds.size.height);
    }
    [self layoutCropOverlay];
}

- (void)layoutCropOverlay
{
    if (_cropOverlayView == nil) {
        return;
    }

    CGRect movieBounds = NSRectToCGRect(self.movieBounds);
    _cropOverlayView.hidden = CGRectIsEmpty(movieBounds);
    if (_cropOverlayView.hidden) {
        return;
    }

    NSView *container = self.contentOverlayView ?: self;
    if (_cropOverlayView.superview != container) {
        [container addSubview:_cropOverlayView positioned:NSWindowAbove relativeTo:nil];
    }
    _cropOverlayView.frame = [self convertRect:NSRectFromCGRect(movieBounds) toView:container];

    CGRect localCropRect = NSRectToCGRect([self convertRect:NSRectFromCGRect(self.cropRect) toView:_cropOverlayView]);
    CGPathRef outline = CGPathCreateWithRect(localCropRect, NULL);
    CGRect resizeRects[8];
    SMCropResizeRectsForRect(localCropRect, resizeRects);
    CGMutablePathRef handles = CGPathCreateMutable();
    CGPathAddRects(handles, NULL, resizeRects, 8);

    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    CAShapeLayer *cropLayer = _cropOverlayView.shapeLayer;
    if (cropLayer.superlayer != _cropOverlayView.layer) {
        [_cropOverlayView.layer addSublayer:cropLayer];
    }
    cropLayer.frame = NSRectToCGRect(_cropOverlayView.bounds);
    cropLayer.path = outline;
    for (CALayer *sublayer in cropLayer.sublayers) {
        if ([sublayer.name isEqualToString:SMCropHandlesLayerName]) {
            CAShapeLayer *handlesLayer = (CAShapeLayer *)sublayer;
            handlesLayer.frame = cropLayer.bounds;
            handlesLayer.path = handles;
            break;
        }
    }
    [CATransaction commit];

    CGPathRelease(handles);
    CGPathRelease(outline);
}

-(CGSize)minimumSourceCropSize
{
    NSRect movieBounds = self.movieBounds;
    if (NSIsEmptyRect(movieBounds)) {
        return CGSizeZero;
    }

    CGSize naturalSize = [self cropSourceSize];
    return CGSizeMake(MIN(naturalSize.width, MAX(1.0, ceil(SMCropMinimumOverlayExtent * naturalSize.width / NSWidth(movieBounds)))),
                      MIN(naturalSize.height, MAX(1.0, ceil(SMCropMinimumOverlayExtent * naturalSize.height / NSHeight(movieBounds)))));
}

-(CGRect)constrainCropRect:(CGRect)frame
{
    frame.size.width = MAX(frame.size.width, SMCropMinimumOverlayExtent);
    frame.size.height = MAX(frame.size.height, SMCropMinimumOverlayExtent);
    
	CGRect	bounds = NSRectToCGRect(self.movieBounds);
	
	//	constrain the cropRect to the crop layer frame
    if (frame.size.height > bounds.size.height)
        frame.size.height = bounds.size.height;
    
    if (frame.size.width > bounds.size.width)
        frame.size.width = bounds.size.width;

	if (frame.origin.x < bounds.origin.x)
		frame.origin.x = bounds.origin.x;
	
	if (frame.origin.y <  bounds.origin.y)
		frame.origin.y = bounds.origin.y;

	if (frame.origin.x + frame.size.width > bounds.origin.x + bounds.size.width)
		frame.origin.x = bounds.size.width + bounds.origin.x - frame.size.width;
	
	if (frame.origin.y + frame.size.height > bounds.origin.y + bounds.size.height)
		frame.origin.y = bounds.size.height + bounds.origin.y - frame.size.height;

    return (frame);
}

//  mouse dragging cropRect
-(void)dragCropRectToPoint:(NSPoint)point
{
    [[NSCursor closedHandCursor] set];

    NSPoint delta = NSMakePoint(point.x - _dragReferencePoint.x, point.y - _dragReferencePoint.y);
    CGRect frame = _cropDragInitialRect;

    frame.origin.x += delta.x;
    frame.origin.y += delta.y;

	[self setCropRect:[self constrainCropRect:frame]];
		
	[[NSNotificationCenter defaultCenter] postNotificationName:REFRESH_CROP_VALUES object:self];
}

//	mouse dragging of the cropRect has ended
- (void)dragCropRectEndAtPoint:(NSPoint)point
{
    [self dragCropRectToPoint:point];
    _cropDragMode = SMCropDragModeIdle;
    [[NSCursor openHandCursor] set];
    [[NSNotificationCenter defaultCenter] postNotificationName:REFRESH_CROP_VALUES object:self];
}

//	resize cropRect via a drag handle
- (void)resizeCropRectToPoint:(NSPoint)point
{
    double deltaX = round(point.x - _dragReferencePoint.x);
    double deltaY = round(point.y - _dragReferencePoint.y);
    CGRect frame = _cropDragInitialRect;

    switch (_cropDragMode) {
        case SMCropDragModeResizeTopLeft:
            frame.origin.x += deltaX;
            frame.origin.y += deltaY;
            frame.size.width -= deltaX;
            frame.size.height -= deltaY;
            break;
        case SMCropDragModeResizeTop:
            frame.origin.y += deltaY;
            frame.size.height -= deltaY;
            break;
        case SMCropDragModeResizeTopRight:
            frame.size.width += deltaX;
            frame.origin.y += deltaY;
            frame.size.height -= deltaY;
            break;
        case SMCropDragModeResizeLeft:
            frame.origin.x += deltaX;
            frame.size.width -= deltaX;
            break;
        case SMCropDragModeResizeRight:
            frame.size.width += deltaX;
            break;
        case SMCropDragModeResizeBottomLeft:
            frame.origin.x += deltaX;
            frame.size.width -= deltaX;
            frame.size.height += deltaY;
            break;
        case SMCropDragModeResizeBottom:
            frame.size.height += deltaY;
            break;
        case SMCropDragModeResizeBottomRight:
            frame.size.width += deltaX;
            frame.size.height += deltaY;
            break;
        case SMCropDragModeIdle:
        case SMCropDragModeMove:
            break;
    }

    [self setCropRect:[self constrainCropRect:frame]];
	
	[[NSNotificationCenter defaultCenter] postNotificationName:REFRESH_CROP_VALUES object:self];
}

- (void)resizeCropRectEndAtPoint:(NSPoint)point
{
    [self resizeCropRectToPoint:point];
    _cropDragMode = SMCropDragModeIdle;
    [[NSNotificationCenter defaultCenter] postNotificationName:REFRESH_CROP_VALUES object:self];
}

#define PointInRect(p,r) NSPointInRect(p, NSRectFromCGRect(r))

- (SMCropDragMode)resizeModeForPoint:(NSPoint)point
{
    CGRect cropRect = self.cropRect;
    if (CGRectIsEmpty(cropRect)) {
        return SMCropDragModeIdle;
    }
    return SMCropResizeModeForPoint(NSPointToCGPoint(point), cropRect);
}

- (void)updateCursorForPoint:(NSPoint)mouse
{
    if (_cropOverlayView == nil) {
        [[NSCursor arrowCursor] set];
        return;
    }

    switch ([self resizeModeForPoint:mouse]) {
        case SMCropDragModeResizeTopLeft:
        case SMCropDragModeResizeBottomRight:
            [_cursNorthWestSouthEast set];
            break;
        case SMCropDragModeResizeTop:
        case SMCropDragModeResizeBottom:
            [_cursNorthSouth set];
            break;
        case SMCropDragModeResizeTopRight:
        case SMCropDragModeResizeBottomLeft:
            [_cursNorthEastSouthWest set];
            break;
        case SMCropDragModeResizeLeft:
        case SMCropDragModeResizeRight:
            [_cursEastWest set];
            break;
        case SMCropDragModeIdle:
        case SMCropDragModeMove:
            if (PointInRect(mouse, self.cropRect)) {
                [[NSCursor openHandCursor] set];
            } else {
                [[NSCursor arrowCursor] set];
            }
            break;
    }
}

-(void)createCropRect
{
    if (_movie == nil || _cropOverlayView != nil) {
        return;
    }

    _cropOverlayView = [[SMCropOverlayView alloc] initWithFrame:NSZeroRect];
    _normalizedCropRect = SMNormalizedVideoBounds;
    [self layoutCropOverlay];
    [self addObserver:self forKeyPath:@"videoBounds" options:0 context:CropVideoBoundsContext];
    [[NSNotificationCenter defaultCenter] postNotificationName:REFRESH_CROP_VALUES object:self];
}

- (void)removeCropOverlay
{
    if (_cropOverlayView != nil) {
        [self removeObserver:self forKeyPath:@"videoBounds" context:CropVideoBoundsContext];
    }
    [_cropOverlayView removeFromSuperview];
    [_cropOverlayView release];
    _cropOverlayView = nil;
    _normalizedCropRect = CGRectZero;
}

-(void)deleteCropRect
{
    [self removeCropOverlay];

    [[NSCursor arrowCursor] set];
    [[NSNotificationCenter defaultCenter] postNotificationName:REFRESH_CROP_VALUES object:self];
}

#pragma mark -
#pragma mark Mouse Actions
- (void)handleMouseClickWithEvent:(NSEvent *)event
{
    NSEventModifierFlags modifiers = [event modifierFlags];
    if ((modifiers & NSCommandKeyMask) != 0 && _cropOverlayView == nil)
    {
			[self createCropRect];
    }
    else if ((modifiers & NSAlternateKeyMask) != 0)
    {
        [self deleteCropRect];
    }
    
    [[NSNotificationCenter defaultCenter] postNotificationName:REFRESH_CROP_VALUES object:self];
}

#pragma mark -
#pragma mark Drag & Drop
-(NSDragOperation)draggingEntered:(id<NSDraggingInfo>)sender
{
    NSPasteboard *pboard = [sender draggingPasteboard];
    NSDragOperation sourceDragMask  = [sender draggingSourceOperationMask];

    if (PlayerViewDraggedMovieURL(pboard) != nil)
        if (sourceDragMask & NSDragOperationCopy)
            return NSDragOperationCopy;

    return (NSDragOperationNone);
}

-(BOOL)performDragOperation:(id<NSDraggingInfo>)sender
{
    NSPasteboard *pboard = [sender draggingPasteboard];
    NSURL *url = PlayerViewDraggedMovieURL(pboard);
    AppController *controller = (AppController *)NSApp.delegate;
    if (url == nil || ![controller isKindOfClass:AppController.class]) {
        return NO;
    }

    [controller openInputAtURL:url fromWorkspace:self.workspaceController presentErrors:YES completionHandler:nil];
    return YES;
}

#pragma mark -
#pragma mark Overrides

-(BOOL) isFlipped { return (YES); }
-(void) viewWillMoveToWindow:(NSWindow *)newWindow
{
    if (newWindow != self.window && self.window != nil) {
        [self resetTrackpadScrub];
        [self clearFirstResponderIfNeededForWindow:self.window];
    }

    [super viewWillMoveToWindow:newWindow];
}

- (void)updateTrackingAreas
{
    [super updateTrackingAreas];

    if (_trackingArea != nil)
    {
        [self removeTrackingArea:_trackingArea];
        [_trackingArea release];
    }

    _trackingArea = [[NSTrackingArea alloc] initWithRect:self.bounds
                                                 options:(NSTrackingMouseMoved | NSTrackingActiveAlways | NSTrackingInVisibleRect | NSTrackingCursorUpdate)
                                                   owner:self
                                                userInfo:nil];
    [self addTrackingArea:_trackingArea];
}

- (void)mouseMoved:(NSEvent *)theEvent
{
    NSPoint mouse = [self convertPoint:theEvent.locationInWindow fromView:nil];
    [self updateCursorForPoint:mouse];
}

- (void)cursorUpdate:(NSEvent *)event
{
    NSPoint mouse = [self convertPoint:event.locationInWindow fromView:nil];
    [self updateCursorForPoint:mouse];
}

- (NSView *)hitTest:(NSPoint)point
{
    NSPoint localPoint = point;
    if (self.superview != nil) {
        localPoint = [self convertPoint:point fromView:self.superview];
    }

    if (_cropOverlayView != nil) {
        if ([self resizeModeForPoint:localPoint] != SMCropDragModeIdle || PointInRect(localPoint, self.cropRect)) {
            return self;
        }
    }

    return [super hitTest:point];
}

//  route all events to one of the Trackers.
-(BOOL) acceptsFirstMouse:(NSEvent *)theEvent
{
    #pragma unused (theEvent)
    return (YES);
}
-(void)mouseDown:(NSEvent *)event
{
    if (_movie == nil) return;

    [self handleMouseClickWithEvent:event];

    if (_cropOverlayView == nil) {
        [super mouseDown:event];
        return;
    }

    NSPoint mouse = [self convertPoint:event.locationInWindow fromView:nil];
    CGRect cropRect = self.cropRect;
    SMCropDragMode resizeMode = [self resizeModeForPoint:mouse];
    if (resizeMode != SMCropDragModeIdle) {
        _cropDragMode = resizeMode;
        _dragReferencePoint = mouse;
        _cropDragInitialRect = cropRect;
        return;
    }

    if (NSPointInRect(mouse, NSRectFromCGRect(cropRect))) {
        _cropDragMode = SMCropDragModeMove;
        _dragReferencePoint = mouse;
        _cropDragInitialRect = cropRect;
        [[NSCursor closedHandCursor] set];
        return;
    }

    [super mouseDown:event];
}

-(void)mouseDragged:(NSEvent *)event
{
    if (_movie == nil) return;

    NSPoint mouse = [self convertPoint:event.locationInWindow fromView:nil];
    if (_cropDragMode == SMCropDragModeMove) {
        [self dragCropRectToPoint:mouse];
    } else if (_cropDragMode != SMCropDragModeIdle) {
        [self resizeCropRectToPoint:mouse];
    } else {
        [super mouseDragged:event];
    }
}

-(void)mouseUp:(NSEvent *)event
{
    if (_movie == nil) return;

    NSPoint mouse = [self convertPoint:[event locationInWindow] fromView:nil];
    if (_cropDragMode == SMCropDragModeMove) {
        [self dragCropRectEndAtPoint:mouse];
    } else if (_cropDragMode != SMCropDragModeIdle) {
        [self resizeCropRectEndAtPoint:mouse];
    } else {
        [super mouseUp:event];
    }

    _cropDragMode = SMCropDragModeIdle;
    [self updateCursorForPoint:mouse];
}

-(BOOL)acceptsFirstResponder { return (YES); }

-(void)awakeFromNib
{
    [super awakeFromNib];
    [self registerForDraggedTypes:[NSArray arrayWithObjects:NSFilenamesPboardType, NSURLPboardType, nil]];

    self.controlsStyle = AVPlayerViewControlsStyleNone;
    [self ensurePlayerLayer];
    [self updatePlayerBackgroundColor];
    
    _cursEastWest = [[NSCursor alloc]initWithImage:[NSImage imageNamed:@"eastwest.png"] hotSpot:NSMakePoint(8, 0)];
    _cursNorthEastSouthWest = [[NSCursor alloc]initWithImage:[NSImage imageNamed:@"northeastsouthwest.png"] hotSpot:NSMakePoint(8, 0)];
    _cursNorthSouth = [[NSCursor alloc]initWithImage:[NSImage imageNamed:@"northsouth.png"] hotSpot:NSMakePoint(8, 0)];
    _cursNorthWestSouthEast = [[NSCursor alloc]initWithImage:[NSImage imageNamed:@"northwestsoutheast.png"] hotSpot:NSMakePoint(8, 0)];
    
    _shuttleTimer = nil;
    _shuttleRate = 0.0f;
    _cropDragMode = SMCropDragModeIdle;
    
}

-(void)dealloc
{
    [[NSNotificationCenter defaultCenter] removeObserver:self name:AVPlayerItemTimeJumpedNotification object:nil];
    [self.movie setRate:0];
    [[_movie player] removeObserver:self forKeyPath:@"currentItem" context:CurrentPlayerItemContext];
    [self stopObservingPlayerItem];
    [_timecodeLabel release];
    [_subtitleOverlayCache release];
    [_subtitleOverlayView release];
    [_messageLabel release];
    [_playerBackgroundColor release];

    [self removeCropOverlay];

    [_movie release];
    
    [_cursNorthSouth release];
    [_cursEastWest release];
    [_cursNorthWestSouthEast release];
    [_cursNorthEastSouthWest release];

    [self stopShuttle];
    if (_trackingArea != nil)
    {
        [self removeTrackingArea:_trackingArea];
        [_trackingArea release];
    }
    [[NSNotificationCenter defaultCenter] removeObserver:self name:SMMovieDidEndNotification object:nil];

    [super dealloc];
}

@end
