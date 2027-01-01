//
//  TimelineView.m
//  Slate
//
//  Copyright (c) 2026 Jerry Hale. All rights reserved.

#import "TimelineView.h"
#import "TimelineState.h"
#import "TimelineViewportState.h"
#import "TrackpadGestureTracker.h"
#import "../Controller/WorkspaceWindowController+Timeline.h"
#import "../Slate/Timeline/TimelineController.h"
#import "../Slate/Timeline/TimelineGeometry.h"
#import "../Slate/Timeline/TimelineRenderer.h"
#import "../Slate/Timeline/TimelineReadouts.h"
#import <QuartzCore/QuartzCore.h>
#import <math.h>

static NSCursor *TimelineNewRegionCursor(NSString *imageName)
{
    NSImage *image = [NSImage imageNamed:imageName];
    if (image == nil) {
        return nil;
    }
    // The bundled images align the edge brackets and the body center to this point.
    return [[NSCursor alloc] initWithImage:image hotSpot:NSMakePoint(19.0, 11.5)];
}

static NSCursor *TimelineCursorForRegionPart(TimelineRegionPart part)
{
    if (part == TimelineRegionPartNone) { return [NSCursor arrowCursor]; }
    static NSCursor *cursors[TimelineRegionPartRightEdge + 1];
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        cursors[TimelineRegionPartLeftEdge] = TimelineNewRegionCursor(@"snippet-cursor-left.png");
        cursors[TimelineRegionPartBody] = TimelineNewRegionCursor(@"snippet-cursor-body.png");
        cursors[TimelineRegionPartRightEdge] = TimelineNewRegionCursor(@"snippet-cursor-right.png");
    });
    return cursors[part] ?: [NSCursor arrowCursor];
}

@interface TimelineView () <TimelineControllerDelegate>
@end

@implementation TimelineView
{
    TimelineController *_controller;
    TimelineRenderer *_renderer;
    TimelineReadouts *_readouts;
    NSTrackingArea *_regionTrackingArea;
    NSSlider *_horizontalZoomSlider;
    NSImageView *_horizontalZoomIcon;
    NSButton *_catchPlayheadButton;
    NSButton *_revealPlayheadButton;
    NSButton *_markInButton;
    NSButton *_clearRegionButton;
    NSButton *_markOutButton;
    SMTrackpadGestureTracker _trackpadGesture;
    BOOL _didCommonInit;
}

@synthesize timelineState = _timelineState;
@synthesize usableMovie = _usableMovie;

- (void)commonInit
{
    if (_didCommonInit) {
        return;
    }
    _didCommonInit = YES;

    [self setWantsLayer:YES];
    [self setHidden:NO];
    [self setEnabled:YES];
    self.focusRingType = NSFocusRingTypeNone;
    [self installPlayheadControls];
    [self installRegionControls];
    [self installHorizontalZoomControl];
    [self layoutReadoutLabels];
    [self updateReadoutLabels];
    [self updateTimelineLayers];
    [self setNeedsDisplay:YES];
}

- (instancetype)initWithFrame:(NSRect)frameRect
{
    self = [super initWithFrame:frameRect];
    if (self) {
        [self commonInit];
    }
    return self;
}

- (instancetype)initWithCoder:(NSCoder *)coder
{
    self = [super initWithCoder:coder];
    if (self) {
        [self commonInit];
    }
    return self;
}

- (BOOL)isOpaque { return NO; }

- (void)setTimelineState:(TimelineState *)timelineState
{
    if (_timelineState != timelineState) {
        _trackpadGesture.state = SMTrackpadGestureIdle;
    }
    _timelineState = timelineState;
    [self updateTimelineLayers];
    [self updateReadoutLabels];
    [self setNeedsDisplay:YES];
}

- (void)setUsableMovie:(BOOL)usableMovie
{
    if (_usableMovie == usableMovie) return;

    _usableMovie = usableMovie;
    _trackpadGesture.state = SMTrackpadGestureIdle;
    [self updateTimelineLayers];
    [self updateReadoutLabels];
    [self setNeedsDisplay:YES];
}

