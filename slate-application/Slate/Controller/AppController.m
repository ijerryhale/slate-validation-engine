//
//  AppController.m
//  Slate
//
//  Copyright (c) 2026 Jerry Hale. All rights reserved.

#import "AppController.h"

#import "Runtime/SlateRuntimeBridge.h"
#import "Runtime/SlateRuntimeCommandContract.h"
#import "SlateReviewDocument.h"
#import "WorkspaceWindowController.h"
#import "WorkspaceWindowController+AEInternal.h"
#import "WorkspaceWindowController+Package.h"
#import "Movie/SMMovie.h"
#import "WorkspaceWindowController+PaneHost.h"
#import "WorkspaceWindowController+Sidecar.h"
#import "WorkspaceWindowController+SnippetExport.h"
#import "WorkspaceWindowController+Validation.h"

static WorkspaceWindowController *SlateWorkspaceForWindow(NSWindow *window)
{
    while (window.sheetParent != nil) {
        window = window.sheetParent;
    }
    NSWindowController *controller = window.windowController;
    if (!window.visible || window.miniaturized
        || ![controller isKindOfClass:WorkspaceWindowController.class]) {
        return nil;
    }
    WorkspaceWindowController *workspace = (WorkspaceWindowController *)controller;
    return workspace.isWorkspaceClosed ? nil : workspace;
}

@implementation AppController {
    NSMutableSet<WorkspaceWindowController *> *_blankWorkspaces;
    NSString *_workspaceSubtitle;
    NSMutableSet<WorkspaceWindowController *> *_workspacesWithPendingReviewWork;
    BOOL _terminating;
    BOOL _terminationPending;
}

- (WorkspaceWindowController *)workspaceController
{
    if (_terminating) {
        return nil;
    }

    WorkspaceWindowController *workspace = SlateWorkspaceForWindow(NSApp.keyWindow);
    if (workspace == nil) {
        workspace = SlateWorkspaceForWindow(NSApp.mainWindow);
    }
    if (workspace != nil) {
        return workspace;
    }

    // An Apple Event can arrive while another app has keyboard focus.
    for (NSWindow *window in NSApp.orderedWindows) {
        workspace = SlateWorkspaceForWindow(window);
        if (workspace != nil) {
            return workspace;
        }
    }
    return nil;
}

- (NSArray<SlateReviewDocument *> *)reviewDocuments
{
    NSMutableArray *documents = [NSMutableArray array];
    for (NSDocument *document in NSDocumentController.sharedDocumentController.documents) {
        if ([document isKindOfClass:SlateReviewDocument.class]) {
            [documents addObject:document];
        }
    }
    return documents;
}

- (NSArray<WorkspaceWindowController *> *)openWorkspaces
{
    NSMutableArray *workspaces = [NSMutableArray arrayWithArray:_blankWorkspaces.allObjects];
    for (SlateReviewDocument *document in [self reviewDocuments]) {
        WorkspaceWindowController *workspace = document.workspaceController;
        if (workspace != nil) {
            [workspaces addObject:workspace];
        }
    }
    return workspaces;
}

- (void)applicationWillFinishLaunching:(NSNotification *)notification
{
    _blankWorkspaces = [[NSMutableSet alloc] init];
    _workspacesWithPendingReviewWork = [[NSMutableSet alloc] init];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(workspaceReviewWorkDidChange:)
                                                 name:SlateWorkspaceReviewWorkDidChangeNotification object:nil];
    [self installFileMenu];
    [WorkspaceWindowController installWorkspaceMenus];
    [WorkspaceWindowController installSlateAppleEventHandlersWithTarget:self
                                                             selector:@selector(handleSlateAppleEvent:withReplyEvent:)];
}

- (BOOL)applicationShouldOpenUntitledFile:(NSApplication *)application
{
    return !_terminating && self.workspaceController == nil && NSDocumentController.sharedDocumentController.documents.count == 0;
}

- (BOOL)applicationOpenUntitledFile:(NSApplication *)application
{
    [self newReviewWindow:nil];
    return YES;
}

