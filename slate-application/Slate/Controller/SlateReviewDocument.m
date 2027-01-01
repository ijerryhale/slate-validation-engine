//
//  SlateReviewDocument.m
//  Slate
//
//  Copyright (c) 2026 Jerry Hale. All rights reserved.

#import "SlateReviewDocument.h"

#import "Movie/SMMovie.h"
#import "Runtime/SlatePackageContextContract.h"
#import "Runtime/SlateRuntimeBridge.h"
#import "WorkspaceWindowController.h"
#import "WorkspaceWindowController+Package.h"
#import <sys/stat.h>

static NSString *SlatePackageContextString(id value)
{
    return [value isKindOfClass:NSString.class] ? value : nil;
}

static NSURL *SlateContainingPackageURL(NSURL *manifestURL)
{
    NSURL *directory = manifestURL.URLByDeletingLastPathComponent;
    if ([manifestURL.lastPathComponent.lowercaseString isEqualToString:@"metadata.xml"]
        && [directory.pathExtension.lowercaseString isEqualToString:@"itmsp"]) {
        return directory;
    }
    return nil;
}

static BOOL SlateURLsReferToSameFile(NSURL *left, NSURL *right)
{
    left = left.URLByResolvingSymlinksInPath.URLByStandardizingPath;
    right = right.URLByResolvingSymlinksInPath.URLByStandardizingPath;
    if ([left.path isEqualToString:right.path]) {
        return YES;
    }

    struct stat leftStat, rightStat;
    return stat(left.fileSystemRepresentation, &leftStat) == 0
        && stat(right.fileSystemRepresentation, &rightStat) == 0
        && leftStat.st_dev == rightStat.st_dev && leftStat.st_ino == rightStat.st_ino;
}

@implementation SlateReviewDocument {
    NSDictionary *_packageContext;
}

+ (NSArray<NSString *> *)movieInputExtensions
{
    return @[@"mov", @"mp4"];
}

+ (NSArray<NSString *> *)packageInputExtensions
{
    return @[@"itmsp", @"xml", @"json"];
}

+ (BOOL)isMovieInputURL:(NSURL *)url
{
    return url.isFileURL && [[self movieInputExtensions] containsObject:url.pathExtension.lowercaseString ?: @""];
}

+ (BOOL)isPackageInputURL:(NSURL *)url
{
    return url.isFileURL && [[self packageInputExtensions] containsObject:url.pathExtension.lowercaseString ?: @""];
}

+ (NSURL *)documentURLForInputURL:(NSURL *)url
{
    NSURL *resolved = url.URLByResolvingSymlinksInPath.URLByStandardizingPath;
    if ([resolved.pathExtension.lowercaseString isEqualToString:@"itmsp"]) {
        resolved = [resolved URLByAppendingPathComponent:@"metadata.xml" isDirectory:NO].URLByResolvingSymlinksInPath;
    }
    return resolved;
}

+ (NSURL *)recentURLForInputURL:(NSURL *)url
{
    NSURL *canonicalURL = [self documentURLForInputURL:url];
    return SlateContainingPackageURL(canonicalURL) ?: canonicalURL;
}

+ (BOOL)autosavesDrafts
{
    return NO;
}

- (BOOL)isInViewingMode
{
    return YES;
}

- (void)updateChangeCount:(NSDocumentChangeType)change
{
    // Undoable review adjustments belong to the session and never change the file.
}

- (BOOL)readFromURL:(NSURL *)url ofType:(NSString *)typeName error:(NSError **)outError
{
    return [[self class] isPackageInputURL:url] ? [self loadPackageAtURL:url error:outError]
                                               : [self loadMovieAtURL:url error:outError];
}

- (BOOL)loadPackageAtURL:(NSURL *)url error:(NSError **)outError
{
    NSURL *manifestURL = [[self class] documentURLForInputURL:url];
    NSDictionary *context = [SlateRuntimeBridge packageContextForPackagePath:manifestURL.path];
    if (![context[SlatePackageContextKeySchemaVersion] isEqual:SlatePackageContextSchemaVersion1]
        || ![context[SlatePackageContextKeyHasPackage] isEqual:@YES]) {
        if (outError != NULL) {
            NSDictionary *details = context[SlatePackageContextKeyError];
            NSString *reason = [details isKindOfClass:NSDictionary.class]
                ? SlatePackageContextString(details[SlatePackageContextErrorKeyMessage]) : nil;
            *outError = [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileReadCorruptFileError
                userInfo:@{NSURLErrorKey: manifestURL,
                           NSLocalizedDescriptionKey: @"The package could not be opened.",
                           NSLocalizedFailureReasonErrorKey: reason.length ? reason : @"Slate could not read the package manifest."}];
        }
        return NO;
    }

    [_manifestURL release];
    _manifestURL = [manifestURL copy];
    [_packageContext release];
    _packageContext = [context retain];
    [self.workspaceController loadReviewPackageContext:_packageContext manifestURL:_manifestURL];
    return YES;
}