- (void)layoutReadoutLabels
{
    [self ensureTimelineReadoutsIfNeeded];
    TimelineLayoutSnapshot layout = [self currentLayoutSnapshot];
    [_readouts layoutReadoutLayersForBounds:self.bounds layout:layout];
    [self layoutTimelineControlsForRuler:layout.rulerBandRect];
}

- (void)updateReadoutLabels
{
    [self ensureTimelineReadoutsIfNeeded];
    TimelineLayoutSnapshot layout = [self currentLayoutSnapshot];
    [_readouts updateReadoutValuesForLayout:layout
                                     bounds:[self bounds]
                                  usableMovie:_usableMovie
                         currentTimecodeString:[_timelineState currentTimecodeString]];
    [self updateTimelineControlsForLayout:layout];
}

- (NSButton *)addTimelineButtonWithSymbol:(NSString *)symbol
                                   label:(NSString *)label
                                 toolTip:(NSString *)toolTip
                              buttonType:(NSButtonType)buttonType
                                  target:(id)target
                                  action:(SEL)action
{
    NSImage *image = [NSImage imageWithSystemSymbolName:symbol accessibilityDescription:nil];
    NSButton *button = [NSButton buttonWithImage:image target:target action:action];
    button.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
    [button setButtonType:buttonType];
    button.bezelStyle = NSBezelStyleAccessoryBar;
    button.controlSize = NSControlSizeSmall;
    button.toolTip = toolTip;
    [button setAccessibilityLabel:label];
    [self addSubview:button];
    return button;
}

- (void)installPlayheadControls
{
    _catchPlayheadButton = [[self addTimelineButtonWithSymbol:@"scope"
                                                      label:@"Catch Playhead"
                                                    toolTip:@"Catch Playhead (C)"
                                                 buttonType:NSButtonTypePushOnPushOff
                                                     target:self
                                                     action:@selector(catchPlayheadChanged:)] retain];
    _catchPlayheadButton.autoresizingMask = NSViewMaxXMargin | NSViewMinYMargin;

    _revealPlayheadButton = [[self addTimelineButtonWithSymbol:@"arrow.uturn.backward"
                                                       label:@"Reveal Playhead"
                                                     toolTip:@"Reveal Playhead (R)"
                                                  buttonType:NSButtonTypeMomentaryPushIn
                                                      target:self
                                                      action:@selector(revealPlayhead:)] retain];
    _revealPlayheadButton.autoresizingMask = NSViewMaxXMargin | NSViewMinYMargin;
}

- (void)installRegionControls
{
    _markInButton = [[self addTimelineButtonWithSymbol:@"arrow.left.to.line"
                                               label:@"Mark In"
                                             toolTip:@"Mark In (I)"
                                          buttonType:NSButtonTypeMomentaryPushIn
                                              target:nil
                                              action:@selector(markRegionIn:)] retain];
    _clearRegionButton = [[self addTimelineButtonWithSymbol:@"xmark"
                                                    label:@"Clear Region"
                                                  toolTip:@"Clear Region (Shift+X)"
                                               buttonType:NSButtonTypeMomentaryPushIn
                                                   target:nil
                                                   action:@selector(clearTimelineRegion:)] retain];
    _markOutButton = [[self addTimelineButtonWithSymbol:@"arrow.right.to.line"
                                                label:@"Mark Out"
                                              toolTip:@"Mark Out (O)"
                                           buttonType:NSButtonTypeMomentaryPushIn
                                               target:nil
                                               action:@selector(markRegionOut:)] retain];
}

@synthesize workspaceController = _workspaceController;

- (void)setWorkspaceController:(WorkspaceWindowController *)workspaceController
{
    _workspaceController = workspaceController;
    _markInButton.target = workspaceController;
    _clearRegionButton.target = workspaceController;
    _markOutButton.target = workspaceController;
}

