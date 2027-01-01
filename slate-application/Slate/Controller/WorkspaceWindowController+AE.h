//
//  WorkspaceWindowController+AE.h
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

#import "WorkspaceWindowController.h"

@interface WorkspaceWindowController (AE)

+ (void)installSlateAppleEventHandlersWithTarget:(id)target selector:(SEL)selector;
+ (void)removeSlateAppleEventHandlers;
+ (NSString *)automationAppleEventHelpText;
- (NSArray *)automationWindowBounds;
- (BOOL)applyAutomationWindowBoundsFromArray:(NSArray *)bounds;
- (NSString *)currentModeAutomationString;
- (BOOL)setModeFromAutomationString:(NSString *)modeName;
- (NSString *)workspaceResponsiveWidthClassCode;

@end