- (void)applicationDidFinishLaunching:(NSNotification *)notification
{
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        @autoreleasepool {
            NSDictionary *status = [SlateRuntimeBridge leaseStatus];
            dispatch_async(dispatch_get_main_queue(), ^{
                NSString *message = [status objectForKey:@"message"] ?: @"Lease status unavailable";
                if ([[status objectForKey:@"app"] boolValue] && ![[status objectForKey:@"package"] boolValue]) {
                    message = [message stringByAppendingFormat:@" · %@", [status objectForKey:@"packageMessage"] ?: @"Package access unavailable"];
                }
                if ([[status objectForKey:@"app"] boolValue] && ![[status objectForKey:@"subtitle"] boolValue]) {
                    message = [message stringByAppendingString:@" · Subtitle validation unavailable"];
                }
                [_workspaceSubtitle release];
                _workspaceSubtitle = [message copy];
                for (WorkspaceWindowController *workspace in [self openWorkspaces]) {
                    if (workspace.isWindowLoaded && !workspace.isWorkspaceClosed) {
                        workspace.window.subtitle = _workspaceSubtitle;
                    }
                }
            });
        }
    });
}

- (BOOL)applicationShouldHandleReopen:(NSApplication *)application hasVisibleWindows:(BOOL)hasVisibleWindows
{
    if (_terminating) {
        return NO;
    }

    if (!hasVisibleWindows) {
        [self newReviewWindow:nil];
    }
    return YES;
}

- (NSApplicationTerminateReply)applicationShouldTerminate:(NSApplication *)application
{
    _terminating = YES;
    for (WorkspaceWindowController *workspace in [self openWorkspaces]) {
        [workspace endReviewSession];
    }
    _terminationPending = _workspacesWithPendingReviewWork.count > 0;
    return _terminationPending ? NSTerminateLater : NSTerminateNow;
}

- (void)workspaceReviewWorkDidChange:(NSNotification *)notification
{
    WorkspaceWindowController *workspace = notification.object;
    if ([workspace hasPendingReviewWork]) {
        [_workspacesWithPendingReviewWork addObject:workspace];
    } else {
        [_workspacesWithPendingReviewWork removeObject:workspace];
    }

    if (_terminationPending && _workspacesWithPendingReviewWork.count == 0) {
        _terminationPending = NO;
        [NSApp replyToApplicationShouldTerminate:YES];
    }
}

- (void)applicationWillTerminate:(NSNotification *)notification
{
    [[NSNotificationCenter defaultCenter] removeObserver:self name:SlateWorkspaceReviewWorkDidChangeNotification object:nil];
    [WorkspaceWindowController removeSlateAppleEventHandlers];
}

- (void)application:(NSApplication *)application openFiles:(NSArray<NSString *> *)filenames
{
    WorkspaceWindowController *sourceWorkspace = self.workspaceController;
    dispatch_group_t openings = dispatch_group_create();
    __block BOOL allOpened = YES;
    for (NSString *filename in filenames) {
        dispatch_group_enter(openings);
        [self openInputAtURL:[NSURL fileURLWithPath:filename] fromWorkspace:sourceWorkspace presentErrors:YES
          completionHandler:^(WorkspaceWindowController *workspace) {
            allOpened = allOpened && workspace != nil;
            dispatch_group_leave(openings);
        }];
    }
    dispatch_group_notify(openings, dispatch_get_main_queue(), ^{
        [application replyToOpenOrPrint:allOpened ? NSApplicationDelegateReplySuccess : NSApplicationDelegateReplyFailure];
    });
    dispatch_release(openings);
}

- (SlateReviewDocument *)packageDocumentForMovieURL:(NSURL *)url
{
    SlateReviewDocument *matchedPackage = nil;
    for (SlateReviewDocument *document in [self reviewDocuments]) {
        if ([document canOpenPrimaryMovieAtURL:url]) {
            if (matchedPackage != nil) {
                // An ambiguous primary belongs in a standalone movie window.
                return nil;
            }
            matchedPackage = document;
        }
    }
    return matchedPackage;
}

- (void)attachOpenMovieToPackage:(SlateReviewDocument *)packageDocument keepingMovieWorkspace:(BOOL)keepMovieWorkspace
{
    NSURL *sharedMovieURL = nil;
    for (SlateReviewDocument *document in [self reviewDocuments]) {
        NSURL *movieURL = document.movie.URL;
        if (document != packageDocument && [packageDocument matchesPrimaryMovieURL:movieURL]) {
            if (!keepMovieWorkspace && document.manifestURL == nil) {
                [packageDocument adoptMovieWorkspaceFromDocument:document];
                return;
            }
            sharedMovieURL = movieURL;
        }
    }

    if (sharedMovieURL != nil) {
        // Each window reviewing the same file needs its own playback state.
        [packageDocument loadMovieAtURL:sharedMovieURL error:NULL];
    }
}