- (void)installHorizontalZoomControl
{
    NSAppearance *appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
    NSAutoresizingMaskOptions autoresizing = NSViewMinXMargin | NSViewMinYMargin;

    _horizontalZoomSlider = [[NSSlider alloc] initWithFrame:NSZeroRect];
    _horizontalZoomSlider.appearance = appearance;
    _horizontalZoomSlider.autoresizingMask = autoresizing;
    _horizontalZoomSlider.controlSize = NSControlSizeMini;
    _horizontalZoomSlider.vertical = NO;
    _horizontalZoomSlider.minValue = 0.0;
    _horizontalZoomSlider.maxValue = 1.0;
    _horizontalZoomSlider.continuous = YES;
    _horizontalZoomSlider.target = self;
    _horizontalZoomSlider.action = @selector(horizontalZoomChanged:);
    _horizontalZoomSlider.toolTip = @"Horizontal timeline zoom (= or + to zoom in, - to zoom out, 0 to fit)";
    [_horizontalZoomSlider setAccessibilityLabel:@"Horizontal timeline zoom"];
    [self addSubview:_horizontalZoomSlider];

    _horizontalZoomIcon = [[NSImageView alloc] initWithFrame:NSZeroRect];
    _horizontalZoomIcon.appearance = appearance;
    _horizontalZoomIcon.autoresizingMask = autoresizing;
    _horizontalZoomIcon.image = [NSImage imageWithSystemSymbolName:@"arrow.left.and.right" accessibilityDescription:nil];
    _horizontalZoomIcon.contentTintColor = [NSColor labelColor];
    [_horizontalZoomIcon setAccessibilityElement:NO];
    [self addSubview:_horizontalZoomIcon];
}

- (void)layoutTimelineControlsForRuler:(NSRect)rulerBandRect
{
    NSRect bounds = self.bounds;
    const CGFloat sliderWidth = 70.0;
    const CGFloat height = 16.0;
    const CGFloat buttonWidth = 24.0;
    const CGFloat buttonStep = buttonWidth + 4.0;
    const CGFloat iconWidth = 18.0;
    const CGFloat iconSpacing = 2.0;
    CGFloat sliderX = NSMaxX(bounds) - sliderWidth - 12.0;
    CGFloat iconX = sliderX - iconSpacing - iconWidth;
    CGFloat y = NSMaxY(bounds) - height - 6.0;
    BOOL aboveRuler = y >= NSMaxY(rulerBandRect);
    BOOL fitsGutter = iconX >= NSMaxX(rulerBandRect) && aboveRuler;

    NSRect catchFrame = NSMakeRect(NSMinX(bounds) + 6.0, y, buttonWidth, height);
    _catchPlayheadButton.frame = catchFrame;
    _catchPlayheadButton.hidden = !aboveRuler || NSMaxX(catchFrame) > NSMinX(rulerBandRect);

    NSRect revealFrame = NSOffsetRect(catchFrame, buttonStep, 0.0);
    _revealPlayheadButton.frame = revealFrame;
    _revealPlayheadButton.hidden = !aboveRuler || NSMaxX(revealFrame) > NSMinX(rulerBandRect);

    NSRect markInFrame = NSMakeRect(NSMinX(catchFrame), NSMinY(bounds) + 4.0, buttonWidth, height);
    NSRect clearFrame = NSOffsetRect(markInFrame, buttonStep, 0.0);
    NSRect markOutFrame = NSOffsetRect(clearFrame, buttonStep, 0.0);
    BOOL fitsRegionRow = NSMaxX(markOutFrame) <= NSMinX(rulerBandRect) && NSMaxY(markInFrame) <= NSMinY(rulerBandRect);
    _markInButton.frame = markInFrame;
    _clearRegionButton.frame = clearFrame;
    _markOutButton.frame = markOutFrame;
    _markInButton.hidden = !fitsRegionRow;
    _clearRegionButton.hidden = !fitsRegionRow;
    _markOutButton.hidden = !fitsRegionRow;

    _horizontalZoomSlider.frame = NSMakeRect(sliderX, y, sliderWidth, height);
    _horizontalZoomIcon.frame = NSMakeRect(iconX, y, iconWidth, height);
    _horizontalZoomSlider.hidden = !fitsGutter;
    _horizontalZoomIcon.hidden = !fitsGutter;
}

