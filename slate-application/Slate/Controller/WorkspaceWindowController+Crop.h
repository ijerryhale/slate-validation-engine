//
//  WorkspaceWindowController+Crop.h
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

#import "WorkspaceWindowController.h"
#import "MediaSupport/SMCropGeometry.h"

@interface WorkspaceWindowController (Crop) <NSTextFieldDelegate>

- (void)configureCropModeControl;
- (IBAction)selectCropMode:(NSSegmentedControl *)sender;
- (SMCropMargins)currentOverlayCropMargins;
- (void)showCropOverlayWithSourceMargins:(SMCropMargins)margins;
- (void)restoreCropOverlayFromPackageContextIfPossible:(NSDictionary *)packageContext;
- (void)refreshCropValues:(NSNotification *)notif;

@end
