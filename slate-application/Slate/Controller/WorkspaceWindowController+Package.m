//
//  WorkspaceWindowController+Packages.m
//  Slate
//
//  Copyright (c) 2026 Jerry Hale. All rights reserved.

#import "WorkspaceWindowController+Package.h"
#import "WorkspaceWindowController+Status.h"
#import "WorkspaceWindowController+Crop.h"
#import "WorkspaceWindowController+Validation.h"
#import "SlateReviewDocument.h"

#import "ChapterViewController.h"
#import "PackageViewController.h"
#import "Runtime/SlatePackageContextContract.h"
#import "Runtime/SlateRuntimeBridge.h"

static NSDictionary *SMPackageDictionaryValue(id value)
{
    return [value isKindOfClass:[NSDictionary class]] ? value : [NSDictionary dictionary];
}

static NSString *SMPackageStringValue(id value)
{
    return [value isKindOfClass:[NSString class]] ? value : @"";
}

static BOOL SlatePackageContextHasPackage(NSDictionary *context)
{
    return ([[context objectForKey:SlatePackageContextKeySchemaVersion] isEqualToString:SlatePackageContextSchemaVersion1]
            && [[context objectForKey:SlatePackageContextKeyHasPackage] boolValue]);
}

static NSDictionary *SlatePackageContextPackageSnapshot(NSDictionary *context)
{
    return SMPackageDictionaryValue([context objectForKey:SlatePackageContextKeyPackageSnapshot]);
}

static NSDictionary *SlatePackageContextSummary(NSDictionary *context)
{
    return SMPackageDictionaryValue([context objectForKey:SlatePackageContextKeySummary]);
}

@implementation WorkspaceWindowController (Packages)

- (NSString *)currentPackagePath
{
    return _packagePath;
}

- (IBAction)showPackageSummary:(id)sender
{
    #pragma unused(sender)
    if (_packageContext == nil) {
        [self presentPackageOpenErrorWithTitle:@"No Package"
                               informativeText:@"Open a package JSON or Apple manifest file first to inspect its declared package structure."];
        return;
    }

    [self presentPackageContext:_packageContext];
}

- (void)loadReviewPackageContext:(NSDictionary *)packageContext manifestURL:(NSURL *)manifestURL
{
    [self window];
    [_packageContext release];
    _packageContext = [packageContext retain];
    [_packagePath release];
    _packagePath = [manifestURL.path copy];

    [self clearValidationViewAdapters];
    [self refreshPackageAdaptersFromCurrentContext];
    [self refreshValidationViewAdapters];
    [self refreshBottomPaneStatusGuidance];
}

- (void)refreshPackageAdaptersFromCurrentContext
{
    if (!SlatePackageContextHasPackage(_packageContext)) {
        [_chapterViewController applyChapterSnapshot:[SlateRuntimeBridge chapterSnapshotForPackagePath:nil
                                                                                                 movie:nil
                                                                                            hasPackage:NO]];
        [_packageViewController clearPackagePresentation];
        return;
    }

    NSDictionary *chapterSnapshot = [SlateRuntimeBridge chapterSnapshotForPackagePath:_packagePath
                                                                             movie:_movie
                                                                        hasPackage:YES];
    [_chapterViewController applyChapterSnapshot:chapterSnapshot];
    [self restoreCropOverlayFromPackageContextIfPossible:_packageContext];
    [_packageViewController presentPackageSnapshot:SlatePackageContextPackageSnapshot(_packageContext)];
    [_packageViewController.view setNeedsDisplay:YES];
}

- (void)presentPackageContext:(NSDictionary *)packageContext
{
    if (!SlatePackageContextHasPackage(packageContext)) {
        return;
    }

    NSDictionary *summary = SlatePackageContextSummary(packageContext);
    [self requestValidationReportWithCompletion:^(NSDictionary *validationReport) {
        if (validationReport == nil) {
            return;
        }
        NSMutableString *details = [NSMutableString stringWithString:SMPackageStringValue([summary objectForKey:SlatePackageContextSummaryKeyDetails])];
        [details appendString:@"\n\nReadiness Report:"];
        [details appendFormat:@"\n%@", SMValidationReportAlertTitle(validationReport)];
        NSString *alertDetails = SMValidationReportOperatorText(validationReport);
        if ([alertDetails stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].length > 0) {
            [details appendFormat:@"\n%@", alertDetails];
        }
        NSAlert *alert = [[[NSAlert alloc] init] autorelease];
        [alert addButtonWithTitle:@"OK"];
        [alert setMessageText:SMPackageStringValue([summary objectForKey:SlatePackageContextSummaryKeyTitle])];
        [alert setAccessoryView:SMValidationReportDialogBodyView(details)];
        [alert setAlertStyle:NSInformationalAlertStyle];
        [alert beginSheetModalForWindow:self.window modalDelegate:self didEndSelector:nil contextInfo:nil];
    }];
}

- (void)presentPackageOpenErrorWithTitle:(NSString *)title informativeText:(NSString *)informativeText
{
    NSAlert *alert = [[[NSAlert alloc] init] autorelease];
    [alert addButtonWithTitle:@"OK"];
    [alert setMessageText:title];
    [alert setInformativeText:informativeText ?: @""];
    [alert setAlertStyle:NSWarningAlertStyle];
    [alert beginSheetModalForWindow:self.window modalDelegate:self didEndSelector:nil contextInfo:nil];
}

- (BOOL)packageMatchesMovieAtURL:(NSURL *)url
{
    return [(SlateReviewDocument *)self.document matchesPrimaryMovieURL:url];
}

@end
