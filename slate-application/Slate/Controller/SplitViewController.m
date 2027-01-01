//
//  SplitViewController.m
//  Slate
//
//  Created by Jerry Hale on 3/20/26
//  Copyright (c) 2026 Jerry Hale. All rights reserved.

#import "SplitViewController.h"
#import "UtilInspectorRailContract.h"

static const NSTimeInterval SMFullScreenPlayerExpansionDuration = 10.0;

@implementation SplitViewController
{
    NSView *_fullScreenPlayerHost;
    NSView *_fullScreenControlsFade;
    NSViewAnimation *_fullScreenPlayerExpansion;
    NSView *_viewWithSuppressedFocusRing;
    NSFocusRingType _savedFocusRingType;
}

- (void)attachToWindow:(NSWindow *)window
{
    NSViewController *windowContentController = [[NSViewController alloc] initWithNibName:nil bundle:nil];
    windowContentController.view = window.contentView;
    [windowContentController addChildViewController:self];

    NSViewController *playerController = [[NSViewController alloc] initWithNibName:nil bundle:nil];
    NSViewController *workspaceController = [[NSViewController alloc] initWithNibName:nil bundle:nil];
    playerController.view = _playerPaneView;
    workspaceController.view = _workspacePaneView;
    [_playerPaneView removeFromSuperview];
    [_workspacePaneView removeFromSuperview];
    _playerPaneView.translatesAutoresizingMaskIntoConstraints = NO;
    _workspacePaneView.translatesAutoresizingMaskIntoConstraints = NO;
    _workspacePaneView.clipsToBounds = YES;

    NSSplitView *splitView = self.splitView;
    splitView.vertical = NO;
    splitView.dividerStyle = NSSplitViewDividerStylePaneSplitter;
    splitView.identifier = @"SplitView";

    NSSplitViewItem *player = [NSSplitViewItem splitViewItemWithViewController:playerController];
    player.canCollapse = YES;
    [self addSplitViewItem:player];

    NSSplitViewItem *workspace = [NSSplitViewItem splitViewItemWithViewController:workspaceController];
    workspace.canCollapse = YES;
    workspace.minimumThickness = SlateWorkspaceMinimumContentHeight();
    workspace.maximumThickness = SlateInspectorRailWorkspaceHeightForFullSquare();
    workspace.holdingPriority = NSLayoutPriorityDefaultLow + 1;
    workspace.collapseBehavior = NSSplitViewItemCollapseBehaviorPreferResizingSiblingsWithFixedSplitView;
    [self addSplitViewItem:workspace];
    splitView.autosaveName = @"SLATE_WORKSPACE_SPLIT_VIEW";

    NSView *splitContent = self.view;
    splitContent.translatesAutoresizingMaskIntoConstraints = NO;
    [_splitViewHost addSubview:splitContent];
    [NSLayoutConstraint activateConstraints:@[
        [splitContent.leadingAnchor constraintEqualToAnchor:_splitViewHost.leadingAnchor],
        [splitContent.trailingAnchor constraintEqualToAnchor:_splitViewHost.trailingAnchor],
        [splitContent.topAnchor constraintEqualToAnchor:_splitViewHost.topAnchor],
        [splitContent.bottomAnchor constraintEqualToAnchor:_splitViewHost.bottomAnchor]
    ]];

    window.contentViewController = windowContentController;
    [window.contentView layoutSubtreeIfNeeded];

    _playerViewport.clipsToBounds = YES;
    [self layoutPlayerPane];

    _playerPaneView.postsFrameChangedNotifications = YES;
    _timelineView.postsFrameChangedNotifications = YES;
    NSNotificationCenter *notifications = [NSNotificationCenter defaultCenter];
    [notifications addObserver:self selector:@selector(playerPaneFrameDidChange:)
                          name:NSViewFrameDidChangeNotification object:_playerPaneView];
    if (_timelineView != nil) {
        [notifications addObserver:self selector:@selector(playerPaneFrameDidChange:)
                              name:NSViewFrameDidChangeNotification object:_timelineView];
    }

    [playerController release];
    [workspaceController release];
    [windowContentController release];
}

- (void)layoutPlayerPane
{
    NSView *container = _playerViewport.superview;
    NSView *pane = container.superview;
    if (pane == nil || _timelineView.superview != container) {
        return;
    }

    if (!NSEqualRects(container.frame, pane.bounds)) {
        container.frame = pane.bounds;
    }

    NSRect bounds = container.bounds;
    CGFloat playerTop = NSMaxY(bounds);
    CGFloat playerBottom = MIN(MAX(NSMaxY(_timelineView.frame), NSMinY(bounds)), playerTop);
    NSRect viewportFrame = NSMakeRect(NSMinX(bounds), playerBottom, NSWidth(bounds), playerTop - playerBottom);
    if (!NSEqualRects(_playerViewport.frame, viewportFrame)) {
        _playerViewport.frame = viewportFrame;
    }
}

- (void)playerPaneFrameDidChange:(NSNotification *)notification
{
    #pragma unused (notification)
    [self layoutPlayerPane];
}

- (BOOL)isPlayerFillingWindow
{
    return _fullScreenPlayerHost != nil;
}

