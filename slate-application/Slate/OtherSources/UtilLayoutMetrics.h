//
//  UtilLayoutMetrics.h
//  Slate
//
//  Created by Jerry Hale on 4/25/26.
//  Copyright (c) 2026 Jerry Hale. All rights reserved.
//
//  Proprietary and confidential.
//  This file is part of Slate and is not open source software.
//
//  No license is granted to copy, modify, distribute, sublicense, or use this
//  source code except under a written agreement with the copyright holder.
//  Unauthorized use, disclosure, reproduction, or distribution is prohibited.
//

#ifndef UtilLayoutMetrics_h
#define UtilLayoutMetrics_h

#import <Cocoa/Cocoa.h>
#import <QuartzCore/QuartzCore.h>

typedef NS_ENUM(NSInteger, SMWorkspaceWidthClass) {
    SMWorkspaceWidthClass0 = 0,
    SMWorkspaceWidthClass1 = 1,
    SMWorkspaceWidthClass2 = 2,
};

static inline SMWorkspaceWidthClass SMWorkspaceWidthClassForWidth(CGFloat workspaceWidth)
{
    if (workspaceWidth >= 1280.0) {
        return SMWorkspaceWidthClass2;
    }
    if (workspaceWidth >= 1107.0) {
        return SMWorkspaceWidthClass1;
    }
    return SMWorkspaceWidthClass0;
}

static inline CGFloat SlateWorkspacePrimaryPaneTableAnchorX(void) { return 14.0; }

static inline void SlateApplyWorkspaceTableBorder(NSScrollView *scrollView)
{
    scrollView.borderType = NSLineBorder;
    scrollView.wantsLayer = YES;

    CALayer *border = [CALayer layer];
    border.frame = scrollView.bounds;
    border.autoresizingMask = kCALayerWidthSizable | kCALayerHeightSizable;
    border.zPosition = 1.0;
    border.borderWidth = 1.0;
    border.borderColor = [NSColor colorWithWhite:0.5 alpha:0.55].CGColor;
    [scrollView.layer addSublayer:border];
}

// Shared hard handoff used by Chapter + Track rail choreography near the
// class-2 -> class-1 transition window.
// With <= threshold held to readiness-only, inspector+readiness appears at
// threshold+1 (currently 1295).
static inline CGFloat SlateWorkspaceRailBreakWidthClass2To1(void) { return 1294.0; }
// Keep Chapter/Track top choreography aligned with Package rail baseline.
static inline CGFloat SlateWorkspacePrimaryPaneTableAnchorTopY(void) { return 323.0; }
static inline CGFloat SlateWorkspacePrimaryPaneDesignHeight(void) { return 360.0; }
// Leave room for the scalar fields and a compact poster in the Package pane.
static inline CGFloat SlateWorkspaceMinimumContentHeight(void) { return 224.0; }
// Allow horizontal stretch beyond the class-2 design width so table views can
// surface more content, then freeze and center once that headroom is exhausted.
static inline CGFloat SlateWorkspaceHorizontalExpansionAllowance(void) { return 180.0; }
// Allow bounded vertical growth for dense pane content, then keep centered.
static inline CGFloat SlateWorkspaceVerticalExpansionAllowance(void) { return 200.0; }
static inline NSRect SlateWorkspaceCenteredContentEnvelope(NSRect rootBounds,
                                                           CGFloat designWidth,
                                                           CGFloat designHeight,
                                                           CGFloat extraWidthAllowance,
                                                           CGFloat extraHeightAllowance)
{
    CGFloat maxWidth = MAX(1.0, designWidth + MAX(0.0, extraWidthAllowance));
    CGFloat maxHeight = MAX(1.0, designHeight + MAX(0.0, extraHeightAllowance));
    CGFloat envelopeWidth = MIN(NSWidth(rootBounds), maxWidth);
    CGFloat envelopeHeight = MIN(NSHeight(rootBounds), maxHeight);
    CGFloat originX = NSMinX(rootBounds) + floor((NSWidth(rootBounds) - envelopeWidth) * 0.5);
    CGFloat originY = NSMinY(rootBounds) + floor((NSHeight(rootBounds) - envelopeHeight) * 0.5);
    return NSMakeRect(originX, originY, envelopeWidth, envelopeHeight);
}

#endif /* UtilLayoutMetrics_h */
