//
//  SlateReviewDocument.h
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

@class SMMovie;
@class WorkspaceWindowController;

@interface SlateReviewDocument : NSDocument

@property (nonatomic, readonly) WorkspaceWindowController *workspaceController;
@property (nonatomic, readonly) SMMovie *movie;
@property (nonatomic, readonly) NSURL *manifestURL;

+ (NSArray<NSString *> *)movieInputExtensions;
+ (NSArray<NSString *> *)packageInputExtensions;
+ (BOOL)isMovieInputURL:(NSURL *)url;
+ (BOOL)isPackageInputURL:(NSURL *)url;
+ (NSURL *)documentURLForInputURL:(NSURL *)url;
+ (NSURL *)recentURLForInputURL:(NSURL *)url;

- (BOOL)matchesPrimaryMovieURL:(NSURL *)url;
- (BOOL)canOpenPrimaryMovieAtURL:(NSURL *)url;
- (BOOL)loadMovieAtURL:(NSURL *)url error:(NSError **)outError;
- (BOOL)replaceReviewInputAtURL:(NSURL *)url error:(NSError **)outError;
- (void)makeWindowControllersUsingWorkspace:(WorkspaceWindowController *)workspace;
- (void)adoptMovieWorkspaceFromDocument:(SlateReviewDocument *)movieDocument;

@end