- (void)finishOpeningDocument:(SlateReviewDocument *)document
                     inputURL:(NSURL *)inputURL
             inBlankWorkspace:(WorkspaceWindowController *)blankWorkspace
                        error:(NSError *)error
                presentErrors:(BOOL)presentErrors
            completionHandler:(void (^)(WorkspaceWindowController *workspace))completion
{
    WorkspaceWindowController *workspace = nil;
    if (_terminating) {
        if (document.workspaceController == nil) {
            [document close];
        }
    } else if (document != nil) {
        if (document.workspaceController == nil) {
            [document makeWindowControllersUsingWorkspace:blankWorkspace];
            if (blankWorkspace != nil) {
                [self stopTrackingBlankWorkspace:blankWorkspace];
            }
        }
        [document showWindows];
        workspace = document.workspaceController;
        workspace.window.subtitle = _workspaceSubtitle ?: @"";
        [NSDocumentController.sharedDocumentController noteNewRecentDocumentURL:
            [SlateReviewDocument recentURLForInputURL:inputURL]];
    } else if (presentErrors && error != nil) {
        [NSApp presentError:error];
    }

    if (completion != nil) {
        completion(workspace);
    }
}

- (void)openInputAtURL:(NSURL *)url
        presentErrors:(BOOL)presentErrors
    completionHandler:(void (^)(WorkspaceWindowController *workspace))completion
{
    [self openInputAtURL:url fromWorkspace:self.workspaceController presentErrors:presentErrors
       completionHandler:completion];
}

- (WorkspaceWindowController *)availableBlankWorkspace:(WorkspaceWindowController *)workspace
{
    return workspace != nil && !workspace.isWorkspaceClosed && [_blankWorkspaces containsObject:workspace]
        ? workspace : nil;
}

- (void)openInputAtURL:(NSURL *)url
        fromWorkspace:(WorkspaceWindowController *)sourceWorkspace
        presentErrors:(BOOL)presentErrors
    completionHandler:(void (^)(WorkspaceWindowController *workspace))completion
{
    [self openInputAtURL:url fromWorkspace:sourceWorkspace targeted:NO presentErrors:presentErrors
       completionHandler:completion];
}

- (void)openInputAtURL:(NSURL *)url inWorkspace:(WorkspaceWindowController *)workspace
{
    if (workspace != nil && !workspace.isWorkspaceClosed) {
        [self openInputAtURL:url fromWorkspace:workspace targeted:YES presentErrors:YES completionHandler:nil];
    }
}

- (void)openInputAtURL:(NSURL *)url
        fromWorkspace:(WorkspaceWindowController *)sourceWorkspace
             targeted:(BOOL)targeted
        presentErrors:(BOOL)presentErrors
    completionHandler:(void (^)(WorkspaceWindowController *workspace))completion
{
    if (_terminating) {
        if (completion != nil) {
            completion(nil);
        }
        return;
    }

    BOOL isMovie = [SlateReviewDocument isMovieInputURL:url];
    if (!isMovie && ![SlateReviewDocument isPackageInputURL:url]) {
        NSError *error = [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileReadUnknownError
            userInfo:@{NSLocalizedDescriptionKey: @"Choose a MOV, MP4, Apple delivery package, or package manifest."}];
        [self finishOpeningDocument:nil inputURL:url inBlankWorkspace:nil error:error
                       presentErrors:presentErrors completionHandler:completion];
        return;
    }

    NSURL *documentURL = [SlateReviewDocument documentURLForInputURL:url];
    WorkspaceWindowController *blankWorkspace = [self availableBlankWorkspace:sourceWorkspace];
    SlateReviewDocument *targetDocument = targeted ? sourceWorkspace.document : nil;
    if (targetDocument != nil) {
        NSError *error = nil;
        BOOL opened = [targetDocument replaceReviewInputAtURL:documentURL error:&error];
        [self finishOpeningDocument:opened ? targetDocument : nil inputURL:url inBlankWorkspace:nil error:error
                       presentErrors:presentErrors completionHandler:completion];
        return;
    }

    NSDocumentController *documents = NSDocumentController.sharedDocumentController;
    if (!targeted && isMovie && [documents documentForURL:documentURL] == nil) {
        SlateReviewDocument *packageDocument = [self packageDocumentForMovieURL:documentURL];
        if (packageDocument != nil && (blankWorkspace == nil || packageDocument.movie != nil)) {
            NSError *error = nil;
            BOOL opened = packageDocument.movie != nil || [packageDocument loadMovieAtURL:documentURL error:&error];
            [self finishOpeningDocument:opened ? packageDocument : nil inputURL:url inBlankWorkspace:nil error:error
                           presentErrors:presentErrors completionHandler:completion];
            return;
        }
    }

    [documents openDocumentWithContentsOfURL:documentURL display:NO
        completionHandler:^(NSDocument *document, BOOL alreadyOpen, NSError *error) {
            SlateReviewDocument *review = (SlateReviewDocument *)document;
            if (targeted && (sourceWorkspace.isWorkspaceClosed || sourceWorkspace.document != nil)) {
                if (!alreadyOpen && review.workspaceController == nil) {
                    [review close];
                }
                return;
            }

            WorkspaceWindowController *availableWorkspace = [self availableBlankWorkspace:blankWorkspace];
            if (!targeted && !_terminating && review.manifestURL != nil && review.workspaceController == nil && review.movie == nil) {
                [self attachOpenMovieToPackage:review keepingMovieWorkspace:availableWorkspace != nil];
            }
            [self finishOpeningDocument:review inputURL:url inBlankWorkspace:availableWorkspace error:error
                           presentErrors:presentErrors completionHandler:completion];
        }];
}