- (BOOL)loadMovieAtURL:(NSURL *)url error:(NSError **)outError
{
    NSError *error = nil;
    SMMovie *movie = [[SMMovie alloc] initWithURL:url error:&error];
    if (movie.URL == nil || error != nil) {
        [movie release];
        if (outError != NULL) {
            *outError = error ?: [NSError errorWithDomain:NSCocoaErrorDomain
                                                   code:NSFileReadUnknownError
                                               userInfo:@{NSURLErrorKey: url}];
        }
        return NO;
    }

    [_movie release];
    _movie = movie;
    [self.workspaceController loadReviewMovie:movie];
    return YES;
}

- (BOOL)replaceReviewInputAtURL:(NSURL *)url error:(NSError **)outError
{
    BOOL isPackage = [[self class] isPackageInputURL:url];
    BOOL updatesDocumentURL = isPackage || _manifestURL == nil;
    NSString *type = nil;
    if (updatesDocumentURL) {
        type = [NSDocumentController.sharedDocumentController typeForContentsOfURL:url error:outError];
        if (type == nil) {
            return NO;
        }
    }

    BOOL loaded = isPackage ? [self loadPackageAtURL:url error:outError] : [self loadMovieAtURL:url error:outError];
    if (loaded && updatesDocumentURL) {
        // A package URL identifies the review once a package is attached.
        self.fileType = type;
        self.fileURL = url;
        [self.workspaceController synchronizeWindowTitleWithDocumentName];
    }
    return loaded;
}

- (BOOL)matchesPrimaryMovieURL:(NSURL *)url
{
    NSDictionary *primary = _packageContext[SlatePackageContextKeyPrimaryAsset];
    if (![primary isKindOfClass:NSDictionary.class]) {
        return NO;
    }
    NSString *mediaType = [SlatePackageContextString(primary[SlatePackageContextPrimaryAssetKeyMediaType])
        stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].lowercaseString;
    NSString *declaredExtension = SlatePackageContextString(primary[SlatePackageContextPrimaryAssetKeyDeclaredPath]).pathExtension.lowercaseString;
    NSString *primaryPath = SlatePackageContextString(primary[SlatePackageContextPrimaryAssetKeyResolvedPath]);
    return url.isFileURL && primaryPath.isAbsolutePath
        && ([mediaType isEqualToString:@"video"] || [@[@"mov", @"mp4", @"m4v", @"mxf"] containsObject:declaredExtension ?: @""])
        && SlateURLsReferToSameFile([NSURL fileURLWithPath:primaryPath], url);
}

- (BOOL)canOpenPrimaryMovieAtURL:(NSURL *)url
{
    return [self matchesPrimaryMovieURL:url] && (_movie == nil || SlateURLsReferToSameFile(_movie.URL, url));
}

- (NSString *)displayName
{
    NSURL *packageURL = SlateContainingPackageURL(_manifestURL);
    return packageURL ? packageURL.URLByDeletingPathExtension.lastPathComponent : super.displayName;
}

- (WorkspaceWindowController *)workspaceController
{
    return self.windowControllers.firstObject;
}

- (void)makeWindowControllers
{
    [self makeWindowControllersUsingWorkspace:nil];
}

- (void)makeWindowControllersUsingWorkspace:(WorkspaceWindowController *)workspace
{
    if (self.workspaceController != nil) {
        return;
    }

    if (workspace == nil) {
        workspace = [[[WorkspaceWindowController alloc] init] autorelease];
    }
    workspace.shouldCloseDocument = YES;
    [self addWindowController:workspace];
    if (_packageContext != nil) {
        [workspace loadReviewPackageContext:_packageContext manifestURL:_manifestURL];
    }
    if (_movie != nil) {
        [workspace loadReviewMovie:_movie];
    }
    [workspace synchronizeWindowTitleWithDocumentName];
}

- (void)adoptMovieWorkspaceFromDocument:(SlateReviewDocument *)movieDocument
{
    WorkspaceWindowController *workspace = [movieDocument.workspaceController retain];
    _movie = [movieDocument.movie retain];
    if (workspace != nil) {
        // Moving the workspace preserves the player and the review's undo history.
        [self addWindowController:workspace];
        [workspace loadReviewPackageContext:_packageContext manifestURL:_manifestURL];
        [workspace release];
    }
    [movieDocument close];
}

- (void)dealloc
{
    [_manifestURL release];
    [_packageContext release];
    [_movie release];
    [super dealloc];
}

@end
