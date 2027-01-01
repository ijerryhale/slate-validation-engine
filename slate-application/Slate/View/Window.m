//
//  Window.m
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

#import "Window.h"
#import "../Controller/WorkspaceWindowController.h"
#import "PlayerView.h"
#import "TimelineView.h"

static const NSEventMask SMFullScreenActivityEvents = NSEventMaskMouseMoved
    | NSEventMaskLeftMouseDown | NSEventMaskLeftMouseUp | NSEventMaskLeftMouseDragged
    | NSEventMaskRightMouseDown | NSEventMaskRightMouseUp | NSEventMaskRightMouseDragged
    | NSEventMaskOtherMouseDown | NSEventMaskOtherMouseUp | NSEventMaskOtherMouseDragged
    | NSEventMaskScrollWheel | NSEventMaskKeyDown | NSEventMaskMagnify | NSEventMaskSwipe;

@implementation Window
{
    NSView *_trackpadScrollOwner; // Non-owning. Match against the current app views before dispatch.
}

static BOOL viewIsVisible(NSView *view)
{
    NSView *currentView = view;
    while (currentView != nil) {
        if ([currentView isHidden]) {
            return NO;
        }
        currentView = [currentView superview];
    }

    return YES;
}

static BOOL WindowShouldHandleSpaceForPlayback(NSWindow *window, NSEvent *event)
{
    if (event.type != NSEventTypeKeyDown) {
        return NO;
    }

    if ((event.modifierFlags & NSEventModifierFlagDeviceIndependentFlagsMask) != 0) {
        return NO;
    }

    if (![[event charactersIgnoringModifiers] isEqualToString:@" "]) {
        return NO;
    }

    id firstResponder = [window firstResponder];
    if ([firstResponder isKindOfClass:[NSTextView class]] && [(NSTextView *)firstResponder isEditable]) {
        id editedObject = [(NSTextView *)firstResponder delegate];
        if ([editedObject isKindOfClass:[NSView class]] && viewIsVisible((NSView *)editedObject)) {
            return NO;
        }
    }

    return YES;
}

- (BOOL)makeFirstResponder:(NSResponder *)responder
{
    NSSelectionDirection direction = self.keyViewSelectionDirection;
    if (direction != NSDirectSelection && [responder isKindOfClass:[NSView class]]) {
        PlayerView *playerView = [(WorkspaceWindowController *)self.windowController playerView];
        if (playerView.window == self) {
            // Skip the video canvas and AVKit's internal views during keyboard traversal.
            NSView *candidate = (NSView *)responder;
            while ([candidate isDescendantOf:playerView]) {
                candidate = direction == NSSelectingNext ? candidate.nextValidKeyView : candidate.previousValidKeyView;
                if (candidate == nil || candidate == responder) {
                    return NO;
                }
            }
            responder = candidate;
        }
    }
    return [super makeFirstResponder:responder];
}

- (BOOL)performKeyEquivalent:(NSEvent *)event
{
    if ((self.styleMask & NSWindowStyleMaskFullScreen) != 0 && event.type == NSEventTypeKeyDown) {
        [(WorkspaceWindowController *)self.windowController noteFullScreenActivity];
    }
    if (WindowShouldHandleSpaceForPlayback(self, event)) {
        WorkspaceWindowController *workspace = (WorkspaceWindowController *)self.windowController;
        if ([workspace respondsToSelector:@selector(togglePlayPause:)]) {
            [NSApp sendAction:@selector(togglePlayPause:) to:workspace from:self];
            return YES;
        }
    }

    return [super performKeyEquivalent:event];
}

- (BOOL)routeTrackpadScroll:(NSEvent *)event
{
    NSEventPhase phase = event.phase;
    NSEventPhase momentum = event.momentumPhase;
    if (phase == NSEventPhaseNone && momentum == NSEventPhaseNone) {
        return NO;
    }
    if (_trackpadScrollOwner == nil && phase != NSEventPhaseBegan) {
        return NO;
    }

    WorkspaceWindowController *workspace = (WorkspaceWindowController *)self.windowController;
    PlayerView *playerView = workspace.playerView;
    TimelineView *timelineView = workspace.timelineView;
    if (phase == NSEventPhaseBegan) {
        NSView *contentView = self.contentView;
        NSPoint point = [contentView.superview convertPoint:event.locationInWindow fromView:nil];
        NSView *hitView = [contentView hitTest:point];

        _trackpadScrollOwner = nil;
        if (playerView != nil && [hitView isDescendantOf:playerView]) {
            _trackpadScrollOwner = playerView;
        } else if (hitView == timelineView) {
            _trackpadScrollOwner = [timelineView shouldScrubWithTrackpad] ? (NSView *)playerView : timelineView;
        }
    }

    NSView *owner = _trackpadScrollOwner;
    // Finger lift can be followed by momentum on the same view.
    if (phase == NSEventPhaseMayBegin || phase == NSEventPhaseCancelled
        || momentum == NSEventPhaseCancelled || momentum == NSEventPhaseEnded) {
        _trackpadScrollOwner = nil;
    }
    if (owner == playerView && playerView.window == self) {
        return [playerView handleTrackpadScroll:event];
    }
    if (owner == timelineView && timelineView.window == self) {
        return [timelineView handleTrackpadScroll:event];
    }

    _trackpadScrollOwner = nil;
    return NO;
}

- (void)sendEvent:(NSEvent *)event
{
    if ((self.styleMask & NSWindowStyleMaskFullScreen) != 0
        && (SMFullScreenActivityEvents & NSEventMaskFromType(event.type)) != 0) {
        [(WorkspaceWindowController *)self.windowController noteFullScreenActivity];
    }
    if (event.type == NSEventTypeScrollWheel && event.hasPreciseScrollingDeltas && [self routeTrackpadScroll:event]) {
        return;
    }

    if (event.type == NSEventTypeKeyDown && [self.firstResponder isKindOfClass:[NSView class]]) {
        // The timeline handles its own keys. Give its buttons and slider the same shortcuts.
        NSView *view = [(NSView *)self.firstResponder superview];
        for (; view != nil; view = view.superview) {
            if ([view isKindOfClass:[TimelineView class]]
                && [(TimelineView *)view handleViewportShortcut:event]) {
                return;
            }
        }
    }

    if (WindowShouldHandleSpaceForPlayback(self, event)) {
        WorkspaceWindowController *workspace = (WorkspaceWindowController *)self.windowController;
        if ([workspace respondsToSelector:@selector(togglePlayPause:)]) {
            [NSApp sendAction:@selector(togglePlayPause:) to:workspace from:self];
            return;
        }
    }

    [super sendEvent:event];
}
@end
