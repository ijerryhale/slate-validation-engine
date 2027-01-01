//
//  WorkspaceWindowController+Private.h
//  Slate
//
//  Created by Jerry Hale on 3/27/26.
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
#import "WorkspaceWindowController+Timeline.h"
#import "WorkspaceWindowController+AE.h"
#import "WorkspaceWindowController+SnippetExport.h"
#import "WorkspaceWindowController+Crop.h"
#import "WorkspaceWindowController+Sidecar.h"
#import "WorkspaceWindowController+Package.h"
#import "WorkspaceWindowController+Validation.h"
#import "WorkspaceWindowController+PaneHost.h"
#import "WorkspaceWindowController+Status.h"

void SlateScheduleReviewWorkOnMainRunLoop(dispatch_block_t block);