#pragma mark - File menu

- (NSMenu *)fileMenu
{
    return [[NSApp.mainMenu itemWithTitle:@"File"] submenu];
}

- (void)installFileMenu
{
    NSMenu *fileMenu = self.fileMenu;
    NSMenuItem *newItem = [[[NSMenuItem alloc] initWithTitle:@"New Window"
                    action:@selector(newReviewWindow:) keyEquivalent:@"n"] autorelease];
    newItem.target = self;
    [fileMenu insertItem:newItem atIndex:0];

    NSMenuItem *closeItem = [[[NSMenuItem alloc] initWithTitle:@"Close"
                     action:@selector(performClose:) keyEquivalent:@"w"] autorelease];
    [fileMenu insertItem:closeItem atIndex:1];
}

- (IBAction)newReviewWindow:(id)sender
{
    if (_terminating) {
        return;
    }

    WorkspaceWindowController *workspace = [[[WorkspaceWindowController alloc] init] autorelease];
    [_blankWorkspaces addObject:workspace];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(blankWorkspaceWillClose:)
                                                 name:NSWindowWillCloseNotification object:workspace.window];
    workspace.window.subtitle = _workspaceSubtitle ?: @"";
    [workspace showWindow:sender];
}

- (void)blankWorkspaceWillClose:(NSNotification *)notification
{
    NSWindow *window = notification.object;
    WorkspaceWindowController *workspace = [[window.windowController retain] autorelease];
    [self stopTrackingBlankWorkspace:workspace];
}

- (void)stopTrackingBlankWorkspace:(WorkspaceWindowController *)workspace
{
    [[NSNotificationCenter defaultCenter] removeObserver:self name:NSWindowWillCloseNotification object:workspace.window];
    [_blankWorkspaces removeObject:workspace];
}

- (BOOL)validateMenuItem:(NSMenuItem *)item
{
    if (item.action == @selector(newReviewWindow:)) {
        return !_terminating;
    }
    if (item.action == @selector(performClose:)) {
        return self.workspaceController != nil;
    }
    if (item.action == @selector(toggleSidecarAutoload:)) {
        item.state = [WorkspaceWindowController sidecarAutoloadEnabled] ? NSControlStateValueOn : NSControlStateValueOff;
        return YES;
    }
    return [self.workspaceController validateMenuItem:item];
}