- (void)updateTimelineControlsForLayout:(TimelineLayoutSnapshot)layout
{
    TimelineViewportState *viewport = _timelineState.viewport;
    BOOL hasTimeline = _usableMovie && viewport != nil;
    _catchPlayheadButton.enabled = hasTimeline;
    _revealPlayheadButton.enabled = hasTimeline && !TimelinePlayheadIsInViewport(layout);
    BOOL canMarkRegion = hasTimeline && [_markInButton.target canMarkTimelineRegion];
    _markInButton.enabled = canMarkRegion;
    _markOutButton.enabled = canMarkRegion;
    _clearRegionButton.enabled = hasTimeline && _clearRegionButton.target != nil && _timelineState.hasRegionMarks;

    NSControlStateValue catchState = viewport.isCatchPlayheadEnabled ? NSControlStateValueOn : NSControlStateValueOff;
    if (_catchPlayheadButton.state != catchState) {
        _catchPlayheadButton.state = catchState;
    }

    BOOL enabled = _usableMovie && [viewport canZoomHorizontally];
    _horizontalZoomSlider.enabled = enabled;
    _horizontalZoomIcon.alphaValue = enabled ? 1.0 : 0.5;
    double zoom = viewport.horizontalZoomValue;
    if (fabs(_horizontalZoomSlider.doubleValue - zoom) > 0.000001) {
        _horizontalZoomSlider.doubleValue = zoom;
    }
}

- (void)catchPlayheadChanged:(NSButton *)sender
{
    [_timelineState.viewport setCatchPlayheadEnabled:(sender.state == NSControlStateValueOn)
                                        playheadTime:_timelineState.currentTime];
    [self syncFromTimelineState];
}

- (void)revealPlayhead:(NSButton *)sender
{
    #pragma unused(sender)
    [_timelineState.viewport revealPlayheadAtTime:_timelineState.currentTime];
    [self syncFromTimelineState];
}

- (void)horizontalZoomChanged:(NSSlider *)sender
{
    [self applyHorizontalZoomValue:sender.doubleValue];
}

- (void)applyHorizontalZoomValue:(double)value
{
    TimelineViewportState *viewport = _timelineState.viewport;
    if (!_usableMovie || ![viewport canZoomHorizontally]) {
        return;
    }

    [viewport setHorizontalZoomValue:value aroundTime:_timelineState.currentTime];
    [self syncFromTimelineState];
}

- (void)updatePlayheadReadoutPosition
{
    [self ensureTimelineReadoutsIfNeeded];
    TimelineLayoutSnapshot layout = [self currentLayoutSnapshot];
    [_readouts updateCurrentTimePositionForBounds:[self bounds]
                                           layout:layout
                                    playheadCenterX:TimelinePlayheadCenterX(layout)];
}

- (void)syncFromTimelineState
{
    [self updateTimelineLayers];
    [self updateReadoutLabels];
    [self setNeedsDisplay:YES];
    [self displayIfNeeded];
}

- (void)layout
{
    [super layout];
    [self layoutReadoutLabels];
    [self updateTimelineLayers];
    [self updatePlayheadReadoutPosition];
}

- (void)dealloc
{
    if (_regionTrackingArea != nil) {
        [self removeTrackingArea:_regionTrackingArea];
        [_regionTrackingArea release];
    }
    [_controller release];
    [_renderer release];
    [_readouts release];
    [_horizontalZoomSlider release];
    [_horizontalZoomIcon release];
    [_catchPlayheadButton release];
    [_revealPlayheadButton release];
    [_markInButton release];
    [_clearRegionButton release];
    [_markOutButton release];

    [super dealloc];
}

- (TimelineLayoutSnapshot)currentLayoutSnapshot
{
    TimelineViewportState *viewport = _timelineState.viewport;
    CGFloat sideReadoutWidth = [_readouts gutterLabelWidth];
    CGFloat contentTopInset = [_readouts contentTopInset];
    return TimelineMakeLayoutSnapshot(self.bounds,
                                      _timelineState.duration,
                                      viewport.visibleStartTime,
                                      viewport.visibleDuration,
                                      _timelineState.currentTime,
                                      _timelineState.frameRate,
                                      _timelineState.selectionStart,
                                      _timelineState.selectionEnd,
                                      sideReadoutWidth,
                                      contentTopInset);
}

