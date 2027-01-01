//
//  WorkspaceWindowController+PaneHost.m
//  Slate
//
//  Copyright (c) 2026 Jerry Hale. All rights reserved.

#import "WorkspaceWindowController+PaneHost.h"

#import "WorkspaceWindowController+Sidecar.h"
#import "WorkspaceWindowController+Status.h"
#import "ChapterViewController.h"
#import "DictionaryKeys.h"
#import "PackageViewController.h"
#import "Runtime/SlatePackageContextContract.h"
#import "Runtime/SlateRuntimeBridge.h"
#import "SplitViewController.h"
#import "TrackViewController.h"

static NSInteger const SMBottomPaneDefaultTag = cntrl_trak;

static BOOL SMIsBottomPaneModeTag(NSInteger tag)
{
    return (tag == cntrl_trak || tag == cntrl_pdata || tag == cntrl_chap);
}

static NSInteger StoredBottomPaneTag(NSUserDefaults *defaults)
{
    if ([defaults objectForKey:BOTTOM_PANE] == nil) {
        return SMBottomPaneDefaultTag;
    }

    NSInteger tag = [defaults integerForKey:BOTTOM_PANE];
    return SMIsBottomPaneModeTag(tag) ? tag : SMBottomPaneDefaultTag;
}

@interface WorkspaceWindowController (PaneHostPrivate)
- (void)attachBottomPaneModeControllerViewIfNeeded:(NSViewController *)controller;
- (void)setBottomPaneVisibilityForTag:(NSInteger)tag;
- (NSDictionary *)modeSwitchContextSnapshotForTag:(NSInteger)tag;
- (NSView *)preferredModeFirstResponderViewForTag:(NSInteger)tag;
- (void)captureModeSwitchContextForTag:(NSInteger)tag;
- (void)restoreModeSwitchContextForTag:(NSInteger)tag;
@end

@implementation WorkspaceWindowController (PaneHost)

- (void)attachBottomPaneModeControllerViewIfNeeded:(NSViewController *)controller
{
    NSView *workspacePaneView = _splitViewController.workspacePaneView;
    if (controller == nil || workspacePaneView == nil) {
        return;
    }

    NSView *modeView = [controller view];
    if (modeView == nil || modeView.superview == workspacePaneView) {
        return;
    }

    modeView.translatesAutoresizingMaskIntoConstraints = YES;
    modeView.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    modeView.frame = workspacePaneView.bounds;
    modeView.hidden = YES;
    [workspacePaneView addSubview:modeView];
}

- (TrackViewController *)ensureTrackViewControllerLoaded
{
    if (_trackViewController == nil) {
        _trackViewController = [[TrackViewController alloc] init];
        _trackViewController.workspaceController = self;
        [self attachBottomPaneModeControllerViewIfNeeded:_trackViewController];

        if (_movie != nil) {
            [_trackViewController refreshTrackData];
            [self syncSidecarVisibilityState];
            [_trackViewController.tracks registerForDraggedTypes:[NSArray arrayWithObjects:NSFilenamesPboardType, nil]];
            if ([[_trackViewController tracks] numberOfRows] > 0) {
                [_trackViewController.tracks selectRowIndexes:[NSIndexSet indexSetWithIndex:0] byExtendingSelection:NO];
            }
        }
    }

    return _trackViewController;
}

- (PackageViewController *)ensurePackageViewControllerLoaded
{
    if (_packageViewController == nil) {
        _packageViewController = [[PackageViewController alloc] init];
        [self attachBottomPaneModeControllerViewIfNeeded:_packageViewController];
        if (_packageContext != nil) {
            [_packageViewController presentPackageSnapshot:[_packageContext objectForKey:SlatePackageContextKeyPackageSnapshot]];
            [_packageViewController.view setNeedsDisplay:YES];
        }
        [_packageViewController applyCanonicalValidationFindings:_packageValidationFindings];
    }

    return _packageViewController;
}

- (ChapterViewController *)ensureChapterViewControllerLoaded
{
    if (_chapterViewController == nil) {
        _chapterViewController = [[ChapterViewController alloc] init];
        _chapterViewController.workspaceController = self;
        [self attachBottomPaneModeControllerViewIfNeeded:_chapterViewController];
        [_chapterViewController setPlayerView:_playerView];
        NSDictionary *chapterSnapshot = [SlateRuntimeBridge chapterSnapshotForPackagePath:_packagePath
                                                                                 movie:_movie
                                                                            hasPackage:(_packageContext != nil)];
        [_chapterViewController applyChapterSnapshot:chapterSnapshot];
    }

    return _chapterViewController;
}