- (void)suppressFocusRingInContentView:(NSView *)contentView
{
    NSResponder *responder = contentView.window.firstResponder;
    if (![responder isKindOfClass:NSView.class]) {
        return;
    }

    NSView *view = (NSView *)responder;
    if (![view isDescendantOf:contentView] || view.focusRingType == NSFocusRingTypeNone) {
        return;
    }

    _viewWithSuppressedFocusRing = [view retain];
    _savedFocusRingType = view.focusRingType;
    view.focusRingType = NSFocusRingTypeNone;
    [view setKeyboardFocusRingNeedsDisplayInRect:view.bounds];
}

- (void)restoreFocusRing
{
    _viewWithSuppressedFocusRing.focusRingType = _savedFocusRingType;
    [_viewWithSuppressedFocusRing setKeyboardFocusRingNeedsDisplayInRect:_viewWithSuppressedFocusRing.bounds];
    [_viewWithSuppressedFocusRing release];
    _viewWithSuppressedFocusRing = nil;
}

- (void)stopFullScreenPlayerExpansion
{
    [_fullScreenPlayerExpansion stopAnimation];
    [_fullScreenControlsFade removeFromSuperview];
    _fullScreenControlsFade = nil;
    [_fullScreenPlayerExpansion release];
    _fullScreenPlayerExpansion = nil;
}

- (void)setPlayerFillsWindow:(BOOL)playerFillsWindow
{
    if (playerFillsWindow == self.isPlayerFillingWindow || _playerViewport == nil) {
        return;
    }

    NSView *contentView = _splitViewHost.window.contentView;
    NSView *playerPane = _timelineView.superview;
    if (contentView == nil || playerPane == nil) {
        return;
    }

    // Move the live viewport as a unit so its player, crop, and subtitle overlays stay together.
    [_playerViewport retain];
    if (playerFillsWindow) {
        NSRect startFrame = [_playerViewport convertRect:_playerViewport.bounds toView:contentView];
        NSRect expandedFrame = contentView.bounds;
        BOOL animateExpansion = !NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion
            && !NSIsEmptyRect(startFrame) && !NSEqualRects(startFrame, expandedFrame);

        [self suppressFocusRingInContentView:contentView];
        [_playerViewport removeFromSuperview];
        _fullScreenPlayerHost = [[[NSView alloc] initWithFrame:animateExpansion ? startFrame : expandedFrame] autorelease];
        _fullScreenPlayerHost.wantsLayer = YES;
        _fullScreenPlayerHost.layer.backgroundColor = NSColor.blackColor.CGColor;
        _fullScreenPlayerHost.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
        [contentView addSubview:_fullScreenPlayerHost positioned:NSWindowAbove relativeTo:nil];
        _playerViewport.frame = _fullScreenPlayerHost.bounds;
        [_fullScreenPlayerHost addSubview:_playerViewport];

        if (animateExpansion) {
            // Fade over the controls so they retain their visibility and focus state for the immediate reveal.
            NSRect paneFrame = [playerPane convertRect:playerPane.bounds toView:contentView];
            _fullScreenControlsFade = [[[NSView alloc] initWithFrame:paneFrame] autorelease];
            _fullScreenControlsFade.wantsLayer = YES;
            _fullScreenControlsFade.layer.backgroundColor = NSColor.blackColor.CGColor;
            _fullScreenControlsFade.alphaValue = 0.0;
            [contentView addSubview:_fullScreenControlsFade positioned:NSWindowBelow relativeTo:_fullScreenPlayerHost];

            _fullScreenPlayerExpansion = [[NSViewAnimation alloc] initWithViewAnimations:@[
                @{
                    NSViewAnimationTargetKey: _fullScreenPlayerHost,
                    NSViewAnimationStartFrameKey: [NSValue valueWithRect:startFrame],
                    NSViewAnimationEndFrameKey: [NSValue valueWithRect:expandedFrame],
                },
                @{
                    NSViewAnimationTargetKey: _fullScreenControlsFade,
                    NSViewAnimationEffectKey: NSViewAnimationFadeInEffect,
                },
            ]];
            _fullScreenPlayerExpansion.duration = SMFullScreenPlayerExpansionDuration;
            _fullScreenPlayerExpansion.animationCurve = NSAnimationEaseInOut;
            _fullScreenPlayerExpansion.animationBlockingMode = NSAnimationNonblocking;
            [_fullScreenPlayerExpansion startAnimation];
        }
    } else {
        [self stopFullScreenPlayerExpansion];
        [_playerViewport removeFromSuperview];
        [playerPane addSubview:_playerViewport positioned:NSWindowBelow relativeTo:_timelineView];
        [_fullScreenPlayerHost removeFromSuperview];
        _fullScreenPlayerHost = nil;
        [self layoutPlayerPane];
        [self restoreFocusRing];
    }
    [_playerViewport release];
}

- (IBAction)toggleBtmPane:(id)sender
{
    #pragma unused (sender)
    NSSplitViewItem *workspace = self.splitViewItems.lastObject;
    workspace.collapsed = !workspace.isCollapsed;
}

- (void)dealloc
{
    [self stopFullScreenPlayerExpansion];
    [self restoreFocusRing];
    [[NSNotificationCenter defaultCenter] removeObserver:self name:NSViewFrameDidChangeNotification object:nil];
    [super dealloc];
}

@end