- (void)ensureTimelineRendererIfNeeded
{
    if (_renderer == nil) {
        _renderer = [[TimelineRenderer alloc] init];
    }

    [_renderer attachToHostLayer:[self layer]];
}

- (void)ensureTimelineControllerIfNeeded
{
    if (_controller == nil) {
        _controller = [[TimelineController alloc] init];
        [_controller setDelegate:self];
    }
}

- (void)ensureTimelineReadoutsIfNeeded
{
    if (_readouts == nil) {
        _readouts = [[TimelineReadouts alloc] init];
    }

    [_readouts attachToHostLayer:[self layer]];
}

- (void)updateTimelineLayers
{
    [self ensureTimelineRendererIfNeeded];
    TimelineLayoutSnapshot layout = [self currentLayoutSnapshot];
    TimelineAssertLayoutIntegrity(layout);
    [_renderer updatePassiveLayersForBounds:[self bounds]
                                     layout:layout
                                 usableMovie:_usableMovie];
    [self updateActiveMarkerLayersForLayout:layout];
}

- (void)updateActiveMarkerLayersForLayout:(TimelineLayoutSnapshot)layout
{
    [self ensureTimelineControllerIfNeeded];
    [_renderer updatePlayheadLayersForLayout:layout
                             playheadDragging:[_controller isPlayheadDragging]
                                  usableMovie:_usableMovie];
}

- (void)updatePlayheadTime:(NSTimeInterval)time
{
    [_workspaceController setMovieCurrentTime:time];
    [self ensureTimelineRendererIfNeeded];
    [self updateActiveMarkerLayersForLayout:[self currentLayoutSnapshot]];
    [self updatePlayheadReadoutPosition];
    [_workspaceController syncTimelinePresentationFromState];
}

- (BOOL)acceptsFirstMouse:(NSEvent *)event
{
    #pragma unused(event)
    return YES;
}

- (BOOL)acceptsFirstResponder
{
    return _usableMovie;
}

- (BOOL)canBecomeKeyView
{
    return self.acceptsFirstResponder && !self.isHiddenOrHasHiddenAncestor && !NSIsEmptyRect(self.visibleRect);
}

- (BOOL)mouseDownCanMoveWindow
{
    return NO;
}

- (NSView *)hitTest:(NSPoint)point
{
    [self ensureTimelineControllerIfNeeded];
    NSPoint localPoint = [self convertPoint:point fromView:[self superview]];
    BOOL pointInsideControl = NO;
    if (!self.hidden) {
        NSView *controlHit = [_catchPlayheadButton hitTest:localPoint]
            ?: [_revealPlayheadButton hitTest:localPoint]
            ?: [_markInButton hitTest:localPoint]
            ?: [_clearRegionButton hitTest:localPoint]
            ?: [_markOutButton hitTest:localPoint]
            ?: [_horizontalZoomSlider hitTest:localPoint];
        if (controlHit != nil) {
            return controlHit;
        }
        pointInsideControl = [_controller isPointInInteractiveRegion:localPoint
                                                                       bounds:self.bounds
                                                                       layout:[self currentLayoutSnapshot]];
    }

    if (!pointInsideControl) {
        SMTimelineLog(@"Timeline hitTest miss point=%@ localPoint=%@ hidden=%d bounds=%@",
              NSStringFromPoint(point),
              NSStringFromPoint(localPoint),
              self.hidden,
              NSStringFromRect(self.bounds));
        return nil;
    }

    SMTimelineLog(@"Timeline hitTest self point=%@ localPoint=%@ bounds=%@",
                  NSStringFromPoint(point),
                  NSStringFromPoint(localPoint),
                  NSStringFromRect(self.bounds));
    return self;
}

- (void)updateTrackingAreas
{
    [super updateTrackingAreas];
    if (_regionTrackingArea == nil) {
        _regionTrackingArea = [[NSTrackingArea alloc] initWithRect:NSZeroRect
                                                         options:(NSTrackingInVisibleRect | NSTrackingActiveInKeyWindow
                                                                  | NSTrackingMouseMoved | NSTrackingMouseEnteredAndExited
                                                                  | NSTrackingCursorUpdate | NSTrackingEnabledDuringMouseDrag)
                                                           owner:self
                                                        userInfo:nil];
        [self addTrackingArea:_regionTrackingArea];
    }
}