- (IBAction)selectBottomPane:(id)sender
{
    NSUserDefaults *prefs = [NSUserDefaults standardUserDefaults];
    BOOL updateSelection = ![sender isKindOfClass:[NSMatrix class]];
    NSInteger tag;

    if (sender == nil) {
        tag = StoredBottomPaneTag(prefs);
    } else if (updateSelection) {
        tag = [sender tag];
    } else {
        tag = [sender selectedColumn];
    }

    if (!SMIsBottomPaneModeTag(tag)) {
        tag = SMBottomPaneDefaultTag;
        updateSelection = YES;
    }
    if (updateSelection) {
        [_views setState:NSOnState atRow:0 column:tag];
    }
    [prefs setInteger:tag forKey:BOTTOM_PANE];

    NSInteger previousTag = _currentTag;
    BOOL didSwitchMode = (previousTag != tag);
    if (didSwitchMode) {
        [self captureModeSwitchContextForTag:previousTag];
        [self setBottomPaneVisibilityForTag:tag];
        _currentTag = tag;
    }

    [self applyModeWorkspaceResponsiveLayout];
    if (didSwitchMode) {
        [self restoreModeSwitchContextForTag:tag];
        [self.window recalculateKeyViewLoop];
        NSView *preferredResponder = [self preferredModeFirstResponderViewForTag:tag];
        if (preferredResponder != nil && preferredResponder.window == self.window && !preferredResponder.isHiddenOrHasHiddenAncestor
            && !NSIsEmptyRect(preferredResponder.visibleRect)) {
            self.window.initialFirstResponder = preferredResponder;
            [self.window makeFirstResponder:preferredResponder];
        }
    }
    [self refreshBottomPaneStatusGuidance];
}

- (CGFloat)currentWorkspaceResponsiveWidth
{
    NSView *workspaceView = _splitViewController.workspacePaneView;
    if (workspaceView == nil) {
        return NSWidth([self.window contentLayoutRect]);
    }

    return NSWidth([workspaceView bounds]);
}

- (void)setBottomPaneVisibilityForTag:(NSInteger)tag
{
    switch (tag) {
        case cntrl_trak: [self ensureTrackViewControllerLoaded]; break;
        case cntrl_pdata: [self ensurePackageViewControllerLoaded]; break;
        case cntrl_chap: [self ensureChapterViewControllerLoaded]; break;
    }

    if (_trackViewController != nil) {
        [[_trackViewController view] setHidden:(tag != cntrl_trak)];
    }
    if (_packageViewController != nil) {
        [[_packageViewController view] setHidden:(tag != cntrl_pdata)];
    }
    if (_chapterViewController != nil) {
        [[_chapterViewController view] setHidden:(tag != cntrl_chap)];
    }
}

- (NSDictionary *)modeSwitchContextSnapshotForTag:(NSInteger)tag
{
    switch (tag)
    {
        case cntrl_trak:
            return [_trackViewController modeSwitchContextSnapshot];
        case cntrl_pdata:
            return [_packageViewController modeSwitchContextSnapshot];
        case cntrl_chap:
            return [_chapterViewController modeSwitchContextSnapshot];
        default:
            break;
    }

    return nil;
}

- (NSView *)preferredModeFirstResponderViewForTag:(NSInteger)tag
{
    switch (tag)
    {
        case cntrl_trak:
            return [_trackViewController preferredModeFirstResponderView];
        case cntrl_pdata:
            return [_packageViewController preferredModeFirstResponderView];
        case cntrl_chap:
            return [_chapterViewController preferredModeFirstResponderView];
        default:
            break;
    }

    return nil;
}

- (void)captureModeSwitchContextForTag:(NSInteger)tag
{
    if (!SMIsBottomPaneModeTag(tag) || _modeSwitchContextByTag == nil) {
        return;
    }

    NSDictionary *snapshot = [self modeSwitchContextSnapshotForTag:tag];
    if (snapshot != nil) {
        [_modeSwitchContextByTag setObject:snapshot forKey:@(tag)];
    }
}

- (void)restoreModeSwitchContextForTag:(NSInteger)tag
{
    if (!SMIsBottomPaneModeTag(tag) || _modeSwitchContextByTag == nil) {
        return;
    }

    NSDictionary *snapshot = [_modeSwitchContextByTag objectForKey:[NSNumber numberWithInteger:tag]];
    if ([snapshot isKindOfClass:[NSDictionary class]]) {
        switch (tag)
        {
            case cntrl_trak:
                [_trackViewController restoreModeSwitchContextSnapshot:snapshot];
                break;
            case cntrl_pdata:
                [_packageViewController restoreModeSwitchContextSnapshot:snapshot];
                break;
            case cntrl_chap:
                [_chapterViewController restoreModeSwitchContextSnapshot:snapshot];
                break;
            default:
                break;
        }
    }
}

- (void)applyModeWorkspaceResponsiveLayout
{
    CGFloat workspaceWidth = [self currentWorkspaceResponsiveWidth];
    switch (_currentTag) {
        case cntrl_trak: [_trackViewController applyWorkspaceLayoutForWidth:workspaceWidth]; break;
        case cntrl_pdata: [_packageViewController applyWorkspaceLayoutForWidth:workspaceWidth]; break;
        case cntrl_chap: [_chapterViewController applyWorkspaceLayoutForWidth:workspaceWidth]; break;
    }
}

@end