// AppKit tries the key and main window responders before these delegate actions.
// The delegate covers a visible workspace even when neither window has focus.
- (IBAction)performClose:(id)sender { [self.workspaceController.window performClose:sender]; }
- (IBAction)exportSnippet:(id)sender { [self.workspaceController exportSnippet:sender]; }
- (IBAction)selectBottomPane:(id)sender { [self.workspaceController selectBottomPane:sender]; }
- (IBAction)addReferenceTrack:(id)sender { [self.workspaceController addReferenceTrack:sender]; }
- (IBAction)reloadReferenceTrack:(id)sender { [self.workspaceController reloadReferenceTrack:sender]; }
- (IBAction)deleteTrack:(id)sender { [self.workspaceController deleteTrack:sender]; }
- (IBAction)toggleSubtitles:(id)sender { [self.workspaceController toggleSubtitles:sender]; }
- (IBAction)toggleClosedCaption:(id)sender { [self.workspaceController toggleClosedCaption:sender]; }
- (IBAction)toggleSidecarAutoload:(id)sender { [WorkspaceWindowController toggleSidecarAutoload:sender]; }
- (IBAction)showPackageSummary:(id)sender { [self.workspaceController showPackageSummary:sender]; }
- (IBAction)showValidationReadiness:(id)sender { [self.workspaceController showValidationReadiness:sender]; }

#pragma mark - Apple Events

- (void)openFromAppleEvent:(NSAppleEventDescriptor *)event replyEvent:(NSAppleEventDescriptor *)replyEvent
{
    NSString *path = UtilAEPathFromDescriptor([event paramDescriptorForKeyword:keyDirectObject]);
    if (path.length == 0) {
        SlateOperatorReplyError(replyEvent, kSlateAppleEventOpenPath, paramErr, @"expectedPath",
                                @"Expected file path (string, file URL, alias, or POSIX file).");
        return;
    }
    if (![[NSFileManager defaultManager] fileExistsAtPath:path]) {
        SlateOperatorReplyError(replyEvent, kSlateAppleEventOpenPath, fnfErr, @"pathNotFound",
                                [NSString stringWithFormat:@"Path does not exist: %@", path]);
        return;
    }

    NSAppleEventManager *manager = NSAppleEventManager.sharedAppleEventManager;
    NSAppleEventManagerSuspensionID suspensionID = [manager suspendCurrentAppleEvent];
    if (suspensionID == NULL) {
        SlateOperatorReplyError(replyEvent, kSlateAppleEventOpenPath, errAEEventNotHandled, @"openFailed",
                                @"Slate could not defer the open reply.");
        return;
    }
    [self openInputAtURL:[NSURL fileURLWithPath:path] presentErrors:NO completionHandler:^(WorkspaceWindowController *opened) {
        NSAppleEventDescriptor *reply = [manager replyAppleEventForSuspensionID:suspensionID];
        if (opened != nil) {
            NSDictionary *payload = @{SlateRuntimeCommandKeyPath: path};
            NSDictionary *result = [SlateRuntimeBridge commandResultWithCommand:SlateRuntimeCommandOpenPath
                                                                        payload:payload result:payload];
            SlateOperatorReply(reply, kSlateAppleEventOpenPath, result);
        } else {
            SlateOperatorReplyError(reply, kSlateAppleEventOpenPath, paramErr, @"openFailed",
                                    [NSString stringWithFormat:@"Slate could not open %@.", path]);
        }
        [manager resumeWithSuspensionID:suspensionID];
    }];
}

- (void)handleSlateAppleEvent:(NSAppleEventDescriptor *)event withReplyEvent:(NSAppleEventDescriptor *)replyEvent
{
    switch (event.eventID) {
        case kSlateAppleEventPing:
            SlateOperatorReply(replyEvent, event.eventID, @"pong");
            return;
        case kSlateAppleEventHelp:
            SlateOperatorReply(replyEvent, event.eventID, [WorkspaceWindowController automationAppleEventHelpText]);
            return;
        case kSlateAppleEventOpenPath:
            [self openFromAppleEvent:event replyEvent:replyEvent];
            return;
        default:
            break;
    }

    NSAppleEventDescriptor *direct = [event paramDescriptorForKeyword:keyDirectObject];
    WorkspaceWindowController *workspace = self.workspaceController;
    if (workspace != nil) {
        [workspace dispatchAppleEventWithID:event.eventID directDescriptor:direct replyEvent:replyEvent];
    } else {
        [WorkspaceWindowController replyToAppleEventWithoutWorkspace:event.eventID
                                                   directDescriptor:direct replyEvent:replyEvent];
    }
}

- (void)dealloc
{
    [_blankWorkspaces release];
    [_workspaceSubtitle release];
    [_workspacesWithPendingReviewWork release];
    [super dealloc];
}

@end