- (void)updateRegionCursorAtPoint:(NSPoint)point
{
    TimelineRegionPart part = _controller.activeRegionPart;
    if (part == TimelineRegionPartNone && _usableMovie) {
        part = TimelineRegionPartAtPoint(point, [self currentLayoutSnapshot]);
    }
    [TimelineCursorForRegionPart(part) set];
}

- (void)mouseEntered:(NSEvent *)event
{
    [self mouseMoved:event];
}

- (void)mouseMoved:(NSEvent *)event
{
    [self updateRegionCursorAtPoint:[self convertPoint:event.locationInWindow fromView:nil]];
}

- (void)cursorUpdate:(NSEvent *)event
{
    [self mouseMoved:event];
}

- (void)mouseExited:(NSEvent *)event
{
    #pragma unused(event)
    [TimelineCursorForRegionPart(_controller.activeRegionPart) set];
}

- (void)mouseDown:(NSEvent *)event
{
    if (_usableMovie) {
        [self.window makeFirstResponder:self];
    }
    [self ensureTimelineControllerIfNeeded];
    NSPoint point = [self convertPoint:[event locationInWindow] fromView:nil];
    SMTimelineLog(@"Timeline mouseDown: point=%@", NSStringFromPoint(point));
    [_controller handleMouseDownAtPoint:point
                                         layout:[self currentLayoutSnapshot]
                               hasTimelineState:(_timelineState != nil)];
    [self updateRegionCursorAtPoint:point];
}

- (void)mouseDragged:(NSEvent *)event
{
    [self ensureTimelineControllerIfNeeded];
    NSPoint point = [self convertPoint:[event locationInWindow] fromView:nil];
    SMTimelineLog(@"Timeline mouseDragged: point=%@", NSStringFromPoint(point));
    [_controller handleMouseDraggedAtPoint:point
                                            layout:[self currentLayoutSnapshot]
                                  hasTimelineState:(_timelineState != nil)];
    [self updateRegionCursorAtPoint:point];
}

- (void)mouseUp:(NSEvent *)event
{
    [self ensureTimelineControllerIfNeeded];
    SMTimelineLog(@"Timeline mouseUp:");
    [_controller handleMouseUp];
    [self updateRegionCursorAtPoint:[self convertPoint:event.locationInWindow fromView:nil]];
}

- (BOOL)shouldScrubWithTrackpad
{
    TimelineViewportState *viewport = _timelineState.viewport;
    return _usableMovie && viewport != nil && ![viewport canPanHorizontally];
}

- (BOOL)panTimelineForScrollDeltaX:(CGFloat)deltaX
{
    TimelineViewportState *viewport = _timelineState.viewport;
    if (!_usableMovie || ![viewport canPanHorizontally]) {
        return NO;
    }

    TimelineLayoutSnapshot layout = [self currentLayoutSnapshot];
    CGFloat rulerWidth = NSWidth(layout.rulerBandRect);
    if (rulerWidth <= 0.0) {
        return NO;
    }

    NSTimeInterval offset = -deltaX * (viewport.visibleDuration / rulerWidth);
    [self panTimelineByTimeOffset:offset];
    return YES;
}

- (BOOL)handleTrackpadScroll:(NSEvent *)event
{
    BOOL enabled = _usableMovie && !self.isHiddenOrHasHiddenAncestor;
    SMTrackpadGestureUpdate update = SMTrackpadGestureTrackerUpdate(&_trackpadGesture, event, enabled);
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

    BOOL startingPan = update == SMTrackpadGestureStart;
    if (startingPan) {
        _trackpadGesture.state = SMTrackpadGestureActive;
    }
    BOOL panHandled = [self panTimelineForScrollDeltaX:deltaX];
    if (startingPan && !panHandled) {
        _trackpadGesture.state = SMTrackpadGestureIdle;
        return NO;
    }
    return YES;
}

