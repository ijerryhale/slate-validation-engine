//
//  AppController.h
//  Slate
//
//  Copyright (c) 2026 Jerry Hale. All rights reserved.
//
//  Proprietary and confidential.
//  This file is part of Slate and is not open source software.
//
//  No license is granted to copy, modify, distribute, sublicense, or use this
//  source code except under a written agreement with the copyright holder.
//  Unauthorized use, disclosure, reproduction, or distribution is prohibited.
//

#import <Cocoa/Cocoa.h>

@class WorkspaceWindowController;

@interface AppController : NSObject <NSApplicationDelegate, NSMenuItemValidation>

@property (nonatomic, readonly) WorkspaceWindowController *workspaceController;

- (void)openInputAtURL:(NSURL *)url
        presentErrors:(BOOL)presentErrors
    completionHandler:(void (^)(WorkspaceWindowController *workspace))completion;
- (void)openInputAtURL:(NSURL *)url
        fromWorkspace:(WorkspaceWindowController *)sourceWorkspace
        presentErrors:(BOOL)presentErrors
    completionHandler:(void (^)(WorkspaceWindowController *workspace))completion;
- (void)openInputAtURL:(NSURL *)url inWorkspace:(WorkspaceWindowController *)workspace;

@end
