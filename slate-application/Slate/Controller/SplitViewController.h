//
//  SplitViewController.h
//  Slate
//
//  Created by Jerry Hale on 4/26/26.
//  Copyright (c) 2026 Jerry Hale. All rights reserved.
//
//  Proprietary and confidential.
//  This file is part of Slate and is not open source software.
//
//  No license is granted to copy, modify, distribute, sublicense, or use this
//  source code except under a written agreement with the copyright holder.
//  Unauthorized use, disclosure, reproduction, or distribution is prohibited.
//

@interface SplitViewController : NSSplitViewController
{
    IBOutlet NSView *_splitViewHost;
    IBOutlet NSView *_playerPaneView;
    IBOutlet NSView *_workspacePaneView;
    IBOutlet NSView *_playerViewport;
    IBOutlet NSView *_timelineView;
}

@property (nonatomic, readonly) NSView *playerPaneView;
@property (nonatomic, readonly) NSView *workspacePaneView;
- (void)attachToWindow:(NSWindow *)window;
@property (nonatomic, getter=isPlayerFillingWindow) BOOL playerFillsWindow;
- (IBAction)toggleBtmPane:(id)sender;

@end
