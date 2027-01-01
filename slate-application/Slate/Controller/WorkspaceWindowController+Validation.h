//
//  WorkspaceWindowController+Validation.h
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

NSString *SMValidationReportAlertTitle(NSDictionary *report);
NSString *SMValidationReportOperatorText(NSDictionary *report);
NSView *SMValidationReportDialogBodyView(NSString *text);

@interface WorkspaceWindowController (Validation)

- (void)requestValidationReportWithCompletion:(void (^)(NSDictionary *report))completion;
- (void)clearValidationViewAdapters;
- (void)refreshValidationViewAdapters;
- (IBAction)showValidationReadiness:(id)sender;

@end