- (void)scrollWheel:(NSEvent *)event
{
    if (event.hasPreciseScrollingDeltas && event.phase == NSEventPhaseNone && event.momentumPhase == NSEventPhaseNone) {
        CGFloat deltaX = event.scrollingDeltaX;
        if (fabs(deltaX) > fabs(event.scrollingDeltaY) && [self panTimelineForScrollDeltaX:deltaX]) {
            return;
        }
    }
    [super scrollWheel:event];
}

- (void)panTimelineByTimeOffset:(NSTimeInterval)offset
{
    if ([_timelineState.viewport panByTimeOffset:offset]) {
        [self syncFromTimelineState];
    }
}

- (BOOL)handleViewportShortcut:(NSEvent *)event
{
    if (!_usableMovie || _timelineState.viewport == nil || self.isHiddenOrHasHiddenAncestor) {
        return NO;
    }

    NSString *characters = [event charactersIgnoringModifiers];
    if ([characters length] == 0) {
        return NO;
    }

    NSEventModifierFlags flags = event.modifierFlags & NSEventModifierFlagDeviceIndependentFlagsMask;
    NSEventModifierFlags shortcutModifiers = NSEventModifierFlagCommand | NSEventModifierFlagControl
        | NSEventModifierFlagOption | NSEventModifierFlagFunction;
    if ((flags & shortcutModifiers) == 0) {
        NSString *typedCharacters = event.characters;
        BOOL zoomIn = [typedCharacters isEqualToString:@"="] || [typedCharacters isEqualToString:@"+"];
        // Shift can turn the minus key into an underscore.
        BOOL zoomOut = [typedCharacters isEqualToString:@"-"]
            || ((flags & NSEventModifierFlagShift) != 0
                && [[event charactersByApplyingModifiers:(flags & ~NSEventModifierFlagShift)] isEqualToString:@"-"]);
        if (zoomIn || zoomOut) {
            const double zoomStep = 0.1;
            double zoom = _timelineState.viewport.horizontalZoomValue;
            double nextZoom = MIN(MAX(zoom + (zoomIn ? zoomStep : -zoomStep), 0.0), 1.0);
            if (nextZoom < 0.000001 || nextZoom > 1.0 - 0.000001) {
                nextZoom = round(nextZoom);
            }
            if (nextZoom != zoom) {
                [self applyHorizontalZoomValue:nextZoom];
            }
            return YES;
        }
    }

    NSButton *shortcutButton = nil;
    if ((flags & (shortcutModifiers | NSEventModifierFlagShift)) == 0) {
        if ([characters caseInsensitiveCompare:@"c"] == NSOrderedSame) {
            shortcutButton = _catchPlayheadButton;
        } else if ([characters caseInsensitiveCompare:@"r"] == NSOrderedSame) {
            shortcutButton = _revealPlayheadButton;
        } else if ([characters caseInsensitiveCompare:@"i"] == NSOrderedSame) {
            shortcutButton = _markInButton;
        } else if ([characters caseInsensitiveCompare:@"o"] == NSOrderedSame) {
            shortcutButton = _markOutButton;
        } else if ([event.characters isEqualToString:@"0"]) {
            if (!event.isARepeat) {
                [self applyHorizontalZoomValue:0.0];
            }
            return YES;
        }
    } else if ((flags & (shortcutModifiers | NSEventModifierFlagShift)) == NSEventModifierFlagShift
               && [characters caseInsensitiveCompare:@"x"] == NSOrderedSame) {
        shortcutButton = _clearRegionButton;
    }
    if (shortcutButton != nil) {
        if (!event.isARepeat && shortcutButton.enabled) {
            [shortcutButton performClick:nil];
        }
        return YES;
    }

    NSEventModifierFlags arrowModifiers = NSEventModifierFlagOption | NSEventModifierFlagShift
        | NSEventModifierFlagCommand | NSEventModifierFlagControl;
    unichar character = [characters characterAtIndex:0];
    if ((flags & arrowModifiers) == NSEventModifierFlagOption
        && (character == NSLeftArrowFunctionKey || character == NSRightArrowFunctionKey)) {
        NSTimeInterval panDistance = _timelineState.viewport.visibleDuration / 4.0;
        [self panTimelineByTimeOffset:(character == NSLeftArrowFunctionKey ? -panDistance : panDistance)];
        return YES;
    }
    return NO;
}

- (void)keyDown:(NSEvent *)event
{
    if ([self handleViewportShortcut:event]) {
        return;
    }

    NSString *characters = event.charactersIgnoringModifiers;
    unichar character = characters.length == 1 ? [characters characterAtIndex:0] : 0;
    BOOL isLeftArrow = character == NSLeftArrowFunctionKey;
    BOOL isRightArrow = character == NSRightArrowFunctionKey;
    NSEventModifierFlags flags = event.modifierFlags;
    NSEventModifierFlags otherModifiers = NSEventModifierFlagOption | NSEventModifierFlagCommand
        | NSEventModifierFlagControl;
    if ((!isLeftArrow && !isRightArrow) || (flags & otherModifiers) != 0) {
        [super keyDown:event];
        return;
    }

    if (_timelineState == nil || !_usableMovie) {
        NSBeep();
        return;
    }

    double frameRate = [_workspaceController movieFrameRate];
    if (!isfinite(frameRate) || frameRate <= 0.0) {
        frameRate = 24.0;
    }

    NSTimeInterval step = 1.0 / frameRate;
    if ((flags & NSEventModifierFlagShift) == NSEventModifierFlagShift) {
        step *= 10.0;
    }

    NSTimeInterval duration = MAX([_timelineState duration], 0.0);
    NSTimeInterval currentTime = [_timelineState currentTime];
    NSTimeInterval nextTime = currentTime + (isRightArrow ? step : -step);
    nextTime = MAX(0.0, MIN(duration, nextTime));
    [self updatePlayheadTime:nextTime];
}

- (void)timelineControllerBeginScrubSession:(TimelineController *)controller
{
    #pragma unused(controller)
    TimelineLayoutSnapshot layout = [self currentLayoutSnapshot];
    SMTimelineLog(@"Timeline playhead mouseDown cap=%@ stem=%@ visual=%@ hit=%@",
                  NSStringFromRect(TimelinePlayheadCapRect(layout)),
                  NSStringFromRect(TimelinePlayheadStemRect(layout)),
                  NSStringFromRect(TimelinePlayheadVisualRect(layout)),
                  NSStringFromRect(TimelinePlayheadHitRect(layout)));
    SMTimelineLog(@"Timeline playhead layers %@", [_renderer playheadLayerDebugString]);
    [_workspaceController beginTimelineScrubSession];
}

- (void)timelineControllerSeekImmediatelyToTime:(TimelineController *)controller time:(NSTimeInterval)time
{
    #pragma unused(controller)
    [_workspaceController seekTimelineImmediatelyToTime:time];
}

- (void)timelineControllerUpdatePlayheadToTime:(TimelineController *)controller time:(NSTimeInterval)time
{
    #pragma unused(controller)
    [self updatePlayheadTime:time];
}

- (void)timelineControllerEndScrubSession:(TimelineController *)controller
{
    #pragma unused(controller)
    [_workspaceController endTimelineScrubSession];
}

- (void)timelineControllerSyncFromState:(TimelineController *)controller
{
    #pragma unused(controller)
    [self syncFromTimelineState];
}

- (CMTimeRange)timelineControllerRegionRange:(TimelineController *)controller
{
    #pragma unused(controller)
    return _timelineState.regionRange;
}

- (CMTime)timelineController:(TimelineController *)controller
         resizeRegionToTime:(NSTimeInterval)time
              fixedBoundary:(CMTime)fixedBoundary
{
    #pragma unused(controller)
    return [_workspaceController resizeTimelineRegionToTime:time fixedBoundary:fixedBoundary];
}

- (void)timelineController:(TimelineController *)controller
          moveRegionToTime:(NSTimeInterval)time
                  duration:(CMTime)duration
{
    #pragma unused(controller)
    [_workspaceController moveTimelineRegionToTime:time duration:duration];
}

- (void)drawRect:(NSRect)dirtyRect
{
    #pragma unused(dirtyRect)
}

@end
