//
//  SlateRuntimeBridge.m
//  Slate
//
//  Created by Jerry Hale on 3/20/26
//  Copyright (c) 2026 Jerry Hale. All rights reserved.
//

#import "Runtime/SlateRuntimeBridge.h"

#import "Movie/SMMovie.h"
#import "Runtime/SlateChapterSnapshotContract.h"
#import "Runtime/SlatePackageContextContract.h"
#import "Runtime/SlatePackageSnapshotContract.h"
#import "Runtime/SlateReviewSnapshotContract.h"
#import "Runtime/SlateRuntimeAcquisitionContract.h"
#import "Runtime/SlateRuntimeCommandContract.h"
#import "Runtime/SlateTimelineSnapshotContract.h"
#import "Runtime/SlateTrackSnapshotContract.h"
#import "Runtime/SlateValidationRuntimeContract.h"
#import "Validation/SMValidationCanonicalDictionaryKeys.h"

#import <dispatch/dispatch.h>
#import <math.h>
#import <signal.h>

#pragma mark - Package Snapshot Helpers

static NSString * const SlateRuntimeProcessResultStdoutDataKey = @"stdoutData";
static NSString * const SlateRuntimeProcessResultStderrDataKey = @"stderrData";
static NSString * const SlateRuntimeProcessResultTerminationStatusKey = @"terminationStatus";
static NSString * const SlateRuntimeProcessResultExceptionReasonKey = @"exceptionReason";

static BOOL SlateRuntimeStringHasContent(NSString *value)
{
    if (![value isKindOfClass:[NSString class]]) {
        return NO;
    }

    return [[value stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] length] > 0;
}

static NSString *SlateRuntimeStringOrEmpty(id value)
{
    return [value isKindOfClass:[NSString class]] ? value : @"";
}

static NSString *SlateRuntimeStringFromData(NSData *data)
{
    if (![data isKindOfClass:[NSData class]] || [data length] == 0) {
        return @"";
    }

    NSString *string = [[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] autorelease];
    return string ?: @"";
}

static NSNumber *SlateRuntimeNumber(double value)
{
    return [NSNumber numberWithDouble:(isfinite(value) ? value : 0.0)];
}

static NSArray *SlateRuntimeDictionaryRowsOrEmpty(id value)
{
    if (![value isKindOfClass:[NSArray class]]) {
        return [NSArray array];
    }

    NSMutableArray *rows = [NSMutableArray arrayWithCapacity:[value count]];
    for (id row in value) {
        if ([row isKindOfClass:[NSDictionary class]]) {
            [rows addObject:row];
        }
    }

    return rows;
}

static NSDictionary *SlateRuntimeDictionaryOrEmpty(id value)
{
    return [value isKindOfClass:[NSDictionary class]] ? value : [NSDictionary dictionary];
}

static NSDictionary *SlateRuntimeProcessResult(NSData *stdoutData, NSData *stderrData, int terminationStatus, NSString *exceptionReason)
{
    NSMutableDictionary *result = [NSMutableDictionary dictionaryWithObjectsAndKeys:
                                   stdoutData ?: [NSData data], SlateRuntimeProcessResultStdoutDataKey,
                                   stderrData ?: [NSData data], SlateRuntimeProcessResultStderrDataKey,
                                   [NSNumber numberWithInt:terminationStatus], SlateRuntimeProcessResultTerminationStatusKey,
                                   nil];
    if (SlateRuntimeStringHasContent(exceptionReason)) {
        [result setObject:exceptionReason forKey:SlateRuntimeProcessResultExceptionReasonKey];
    }
    return result;
}

static NSData *SlateRuntimeProcessData(NSDictionary *result, NSString *key)
{
    NSData *data = [result objectForKey:key];
    return [data isKindOfClass:[NSData class]] ? data : [NSData data];
}

static int SlateRuntimeProcessTerminationStatus(NSDictionary *result)
{
    NSNumber *terminationStatus = [result objectForKey:SlateRuntimeProcessResultTerminationStatusKey];
    return [terminationStatus respondsToSelector:@selector(intValue)] ? [terminationStatus intValue] : -1;
}

static NSString *SlateRuntimeProcessExceptionReason(NSDictionary *result)
{
    return SlateRuntimeStringOrEmpty([result objectForKey:SlateRuntimeProcessResultExceptionReasonKey]);
}

static NSString *SlateRuntimeProcessStderrText(NSDictionary *result)
{
    return SlateRuntimeStringFromData(SlateRuntimeProcessData(result, SlateRuntimeProcessResultStderrDataKey));
}

static NSString * const SlateRuntimeTimeoutMessage = @"The runtime did not finish within 10 seconds.";

static NSDictionary *SlateRuntimeRunExecutable(NSString *launchPath, NSArray *arguments, NSData *stdinData)
{
    if (!SlateRuntimeStringHasContent(launchPath)) {
        return nil;
    }

    NSFileManager *fileManager = [NSFileManager defaultManager];
    NSURL *directory = [[NSURL fileURLWithPath:NSTemporaryDirectory() isDirectory:YES]
        URLByAppendingPathComponent:[[NSUUID UUID] UUIDString] isDirectory:YES];
    NSError *error = nil;
    if (![fileManager createDirectoryAtURL:directory withIntermediateDirectories:NO
                              attributes:@{NSFilePosixPermissions: @0700} error:&error]) {
        return SlateRuntimeProcessResult(nil, nil, -1, [error localizedDescription]);
    }

    // File-backed streams let the task read and write independently of the caller.
    // A stalled writer or an inherited pipe cannot delay timeout handling.
    @try {
        NSURL *inputURL = [directory URLByAppendingPathComponent:@"stdin"];
        NSURL *outputURL = [directory URLByAppendingPathComponent:@"stdout"];
        NSURL *errorURL = [directory URLByAppendingPathComponent:@"stderr"];
        NSData *empty = [NSData data];
        if (![(stdinData ?: empty) writeToURL:inputURL options:0 error:&error]
            || ![empty writeToURL:outputURL options:0 error:&error]
            || ![empty writeToURL:errorURL options:0 error:&error]) {
            return SlateRuntimeProcessResult(nil, nil, -1, [error localizedDescription]);
        }

        NSFileHandle *input = [NSFileHandle fileHandleForReadingFromURL:inputURL error:&error];
        NSFileHandle *output = [NSFileHandle fileHandleForWritingToURL:outputURL error:&error];
        NSFileHandle *diagnostics = [NSFileHandle fileHandleForWritingToURL:errorURL error:&error];
        if (input == nil || output == nil || diagnostics == nil) {
            return SlateRuntimeProcessResult(nil, nil, -1, [error localizedDescription]);
        }

        NSCondition *condition = [[[NSCondition alloc] init] autorelease];
        __block BOOL finished = NO;
        NSTask *task = [[[NSTask alloc] init] autorelease];
        [task setExecutableURL:[NSURL fileURLWithPath:launchPath]];
        [task setArguments:arguments];
        [task setStandardInput:input];
        [task setStandardOutput:output];
        [task setStandardError:diagnostics];
        [task setTerminationHandler:^(NSTask *terminatedTask) {
            #pragma unused(terminatedTask)
            [condition lock];
            finished = YES;
            [condition signal];
            [condition unlock];
        }];
        if (![task launchAndReturnError:&error]) {
            return SlateRuntimeProcessResult(nil, nil, -1, [error localizedDescription]);
        }

        NSTimeInterval timeout = [arguments containsObject:@"--lease-status"] ? 20.0 : 10.0;
        NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:timeout];
        [condition lock];
        while (!finished && [condition waitUntilDate:deadline]) {
        }
        BOOL timedOut = !finished;
        [condition unlock];
        if (timedOut) {
            if ([task isRunning]) {
                kill([task processIdentifier], SIGKILL);
            }
            return SlateRuntimeProcessResult(nil, nil, -1, SlateRuntimeTimeoutMessage);
        }

        NSData *stdoutData = [NSData dataWithContentsOfURL:outputURL];
        NSData *stderrData = [NSData dataWithContentsOfURL:errorURL];
        int status = [task terminationReason] == NSTaskTerminationReasonExit ? [task terminationStatus] : -1;
        return SlateRuntimeProcessResult(stdoutData, stderrData, status, nil);
    }
    @catch (NSException *exception) {
        return SlateRuntimeProcessResult(nil, nil, -1, [exception reason]);
    }
    @finally {
        [fileManager removeItemAtURL:directory error:NULL];
    }
}

static NSDictionary *SlateRuntimeRectDictionary(NSRect rect)
{
    return [NSDictionary dictionaryWithObjectsAndKeys:
            SlateRuntimeNumber(NSMinX(rect)), SlateTimelineSnapshotRectKeyX,
            SlateRuntimeNumber(NSMinY(rect)), SlateTimelineSnapshotRectKeyY,
            SlateRuntimeNumber(NSWidth(rect)), SlateTimelineSnapshotRectKeyWidth,
            SlateRuntimeNumber(NSHeight(rect)), SlateTimelineSnapshotRectKeyHeight,
            nil];
}

static NSDictionary *SlateRuntimeAcquisitionRuntimeEntryWithStatus(NSString *name, NSString *artifactName, NSString *status)
{
    return [NSDictionary dictionaryWithObjectsAndKeys:
            SlateRuntimeStringOrEmpty(name), SlateRuntimeAcquisitionRuntimeKeyName,
            SlateRuntimeStringHasContent(status) ? status : SlateRuntimeAcquisitionStatusMissing, SlateRuntimeAcquisitionRuntimeKeyStatus,
            SlateRuntimeStringOrEmpty(artifactName), SlateRuntimeAcquisitionRuntimeKeyArtifactName,
            [NSNumber numberWithBool:NO], SlateRuntimeAcquisitionRuntimeKeyRequired,
            nil];
}

static NSString *SlateRuntimePackageRuntimeExecutableName(void)
{
    return @"SlatePackageRuntime";
}

static NSString *SlateRuntimeValidationRuntimeExecutableName(void)
{
    return SlateValidationRuntimeExecutableName;
}

static NSString *SlateRuntimeTrackRuntimeExecutableName(void)
{
    return @"SlateTrackRuntime";
}

static NSString *SlateRuntimeChapterRuntimeExecutableName(void)
{
    return @"SlateChapterRuntime";
}

static NSString *SlateRuntimeReviewRuntimeExecutableName(void)
{
    return @"SlateReviewRuntime";
}

static NSString *SlateRuntimeTimelineRuntimeExecutableName(void)
{
    return @"SlateTimelineRuntime";
}

static BOOL SlateRuntimeExecutableExistsAtPath(NSString *path)
{
    if (!SlateRuntimeStringHasContent(path)) {
        return NO;
    }
    return [[NSFileManager defaultManager] isExecutableFileAtPath:[path stringByExpandingTildeInPath]];
}

static void SlateRuntimeAddCandidateExecutablePath(NSMutableArray *candidates, NSString *path)
{
    if (!SlateRuntimeStringHasContent(path) || candidates == nil) {
        return;
    }
    NSString *expandedPath = [path stringByExpandingTildeInPath];
    if (![candidates containsObject:expandedPath]) {
        [candidates addObject:expandedPath];
    }
}

static NSArray *SlateRuntimeExecutableCandidates(NSString *executableName, NSString *environmentKey)
{
    NSMutableArray *candidates = [NSMutableArray array];
    NSString *environmentPath = SlateRuntimeStringHasContent(environmentKey)
        ? [[[NSProcessInfo processInfo] environment] objectForKey:environmentKey]
        : nil;
    SlateRuntimeAddCandidateExecutablePath(candidates, environmentPath);

    NSBundle *slateBundle = [NSBundle bundleForClass:[SlateRuntimeBridge class]];
    SlateRuntimeAddCandidateExecutablePath(candidates, [slateBundle pathForAuxiliaryExecutable:executableName]);

    return candidates;
}

static NSMutableDictionary *SlateRuntimeExecutablePathCache(void)
{
    static NSMutableDictionary *cache = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        cache = [[NSMutableDictionary alloc] init];
    });
    return cache;
}

static NSString *SlateRuntimeExecutablePathCacheKey(NSString *executableName, NSString *environmentKey)
{
    return [NSString stringWithFormat:@"%@|%@",
            SlateRuntimeStringOrEmpty(executableName),
            SlateRuntimeStringOrEmpty(environmentKey)];
}

static NSString *SlateRuntimeCachedExecutablePath(NSString *cacheKey)
{
    if (!SlateRuntimeStringHasContent(cacheKey)) {
        return nil;
    }

    NSMutableDictionary *cache = SlateRuntimeExecutablePathCache();
    @synchronized(cache) {
        NSString *cachedPath = [cache objectForKey:cacheKey];
        return [cachedPath isKindOfClass:[NSString class]] ? cachedPath : nil;
    }
}

static void SlateRuntimeCacheExecutablePath(NSString *cacheKey, NSString *path)
{
    if (!SlateRuntimeStringHasContent(cacheKey) || !SlateRuntimeStringHasContent(path)) {
        return;
    }

    NSMutableDictionary *cache = SlateRuntimeExecutablePathCache();
    @synchronized(cache) {
        [cache setObject:path forKey:cacheKey];
    }
}

static NSString *SlateRuntimeExecutablePathForRuntime(NSString *executableName, NSString *environmentKey)
{
    NSString *cacheKey = SlateRuntimeExecutablePathCacheKey(executableName, environmentKey);
    NSString *cachedPath = SlateRuntimeCachedExecutablePath(cacheKey);
    if (SlateRuntimeStringHasContent(cachedPath) && SlateRuntimeExecutableExistsAtPath(cachedPath)) {
        return cachedPath;
    }

    for (NSString *candidate in SlateRuntimeExecutableCandidates(executableName, environmentKey)) {
        if (SlateRuntimeExecutableExistsAtPath(candidate)) {
            SlateRuntimeCacheExecutablePath(cacheKey, candidate);
            return candidate;
        }
    }
    return nil;
}

static NSString *SlateRuntimePackageRuntimeExecutablePath(void)
{
    return SlateRuntimeExecutablePathForRuntime(SlateRuntimePackageRuntimeExecutableName(), @"SLATE_PACKAGE_RUNTIME_PATH");
}

static NSString *SlateRuntimeValidationRuntimeExecutablePath(void)
{
    return SlateRuntimeExecutablePathForRuntime(SlateRuntimeValidationRuntimeExecutableName(), SlateValidationRuntimeEnvironmentKey);
}

static NSString *SlateRuntimeTrackRuntimeExecutablePath(void)
{
    return SlateRuntimeExecutablePathForRuntime(SlateRuntimeTrackRuntimeExecutableName(), @"SLATE_TRACK_RUNTIME_PATH");
}

static NSString *SlateRuntimeChapterRuntimeExecutablePath(void)
{
    return SlateRuntimeExecutablePathForRuntime(SlateRuntimeChapterRuntimeExecutableName(), @"SLATE_CHAPTER_RUNTIME_PATH");
}

static NSString *SlateRuntimeReviewRuntimeExecutablePath(void)
{
    return SlateRuntimeExecutablePathForRuntime(SlateRuntimeReviewRuntimeExecutableName(), @"SLATE_REVIEW_RUNTIME_PATH");
}

static NSString *SlateRuntimeTimelineRuntimeExecutablePath(void)
{
    return SlateRuntimeExecutablePathForRuntime(SlateRuntimeTimelineRuntimeExecutableName(), @"SLATE_TIMELINE_RUNTIME_PATH");
}

static BOOL SlateRuntimePackageSnapshotIsUsable(NSDictionary *snapshot)
{
    if (![snapshot isKindOfClass:[NSDictionary class]]) {
        return NO;
    }
    return [[snapshot objectForKey:SlatePackageSnapshotKeySchemaVersion] isEqualToString:SlatePackageSnapshotSchemaVersion1];
}

static NSDictionary *SlateRuntimeEmptyFileTrackObservation(BOOL hasMovie)
{
    return [NSDictionary dictionaryWithObjectsAndKeys:
            SlateTrackSnapshotSchemaVersion1, SlateTrackSnapshotKeySchemaVersion,
            [NSNumber numberWithBool:hasMovie], SlateTrackSnapshotKeyHasMovie,
            [NSArray array], SlateTrackSnapshotKeyRows,
            [NSNumber numberWithUnsignedInteger:0], SlateTrackSnapshotKeyTrackCount,
            nil];
}

static NSDictionary *SlateRuntimeUnavailableFileTrackObservation(BOOL hasMovie, NSString *code, NSString *message)
{
    NSMutableDictionary *observation = [NSMutableDictionary dictionaryWithDictionary:SlateRuntimeEmptyFileTrackObservation(hasMovie)];
    NSDictionary *error = [NSDictionary dictionaryWithObjectsAndKeys:
                           SlateRuntimeStringOrEmpty(code), SlateTrackSnapshotErrorKeyCode,
                           SlateRuntimeStringHasContent(message) ? message : @"SlateTrackRuntime could not produce a source file track observation.", SlateTrackSnapshotErrorKeyMessage,
                           nil];
    [observation setObject:error forKey:SlateTrackSnapshotKeyError];
    return observation;
}

static NSDictionary *SlateRuntimeChapterEmptySnapshot(BOOL hasPackage)
{
    return [NSDictionary dictionaryWithObjectsAndKeys:
            SlateChapterSnapshotSchemaVersion1, SlateChapterSnapshotKeySchemaVersion,
            [NSNumber numberWithBool:hasPackage], SlateChapterSnapshotKeyHasPackage,
            [NSArray array], SlateChapterSnapshotKeyRows,
            [NSNumber numberWithUnsignedInteger:0], SlateChapterSnapshotKeyChapterCount,
            nil];
}

static NSDictionary *SlateRuntimeChapterUnavailableSnapshot(BOOL hasPackage, NSString *code, NSString *message)
{
    NSMutableDictionary *snapshot = [NSMutableDictionary dictionaryWithDictionary:SlateRuntimeChapterEmptySnapshot(hasPackage)];
    NSDictionary *error = [NSDictionary dictionaryWithObjectsAndKeys:
                           SlateRuntimeStringOrEmpty(code), SlateChapterSnapshotErrorKeyCode,
                           SlateRuntimeStringHasContent(message) ? message : @"SlateChapterRuntime could not produce chapter snapshot output.", SlateChapterSnapshotErrorKeyMessage,
                           nil];
    [snapshot setObject:error forKey:SlateChapterSnapshotKeyError];
    return snapshot;
}

static BOOL SlateRuntimePackageContextIsUsable(NSDictionary *context)
{
    if (![context isKindOfClass:[NSDictionary class]]) {
        return NO;
    }
    return [[context objectForKey:SlatePackageContextKeySchemaVersion] isEqualToString:SlatePackageContextSchemaVersion1];
}

static NSDictionary *SlateRuntimePackageUnavailableContext(NSString *packagePath, NSString *code, NSString *message)
{
    NSDictionary *source = [NSDictionary dictionaryWithObjectsAndKeys:
                            SlateRuntimeStringOrEmpty(packagePath), SlatePackageSnapshotSourceKeyPath,
                            nil];
    NSDictionary *error = [NSDictionary dictionaryWithObjectsAndKeys:
                           SlateRuntimeStringOrEmpty(code), SlatePackageContextErrorKeyCode,
                           SlateRuntimeStringHasContent(message) ? message : @"SlatePackageRuntime could not produce package context.", SlatePackageContextErrorKeyMessage,
                           nil];
    return [NSDictionary dictionaryWithObjectsAndKeys:
            SlatePackageContextSchemaVersion1, SlatePackageContextKeySchemaVersion,
            [NSNumber numberWithBool:NO], SlatePackageContextKeyHasPackage,
            source, SlatePackageContextKeySource,
            error, SlatePackageContextKeyError,
            nil];
}

static NSDictionary *SlateRuntimePackagePayloadFromExecutable(NSString *command, NSString *packagePath)
{
    NSString *runtimePath = SlateRuntimePackageRuntimeExecutablePath();
    if (!SlateRuntimeStringHasContent(runtimePath) || !SlateRuntimeStringHasContent(packagePath)) {
        return nil;
    }

    NSDictionary *processResult = SlateRuntimeRunExecutable(runtimePath,
                                                         [NSArray arrayWithObjects:(SlateRuntimeStringHasContent(command) ? command : @"snapshot"), @"--package", packagePath, nil],
                                                         nil);
    if (processResult == nil || SlateRuntimeStringHasContent(SlateRuntimeProcessExceptionReason(processResult))) {
        return nil;
    }

    if (SlateRuntimeProcessTerminationStatus(processResult) != 0) {
        NSString *stderrText = SlateRuntimeProcessStderrText(processResult);
        return SlateRuntimePackageUnavailableContext(packagePath,
                                                  @"runtime.package_failed",
                                                  SlateRuntimeStringHasContent(stderrText) ? stderrText : @"SlatePackageRuntime reported a package error.");
    }

    NSData *stdoutData = SlateRuntimeProcessData(processResult, SlateRuntimeProcessResultStdoutDataKey);
    if ([stdoutData length] == 0) {
        return nil;
    }

    NSError *jsonError = nil;
    id jsonObject = [NSJSONSerialization JSONObjectWithData:stdoutData options:0 error:&jsonError];
    if (![jsonObject isKindOfClass:[NSDictionary class]]) {
        return nil;
    }

    return (NSDictionary *)jsonObject;
}

static NSDictionary *SlateRuntimePackageContextFromExecutable(NSString *packagePath)
{
    if (!SlateRuntimeStringHasContent(SlateRuntimePackageRuntimeExecutablePath())) {
        return SlateRuntimePackageUnavailableContext(packagePath,
                                                  @"runtime.package_missing",
                                                  @"SlatePackageRuntime is missing from Slate.app/Contents/MacOS.");
    }

    NSDictionary *context = SlateRuntimePackagePayloadFromExecutable(@"context", packagePath);
    return SlateRuntimePackageContextIsUsable(context)
        ? context
        : SlateRuntimePackageUnavailableContext(packagePath,
                                             @"runtime.package_bad_contract",
                                             @"SlatePackageRuntime context did not satisfy package context contract.");
}

static NSDictionary *SlateRuntimePackageSnapshotFromExecutable(NSString *packagePath)
{
    NSDictionary *snapshot = SlateRuntimePackagePayloadFromExecutable(@"snapshot", packagePath);
    return SlateRuntimePackageSnapshotIsUsable(snapshot) ? snapshot : nil;
}

static BOOL SlateRuntimeFileTrackObservationIsUsable(NSDictionary *observation)
{
    if (![observation isKindOfClass:[NSDictionary class]]) {
        return NO;
    }
    return [[observation objectForKey:SlateTrackSnapshotKeySchemaVersion] isEqualToString:SlateTrackSnapshotSchemaVersion1];
}

static NSDictionary *SlateRuntimeFileTrackObservationFromExecutable(SMMovie *movie)
{
    NSString *runtimePath = SlateRuntimeTrackRuntimeExecutablePath();
    NSString *moviePath = [[movie URL] path];
    if (!SlateRuntimeStringHasContent(runtimePath) || !SlateRuntimeStringHasContent(moviePath)) {
        return nil;
    }

    NSDictionary *processResult = SlateRuntimeRunExecutable(runtimePath,
                                                         [NSArray arrayWithObjects:@"snapshot", @"--movie", moviePath, nil],
                                                         nil);
    if (processResult == nil || SlateRuntimeStringHasContent(SlateRuntimeProcessExceptionReason(processResult))) {
        return nil;
    }

    NSData *stdoutData = SlateRuntimeProcessData(processResult, SlateRuntimeProcessResultStdoutDataKey);
    if (SlateRuntimeProcessTerminationStatus(processResult) != 0 || [stdoutData length] == 0) {
        return nil;
    }

    NSError *jsonError = nil;
    id jsonObject = [NSJSONSerialization JSONObjectWithData:stdoutData options:0 error:&jsonError];
    if (![jsonObject isKindOfClass:[NSDictionary class]]) {
        return nil;
    }

    NSDictionary *observation = (NSDictionary *)jsonObject;
    return SlateRuntimeFileTrackObservationIsUsable(observation) ? observation : nil;
}

static BOOL SlateRuntimeChapterSnapshotIsUsable(NSDictionary *snapshot)
{
    if (![snapshot isKindOfClass:[NSDictionary class]]) {
        return NO;
    }
    return [[snapshot objectForKey:SlateChapterSnapshotKeySchemaVersion] isEqualToString:SlateChapterSnapshotSchemaVersion1];
}

static NSDictionary *SlateRuntimeChapterSnapshotFromExecutable(NSString *packagePath, SMMovie *movie)
{
    NSString *runtimePath = SlateRuntimeChapterRuntimeExecutablePath();
    NSString *moviePath = [[movie URL] path];
    if (!SlateRuntimeStringHasContent(runtimePath) || !SlateRuntimeStringHasContent(packagePath)) {
        return nil;
    }

    NSMutableArray *arguments = [NSMutableArray arrayWithObjects:@"snapshot", @"--package", packagePath, nil];
    if (SlateRuntimeStringHasContent(moviePath)) {
        [arguments addObject:@"--movie"];
        [arguments addObject:moviePath];
    }

    NSDictionary *processResult = SlateRuntimeRunExecutable(runtimePath, arguments, nil);
    if (processResult == nil || SlateRuntimeStringHasContent(SlateRuntimeProcessExceptionReason(processResult))) {
        return nil;
    }

    NSData *stdoutData = SlateRuntimeProcessData(processResult, SlateRuntimeProcessResultStdoutDataKey);
    if (SlateRuntimeProcessTerminationStatus(processResult) != 0 || [stdoutData length] == 0) {
        return nil;
    }

    NSError *jsonError = nil;
    id jsonObject = [NSJSONSerialization JSONObjectWithData:stdoutData options:0 error:&jsonError];
    if (![jsonObject isKindOfClass:[NSDictionary class]]) {
        return nil;
    }

    NSDictionary *snapshot = (NSDictionary *)jsonObject;
    return SlateRuntimeChapterSnapshotIsUsable(snapshot) ? snapshot : nil;
}

static NSDictionary *SlateRuntimeValidationIssueReport(NSString *code, NSString *title, NSString *message)
{
    NSString *safeTitle = SlateRuntimeStringHasContent(title) ? title : @"Validation runtime is unavailable";
    NSDictionary *finding = [NSDictionary dictionaryWithObjectsAndKeys:
                             SlateRuntimeStringHasContent(code) ? code : @"runtime.validation_unavailable", SMValidationFindingKeyCode,
                             SMValidationSeverityCodeBlocker, SMValidationFindingKeySeverity,
                             SMValidationCategoryCodePackage, SMValidationFindingKeyCategory,
                             @"runtime", SMValidationFindingKeyScope,
                             safeTitle, SMValidationFindingKeyTitle,
                             SlateRuntimeStringHasContent(message) ? message : @"SlateValidationRuntime could not be launched.", SMValidationFindingKeyEvidence,
                             [NSNumber numberWithBool:NO], SMValidationFindingKeyFallbackUsed,
                             @"runtime-contract", SMValidationFindingKeyIdentitySource,
                             nil];
    NSArray *findings = [NSArray arrayWithObject:finding];
    NSDictionary *summary = [NSDictionary dictionaryWithObjectsAndKeys:
                             [NSNumber numberWithUnsignedInteger:1], SMValidationSummaryKeyBlockers,
                             [NSNumber numberWithUnsignedInteger:0], SMValidationSummaryKeyWarnings,
                             [NSNumber numberWithUnsignedInteger:1], SMValidationSummaryKeyTotal,
                             nil];
    NSDictionary *payload = [NSDictionary dictionaryWithObjectsAndKeys:
                             SMValidationResultPayloadSchemaVersion1, SMValidationResultPayloadKeySchemaVersion,
                             findings, SMValidationResultPayloadKeyFindings,
                             nil];
    NSString *operatorText = [NSString stringWithFormat:@"Blockers (1)\n- %@\n  %@",
                              safeTitle,
                              SlateRuntimeStringHasContent(message) ? message : @"SlateValidationRuntime could not be launched."];
    return [NSDictionary dictionaryWithObjectsAndKeys:
            SMValidationSchemaVersion1, SMValidationReportKeySchemaVersion,
            SMValidationSeverityCodeBlocker, SMValidationReportKeyStatus,
            summary, SMValidationReportKeySummary,
            finding, SMValidationReportKeyNextFinding,
            findings, SMValidationReportKeyFindings,
            operatorText, SMValidationReportKeyOperatorText,
            payload, SMValidationReportKeyValidationResultPayload,
            nil];
}

static NSDictionary *SlateRuntimeValidationUnavailableReport(NSString *code, NSString *message)
{
    return SlateRuntimeValidationIssueReport(code,
                                            @"Validation runtime is unavailable",
                                            message);
}

static BOOL SlateRuntimeValidationReportIsUsable(NSDictionary *report)
{
    if (![report isKindOfClass:[NSDictionary class]]) {
        return NO;
    }
    if (![[report objectForKey:SMValidationReportKeySchemaVersion] isEqualToString:SMValidationSchemaVersion1]) {
        return NO;
    }
    return ([[report objectForKey:SMValidationReportKeyStatus] isKindOfClass:[NSString class]]
            && [[report objectForKey:SMValidationReportKeySummary] isKindOfClass:[NSDictionary class]]
            && [[report objectForKey:SMValidationReportKeyFindings] isKindOfClass:[NSArray class]]
            && [[report objectForKey:SMValidationReportKeyOperatorText] isKindOfClass:[NSString class]]);
}

static NSDictionary *SlateRuntimeValidationReportFromExecutable(NSString *packagePath, NSDictionary *observedState)
{
    NSString *runtimePath = SlateRuntimeValidationRuntimeExecutablePath();
    if (!SlateRuntimeStringHasContent(runtimePath)) {
        return SlateRuntimeValidationUnavailableReport(@"runtime.validation_missing",
                                                   @"SlateValidationRuntime is missing from Slate.app/Contents/MacOS.");
    }

    NSMutableArray *arguments = [NSMutableArray arrayWithObject:@"report"];
    if (SlateRuntimeStringHasContent(packagePath)) {
        [arguments addObject:@"--package"];
        [arguments addObject:packagePath];
    }

    NSData *inputData = nil;
    if ([observedState isKindOfClass:[NSDictionary class]]) {
        NSError *serializationError = nil;
        inputData = [NSJSONSerialization dataWithJSONObject:observedState options:0 error:&serializationError];
        if ([inputData length] == 0) {
            return SlateRuntimeValidationUnavailableReport(@"runtime.validation_observed_state_invalid",
                                                       @"Observed state could not be serialized for SlateValidationRuntime.");
        }
        [arguments addObject:@"--observed-state"];
        [arguments addObject:@"-"];
    }

    NSDictionary *processResult = SlateRuntimeRunExecutable(runtimePath, arguments, inputData);
    NSString *exceptionReason = SlateRuntimeProcessExceptionReason(processResult);
    if (processResult == nil || SlateRuntimeStringHasContent(exceptionReason)) {
        NSString *code = [exceptionReason isEqualToString:SlateRuntimeTimeoutMessage]
            ? @"runtime.validation_timeout" : @"runtime.validation_launch_failed";
        return SlateRuntimeValidationUnavailableReport(code, exceptionReason);
    }

    int exitStatus = SlateRuntimeProcessTerminationStatus(processResult);
    if (exitStatus < 0 || exitStatus > 2) {
        NSString *stderrText = SlateRuntimeProcessStderrText(processResult);
        return SlateRuntimeValidationUnavailableReport(@"runtime.validation_process_failed",
            SlateRuntimeStringHasContent(stderrText) ? stderrText : @"SlateValidationRuntime exited without completing validation.");
    }

    NSData *stdoutData = SlateRuntimeProcessData(processResult, SlateRuntimeProcessResultStdoutDataKey);
    if ([stdoutData length] == 0) {
        NSString *stderrText = SlateRuntimeProcessStderrText(processResult);
        return SlateRuntimeValidationUnavailableReport(@"runtime.validation_no_output",
                                                   SlateRuntimeStringHasContent(stderrText) ? stderrText : @"SlateValidationRuntime produced no report output.");
    }

    NSError *jsonError = nil;
    id jsonObject = [NSJSONSerialization JSONObjectWithData:stdoutData options:0 error:&jsonError];
    if (![jsonObject isKindOfClass:[NSDictionary class]]) {
        return SlateRuntimeValidationUnavailableReport(@"runtime.validation_bad_output",
                                                   @"SlateValidationRuntime produced malformed report JSON.");
    }

    NSDictionary *report = (NSDictionary *)jsonObject;
    NSString *expectedStatus = @[SMValidationStatusPass, SMValidationSeverityCodeWarning, SMValidationSeverityCodeBlocker][exitStatus];
    if (!SlateRuntimeValidationReportIsUsable(report)
        || ![[report objectForKey:SMValidationReportKeyStatus] isEqualToString:expectedStatus]) {
        return SlateRuntimeValidationUnavailableReport(@"runtime.validation_bad_contract",
                                                   @"SlateValidationRuntime report did not satisfy validation report contract.");
    }

    return report;
}

static NSArray *SlateRuntimeReviewFindingsWithSeverity(NSArray *findings, NSString *severity)
{
    NSArray *safeFindings = SlateRuntimeDictionaryRowsOrEmpty(findings);
    if ([safeFindings count] == 0 || !SlateRuntimeStringHasContent(severity)) {
        return [NSArray array];
    }

    NSMutableArray *matches = [NSMutableArray array];
    NSString *normalizedSeverity = [severity lowercaseString];
    for (NSDictionary *finding in safeFindings) {
        NSString *findingSeverity = [[finding objectForKey:SMValidationFindingKeySeverity] lowercaseString];
        if ([findingSeverity isEqualToString:normalizedSeverity]) {
            [matches addObject:finding];
        }
    }
    return matches;
}

static NSString *SlateRuntimeReviewStatusForCounts(NSUInteger blockerCount, NSUInteger warningCount)
{
    if (blockerCount > 0) {
        return SMValidationSeverityCodeBlocker;
    }
    if (warningCount > 0) {
        return SMValidationSeverityCodeWarning;
    }
    return SMValidationStatusPass;
}

static NSString *SlateRuntimeReviewDisplayTextForFindings(NSArray *findings)
{
    NSArray *safeFindings = SlateRuntimeDictionaryRowsOrEmpty(findings);
    if ([safeFindings count] == 0) {
        return @"No readiness findings.";
    }

    NSMutableArray *lines = [NSMutableArray arrayWithCapacity:[safeFindings count]];
    for (NSDictionary *finding in safeFindings) {
        NSString *severity = SlateRuntimeStringOrEmpty([finding objectForKey:SMValidationFindingKeySeverity]);
        NSString *title = SlateRuntimeStringOrEmpty([finding objectForKey:SMValidationFindingKeyTitle]);
        NSString *evidence = SlateRuntimeStringOrEmpty([finding objectForKey:SMValidationFindingKeyEvidence]);
        [lines addObject:[NSString stringWithFormat:@"%@: %@", severity, title]];
        if (SlateRuntimeStringHasContent(evidence)) {
            [lines addObject:[NSString stringWithFormat:@"  %@", evidence]];
        }
    }
    return [lines componentsJoinedByString:@"\n"];
}

static NSDictionary *SlateRuntimeReviewPaneSnapshot(NSString *paneKey,
                                                 NSString *title,
                                                 NSArray *findings,
                                                 NSString *emptyStatus,
                                                 NSString *emptyMessage,
                                                 NSDictionary *jumpLinksByFindingIdentity)
{
    NSArray *safeFindings = SlateRuntimeDictionaryRowsOrEmpty(findings);
    NSArray *blockers = SlateRuntimeReviewFindingsWithSeverity(safeFindings, SMValidationSeverityCodeBlocker);
    NSArray *warnings = SlateRuntimeReviewFindingsWithSeverity(safeFindings, SMValidationSeverityCodeWarning);
    id nextFinding = [safeFindings count] > 0 ? [safeFindings objectAtIndex:0] : [NSNull null];

    return [NSDictionary dictionaryWithObjectsAndKeys:
            SlateReviewPaneSnapshotSchemaVersion1, SlateReviewPaneSnapshotKeySchemaVersion,
            SlateRuntimeStringOrEmpty(paneKey), SlateReviewPaneSnapshotKeyPane,
            SlateRuntimeStringOrEmpty(title), SlateReviewPaneSnapshotKeyTitle,
            SlateRuntimeReviewStatusForCounts([blockers count], [warnings count]), SlateReviewPaneSnapshotKeyStatus,
            safeFindings, SlateReviewPaneSnapshotKeyFindings,
            [NSNumber numberWithUnsignedInteger:[safeFindings count]], SlateReviewPaneSnapshotKeyFindingCount,
            blockers, SlateReviewPaneSnapshotKeyBlockers,
            warnings, SlateReviewPaneSnapshotKeyWarnings,
            SlateRuntimeStringOrEmpty(emptyStatus), SlateReviewPaneSnapshotKeyEmptyStatus,
            SlateRuntimeStringOrEmpty(emptyMessage), SlateReviewPaneSnapshotKeyEmptyMessage,
            SlateRuntimeDictionaryOrEmpty(jumpLinksByFindingIdentity), SlateReviewPaneSnapshotKeyJumpLinksByFindingIdentity,
            nextFinding, SlateReviewPaneSnapshotKeyNextFinding,
            [NSNull null], SlateReviewPaneSnapshotKeyPreviousFinding,
            SlateRuntimeReviewDisplayTextForFindings(safeFindings), SlateReviewPaneSnapshotKeyDisplayText,
            nil];
}

static BOOL SlateRuntimeReviewPaneSnapshotIsUsable(NSDictionary *snapshot)
{
    if (![snapshot isKindOfClass:[NSDictionary class]]) {
        return NO;
    }
    return [[snapshot objectForKey:SlateReviewPaneSnapshotKeySchemaVersion] isEqualToString:SlateReviewPaneSnapshotSchemaVersion1];
}

static NSDictionary *SlateRuntimeReviewPaneUnavailableSnapshot(NSString *paneKey,
                                                           NSString *title,
                                                           NSString *emptyStatus,
                                                           NSString *emptyMessage,
                                                           NSDictionary *jumpLinksByFindingIdentity,
                                                           NSString *code,
                                                           NSString *message)
{
    NSMutableDictionary *snapshot = [NSMutableDictionary dictionaryWithDictionary:
                                     SlateRuntimeReviewPaneSnapshot(paneKey,
                                                                 title,
                                                                 [NSArray array],
                                                                 emptyStatus,
                                                                 emptyMessage,
                                                                 jumpLinksByFindingIdentity)];
    NSDictionary *error = [NSDictionary dictionaryWithObjectsAndKeys:
                           SlateRuntimeStringOrEmpty(code), SlateReviewPaneSnapshotErrorKeyCode,
                           SlateRuntimeStringHasContent(message) ? message : @"SlateReviewRuntime could not produce pane readiness output.", SlateReviewPaneSnapshotErrorKeyMessage,
                           nil];
    [snapshot setObject:error forKey:SlateReviewPaneSnapshotKeyError];
    return snapshot;
}

static BOOL SlateRuntimeReviewSnapshotIsUsable(NSDictionary *snapshot)
{
    if (![snapshot isKindOfClass:[NSDictionary class]]) {
        return NO;
    }
    return [[snapshot objectForKey:SlateReviewSnapshotKeySchemaVersion] isEqualToString:SlateReviewSnapshotSchemaVersion1];
}

static NSDictionary *SlateRuntimeReviewUnavailableSnapshot(NSDictionary *context,
                                                        NSString *activePane,
                                                        NSString *code,
                                                        NSString *message)
{
    NSDictionary *finding = [NSDictionary dictionaryWithObjectsAndKeys:
                             SlateRuntimeStringHasContent(code) ? code : @"runtime.review_missing", SMValidationFindingKeyCode,
                             SMValidationSeverityCodeBlocker, SMValidationFindingKeySeverity,
                             SMValidationCategoryCodePackage, SMValidationFindingKeyCategory,
                             @"runtime", SMValidationFindingKeyScope,
                             @"Review runtime is unavailable", SMValidationFindingKeyTitle,
                             SlateRuntimeStringHasContent(message) ? message : @"SlateReviewRuntime is missing from Slate.app/Contents/MacOS.", SMValidationFindingKeyEvidence,
                             [NSNumber numberWithBool:NO], SMValidationFindingKeyFallbackUsed,
                             @"runtime-contract", SMValidationFindingKeyIdentitySource,
                             nil];
    NSArray *findings = [NSArray arrayWithObject:finding];
    NSDictionary *summary = [NSDictionary dictionaryWithObjectsAndKeys:
                             [NSNumber numberWithUnsignedInteger:1], SMValidationSummaryKeyBlockers,
                             [NSNumber numberWithUnsignedInteger:0], SMValidationSummaryKeyWarnings,
                             [NSNumber numberWithUnsignedInteger:1], SMValidationSummaryKeyTotal,
                             nil];
    NSArray *paneOrder = [NSArray arrayWithObjects:SlateReviewPaneKeyPackage, SlateReviewPaneKeyTrack, SlateReviewPaneKeyChapter, nil];
    NSDictionary *panes = [NSDictionary dictionaryWithObjectsAndKeys:
                           SlateRuntimeReviewPaneSnapshot(SlateReviewPaneKeyPackage,
                                                       @"Package Readiness",
                                                       findings,
                                                       @"Review runtime missing",
                                                       @"SlateReviewRuntime could not produce readiness review output.",
                                                       [NSDictionary dictionary]), SlateReviewPaneKeyPackage,
                           SlateRuntimeReviewPaneSnapshot(SlateReviewPaneKeyTrack,
                                                       @"Track Readiness",
                                                       [NSArray array],
                                                       @"Review runtime missing",
                                                       @"SlateReviewRuntime could not produce readiness review output.",
                                                       [NSDictionary dictionary]), SlateReviewPaneKeyTrack,
                           SlateRuntimeReviewPaneSnapshot(SlateReviewPaneKeyChapter,
                                                       @"Chapter Readiness",
                                                       [NSArray array],
                                                       @"Review runtime missing",
                                                       @"SlateReviewRuntime could not produce readiness review output.",
                                                       [NSDictionary dictionary]), SlateReviewPaneKeyChapter,
                           nil];

    return [NSDictionary dictionaryWithObjectsAndKeys:
            SlateReviewSnapshotSchemaVersion1, SlateReviewSnapshotKeySchemaVersion,
            SlateRuntimeDictionaryOrEmpty(context), SlateReviewSnapshotKeyContext,
            SMValidationSeverityCodeBlocker, SlateReviewSnapshotKeyStatus,
            summary, SlateReviewSnapshotKeySummary,
            findings, SlateReviewSnapshotKeyFindings,
            panes, SlateReviewSnapshotKeyPanes,
            paneOrder, SlateReviewSnapshotKeyPaneOrder,
            SlateRuntimeStringOrEmpty(activePane), SlateReviewSnapshotKeyActivePane,
            [NSNumber numberWithInteger:0], SlateReviewSnapshotKeyCurrentFindingIndex,
            finding, SlateReviewSnapshotKeyNextFinding,
            [NSNull null], SlateReviewSnapshotKeyPreviousFinding,
            SlateRuntimeReviewDisplayTextForFindings(findings), SlateReviewSnapshotKeyDisplayText,
            nil];
}

static NSDictionary *SlateRuntimeReviewPaneSnapshotFromExecutable(NSString *paneKey,
                                                               NSString *title,
                                                               NSArray *findings,
                                                               NSString *emptyStatus,
                                                               NSString *emptyMessage,
                                                               NSDictionary *jumpLinksByFindingIdentity)
{
    NSString *runtimePath = SlateRuntimeReviewRuntimeExecutablePath();
    if (!SlateRuntimeStringHasContent(runtimePath)) {
        return nil;
    }

    NSDictionary *payload = [NSDictionary dictionaryWithObjectsAndKeys:
                             SlateRuntimeStringOrEmpty(paneKey), @"paneKey",
                             SlateRuntimeStringOrEmpty(title), @"title",
                             SlateRuntimeDictionaryRowsOrEmpty(findings), @"findings",
                             SlateRuntimeStringOrEmpty(emptyStatus), @"emptyStatus",
                             SlateRuntimeStringOrEmpty(emptyMessage), @"emptyMessage",
                             SlateRuntimeDictionaryOrEmpty(jumpLinksByFindingIdentity), @"jumpLinksByFindingIdentity",
                             nil];
    NSError *serializationError = nil;
    NSData *inputData = [NSJSONSerialization dataWithJSONObject:payload options:0 error:&serializationError];
    if ([inputData length] == 0) {
        return nil;
    }

    NSDictionary *processResult = SlateRuntimeRunExecutable(runtimePath,
                                                         [NSArray arrayWithObjects:@"pane", @"--stdin", nil],
                                                         inputData);
    if (processResult == nil || SlateRuntimeStringHasContent(SlateRuntimeProcessExceptionReason(processResult))) {
        return nil;
    }

    NSData *stdoutData = SlateRuntimeProcessData(processResult, SlateRuntimeProcessResultStdoutDataKey);
    if (SlateRuntimeProcessTerminationStatus(processResult) != 0 || [stdoutData length] == 0) {
        return nil;
    }

    NSError *jsonError = nil;
    id jsonObject = [NSJSONSerialization JSONObjectWithData:stdoutData options:0 error:&jsonError];
    if (![jsonObject isKindOfClass:[NSDictionary class]]) {
        return nil;
    }

    NSDictionary *snapshot = (NSDictionary *)jsonObject;
    return SlateRuntimeReviewPaneSnapshotIsUsable(snapshot) ? snapshot : nil;
}

static NSDictionary *SlateRuntimeReviewSnapshotFromExecutable(NSDictionary *context,
                                                           NSDictionary *canonicalReport,
                                                           NSString *activePane)
{
    NSString *runtimePath = SlateRuntimeReviewRuntimeExecutablePath();
    if (!SlateRuntimeStringHasContent(runtimePath)) {
        return nil;
    }

    NSDictionary *payload = [NSDictionary dictionaryWithObjectsAndKeys:
                             SlateRuntimeDictionaryOrEmpty(context), @"context",
                             SlateRuntimeDictionaryOrEmpty(canonicalReport), @"canonicalReport",
                             SlateRuntimeStringOrEmpty(activePane), @"activePane",
                             nil];
    NSError *serializationError = nil;
    NSData *inputData = [NSJSONSerialization dataWithJSONObject:payload options:0 error:&serializationError];
    if ([inputData length] == 0) {
        return nil;
    }

    NSDictionary *processResult = SlateRuntimeRunExecutable(runtimePath,
                                                         [NSArray arrayWithObjects:@"snapshot", @"--stdin", nil],
                                                         inputData);
    if (processResult == nil || SlateRuntimeStringHasContent(SlateRuntimeProcessExceptionReason(processResult))) {
        return nil;
    }

    NSData *stdoutData = SlateRuntimeProcessData(processResult, SlateRuntimeProcessResultStdoutDataKey);
    if (SlateRuntimeProcessTerminationStatus(processResult) != 0 || [stdoutData length] == 0) {
        return nil;
    }

    NSError *jsonError = nil;
    id jsonObject = [NSJSONSerialization JSONObjectWithData:stdoutData options:0 error:&jsonError];
    if (![jsonObject isKindOfClass:[NSDictionary class]]) {
        return nil;
    }

    NSDictionary *snapshot = (NSDictionary *)jsonObject;
    return SlateRuntimeReviewSnapshotIsUsable(snapshot) ? snapshot : nil;
}

static BOOL SlateRuntimeTimelineSnapshotIsUsable(NSDictionary *snapshot)
{
    if (![snapshot isKindOfClass:[NSDictionary class]]) {
        return NO;
    }
    return [[snapshot objectForKey:SlateTimelineSnapshotKeySchemaVersion] isEqualToString:SlateTimelineSnapshotSchemaVersion1];
}

static NSDictionary *SlateRuntimeTimelineSnapshotFromExecutable(NSRect bounds,
                                                            NSTimeInterval duration,
                                                            NSTimeInterval currentTime,
                                                            double frameRate,
                                                            NSTimeInterval selectionStart,
                                                            NSTimeInterval selectionEnd,
                                                            CGFloat sideReadoutWidth,
                                                            CGFloat contentTopInset,
                                                            BOOL usableMovie,
                                                            NSString *currentTimecodeString)
{
    NSString *runtimePath = SlateRuntimeTimelineRuntimeExecutablePath();
    if (!SlateRuntimeStringHasContent(runtimePath) || NSWidth(bounds) <= 0.0 || NSHeight(bounds) <= 0.0) {
        return nil;
    }

    NSDictionary *state = [NSDictionary dictionaryWithObjectsAndKeys:
                           SlateRuntimeNumber(duration), SlateTimelineSnapshotStateKeyDuration,
                           SlateRuntimeNumber(currentTime), SlateTimelineSnapshotStateKeyCurrentTime,
                           SlateRuntimeNumber(frameRate), SlateTimelineSnapshotStateKeyFrameRate,
                           SlateRuntimeNumber(selectionStart), SlateTimelineSnapshotStateKeySelectionStart,
                           SlateRuntimeNumber(selectionEnd), SlateTimelineSnapshotStateKeySelectionEnd,
                           SlateRuntimeStringOrEmpty(currentTimecodeString), SlateTimelineSnapshotStateKeyCurrentTimecodeString,
                           nil];
    NSDictionary *payload = [NSDictionary dictionaryWithObjectsAndKeys:
                             SlateRuntimeRectDictionary(bounds), @"bounds",
                             state, @"state",
                             [NSNumber numberWithBool:usableMovie], @"usableMovie",
                             SlateRuntimeNumber(sideReadoutWidth), @"sideReadoutWidth",
                             SlateRuntimeNumber(contentTopInset), @"contentTopInset",
                             nil];
    NSError *serializationError = nil;
    NSData *inputData = [NSJSONSerialization dataWithJSONObject:payload options:0 error:&serializationError];
    if ([inputData length] == 0) {
        return nil;
    }

    NSDictionary *processResult = SlateRuntimeRunExecutable(runtimePath,
                                                         [NSArray arrayWithObjects:@"snapshot", @"--stdin", nil],
                                                         inputData);
    if (processResult == nil || SlateRuntimeStringHasContent(SlateRuntimeProcessExceptionReason(processResult))) {
        return nil;
    }

    NSData *stdoutData = SlateRuntimeProcessData(processResult, SlateRuntimeProcessResultStdoutDataKey);
    if (SlateRuntimeProcessTerminationStatus(processResult) != 0 || [stdoutData length] == 0) {
        return nil;
    }

    NSError *jsonError = nil;
    id jsonObject = [NSJSONSerialization JSONObjectWithData:stdoutData options:0 error:&jsonError];
    if (![jsonObject isKindOfClass:[NSDictionary class]]) {
        return nil;
    }

    NSDictionary *snapshot = (NSDictionary *)jsonObject;
    return SlateRuntimeTimelineSnapshotIsUsable(snapshot) ? snapshot : nil;
}

@implementation SlateRuntimeBridge

+ (NSDictionary *)packageContextForPackagePath:(NSString *)packagePath
{
    return SlateRuntimePackageContextFromExecutable(packagePath);
}

+ (NSDictionary *)packageSnapshotForPackagePath:(NSString *)packagePath
{
    return SlateRuntimePackageSnapshotFromExecutable(packagePath);
}

+ (NSDictionary *)fileTrackObservationForMovie:(SMMovie *)movie hasMovie:(BOOL)hasMovie
{
    if (!hasMovie) {
        return SlateRuntimeEmptyFileTrackObservation(NO);
    }
    if (!SlateRuntimeStringHasContent(SlateRuntimeTrackRuntimeExecutablePath())) {
        return SlateRuntimeUnavailableFileTrackObservation(YES,
                                                 @"runtime.track_missing",
                                                 @"SlateTrackRuntime is missing from Slate.app/Contents/MacOS.");
    }

    NSDictionary *fileObservation = SlateRuntimeFileTrackObservationFromExecutable(movie);
    if (fileObservation != nil) {
        return fileObservation;
    }

    return SlateRuntimeUnavailableFileTrackObservation(YES,
                                             @"runtime.track_bad_contract",
                                             @"SlateTrackRuntime did not return a usable source file track observation.");
}

+ (NSDictionary *)chapterSnapshotForPackagePath:(NSString *)packagePath
                                          movie:(SMMovie *)movie
                                     hasPackage:(BOOL)hasPackage
{
    if (!hasPackage) {
        return SlateRuntimeChapterEmptySnapshot(NO);
    }
    if (!SlateRuntimeStringHasContent(SlateRuntimeChapterRuntimeExecutablePath())) {
        return SlateRuntimeChapterUnavailableSnapshot(YES,
                                                   @"runtime.chapter_missing",
                                                   @"SlateChapterRuntime is missing from Slate.app/Contents/MacOS.");
    }

    NSDictionary *externalSnapshot = SlateRuntimeChapterSnapshotFromExecutable(packagePath, movie);
    if (externalSnapshot != nil) {
        return externalSnapshot;
    }

    return SlateRuntimeChapterUnavailableSnapshot(YES,
                                               @"runtime.chapter_bad_contract",
                                               @"SlateChapterRuntime did not return a usable chapter snapshot contract.");
}

+ (NSDictionary *)validationReportForPackagePath:(NSString *)packagePath
                                   observedState:(NSDictionary *)observedState
{
    return SlateRuntimeValidationReportFromExecutable(packagePath, observedState);
}

+ (NSDictionary *)reviewPaneSnapshotWithPaneKey:(NSString *)paneKey
                                          title:(NSString *)title
                                       findings:(NSArray *)findings
                                    emptyStatus:(NSString *)emptyStatus
                                   emptyMessage:(NSString *)emptyMessage
                     jumpLinksByFindingIdentity:(NSDictionary *)jumpLinksByFindingIdentity
{
    if (!SlateRuntimeStringHasContent(SlateRuntimeReviewRuntimeExecutablePath())) {
        return SlateRuntimeReviewPaneUnavailableSnapshot(paneKey,
                                                     title,
                                                     emptyStatus,
                                                     emptyMessage,
                                                     jumpLinksByFindingIdentity,
                                                     @"runtime.review_missing",
                                                     @"SlateReviewRuntime is missing from Slate.app/Contents/MacOS.");
    }

    NSDictionary *externalSnapshot = SlateRuntimeReviewPaneSnapshotFromExecutable(paneKey,
                                                                              title,
                                                                              findings,
                                                                              emptyStatus,
                                                                              emptyMessage,
                                                                              jumpLinksByFindingIdentity);
    if (externalSnapshot != nil) {
        return externalSnapshot;
    }

    return SlateRuntimeReviewPaneUnavailableSnapshot(paneKey,
                                                 title,
                                                 emptyStatus,
                                                 emptyMessage,
                                                 jumpLinksByFindingIdentity,
                                                 @"runtime.review_bad_contract",
                                                 @"SlateReviewRuntime did not return a usable pane readiness contract.");
}

+ (NSDictionary *)reviewSnapshotWithContext:(NSDictionary *)context
                             canonicalReport:(NSDictionary *)canonicalReport
                                  activePane:(NSString *)activePane
{
    NSDictionary *externalSnapshot = SlateRuntimeReviewSnapshotFromExecutable(context, canonicalReport, activePane);
    if (externalSnapshot != nil) {
        return externalSnapshot;
    }

    return SlateRuntimeReviewUnavailableSnapshot(context,
                                             activePane,
                                             @"runtime.review_missing",
                                             @"SlateReviewRuntime is missing from Slate.app/Contents/MacOS.");
}

+ (NSDictionary *)timelineSnapshotWithBounds:(NSRect)bounds
                                    duration:(NSTimeInterval)duration
                                 currentTime:(NSTimeInterval)currentTime
                                   frameRate:(double)frameRate
                              selectionStart:(NSTimeInterval)selectionStart
                                selectionEnd:(NSTimeInterval)selectionEnd
                            sideReadoutWidth:(CGFloat)sideReadoutWidth
                             contentTopInset:(CGFloat)contentTopInset
                                 usableMovie:(BOOL)usableMovie
                       currentTimecodeString:(NSString *)currentTimecodeString
{
    return SlateRuntimeTimelineSnapshotFromExecutable(bounds,
                                                  duration,
                                                  currentTime,
                                                  frameRate,
                                                  selectionStart,
                                                  selectionEnd,
                                                  sideReadoutWidth,
                                                  contentTopInset,
                                                  usableMovie,
                                                  currentTimecodeString);
}

+ (NSDictionary *)commandResultWithCommand:(NSString *)command
                                    payload:(NSDictionary *)payload
                                     result:(id)result
{
    return [NSDictionary dictionaryWithObjectsAndKeys:
            SlateRuntimeCommandResultSchemaVersion1, SlateRuntimeCommandResultKeySchemaVersion,
            SlateRuntimeStringOrEmpty(command), SlateRuntimeCommandResultKeyCommand,
            SlateRuntimeDictionaryOrEmpty(payload), SlateRuntimeCommandResultKeyPayload,
            [NSNumber numberWithBool:YES], SlateRuntimeCommandResultKeyAccepted,
            (result ?: [NSNull null]), SlateRuntimeCommandResultKeyResult,
            nil];
}

+ (NSDictionary *)commandErrorWithCommand:(NSString *)command
                                  payload:(NSDictionary *)payload
                                     code:(NSString *)code
                                  message:(NSString *)message
{
    NSDictionary *error = [NSDictionary dictionaryWithObjectsAndKeys:
                           SlateRuntimeStringOrEmpty(code), SlateRuntimeCommandErrorKeyCode,
                           SlateRuntimeStringOrEmpty(message), SlateRuntimeCommandErrorKeyMessage,
                           nil];
    return [NSDictionary dictionaryWithObjectsAndKeys:
            SlateRuntimeCommandResultSchemaVersion1, SlateRuntimeCommandResultKeySchemaVersion,
            SlateRuntimeStringOrEmpty(command), SlateRuntimeCommandResultKeyCommand,
            SlateRuntimeDictionaryOrEmpty(payload), SlateRuntimeCommandResultKeyPayload,
            [NSNumber numberWithBool:NO], SlateRuntimeCommandResultKeyAccepted,
            error, SlateRuntimeCommandResultKeyError,
            [NSNull null], SlateRuntimeCommandResultKeyResult,
            nil];
}

+ (NSDictionary *)leaseStatus
{
    NSString *path = SlateRuntimeValidationRuntimeExecutablePath();
    if (path == nil) return @{@"app": @NO, @"package": @NO, @"message": @"Lease runtime unavailable"};
    NSDictionary *result = SlateRuntimeRunExecutable(path, @[@"--lease-status"], nil);
    NSData *data = SlateRuntimeProcessData(result, SlateRuntimeProcessResultStdoutDataKey);
    id status = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL] : nil;
    return [status isKindOfClass:[NSDictionary class]]
        ? status : @{@"app": @NO, @"package": @NO, @"message": @"Lease status unavailable"};
}

+ (NSDictionary *)runtimeAcquisitionStatus
{
    BOOL validationRuntimeAvailable = (SlateRuntimeValidationRuntimeExecutablePath() != nil);
    BOOL packageRuntimeAvailable = (SlateRuntimePackageRuntimeExecutablePath() != nil);
    BOOL trackRuntimeAvailable = (SlateRuntimeTrackRuntimeExecutablePath() != nil);
    BOOL chapterRuntimeAvailable = (SlateRuntimeChapterRuntimeExecutablePath() != nil);
    BOOL reviewRuntimeAvailable = (SlateRuntimeReviewRuntimeExecutablePath() != nil);
    BOOL timelineRuntimeAvailable = (SlateRuntimeTimelineRuntimeExecutablePath() != nil);
    BOOL anyRuntimeAvailable = (validationRuntimeAvailable || packageRuntimeAvailable || trackRuntimeAvailable || chapterRuntimeAvailable || reviewRuntimeAvailable || timelineRuntimeAvailable);
    BOOL allRuntimeAvailable = (validationRuntimeAvailable && packageRuntimeAvailable && trackRuntimeAvailable && chapterRuntimeAvailable && reviewRuntimeAvailable && timelineRuntimeAvailable);
    NSString *message = nil;
    if (allRuntimeAvailable) {
        message = @"Validation, package, track, chapter, review, and timeline runtime artifacts are available.";
    } else if (anyRuntimeAvailable) {
        NSMutableArray *availableNames = [NSMutableArray array];
        if (validationRuntimeAvailable) {
            [availableNames addObject:@"validation"];
        }
        if (packageRuntimeAvailable) {
            [availableNames addObject:@"package"];
        }
        if (trackRuntimeAvailable) {
            [availableNames addObject:@"track"];
        }
        if (chapterRuntimeAvailable) {
            [availableNames addObject:@"chapter"];
        }
        if (reviewRuntimeAvailable) {
            [availableNames addObject:@"review"];
        }
        if (timelineRuntimeAvailable) {
            [availableNames addObject:@"timeline"];
        }
        message = [NSString stringWithFormat:@"%@ runtime artifact%@ available; unavailable runtime-backed surfaces report structured errors.",
                   [[availableNames componentsJoinedByString:@" and "] capitalizedString],
                   ([availableNames count] == 1 ? @" is" : @"s are")];
    } else {
        message = @"Runtime artifacts are missing; runtime-backed surfaces report structured errors.";
    }

    NSArray *installLocations = [NSArray arrayWithObjects:
                                 @"Slate.app/Contents/MacOS",
                                 nil];
    NSArray *runtimes = [NSArray arrayWithObjects:
                         SlateRuntimeAcquisitionRuntimeEntryWithStatus(SlateRuntimeNameValidation,
                                                                    @"SlateValidationRuntime",
                                                                    validationRuntimeAvailable ? SlateRuntimeAcquisitionStatusAvailable : SlateRuntimeAcquisitionStatusMissing),
                         SlateRuntimeAcquisitionRuntimeEntryWithStatus(SlateRuntimeNamePackage,
                                                                    @"SlatePackageRuntime",
                                                                    packageRuntimeAvailable ? SlateRuntimeAcquisitionStatusAvailable : SlateRuntimeAcquisitionStatusMissing),
                         SlateRuntimeAcquisitionRuntimeEntryWithStatus(SlateRuntimeNameTrack,
                                                                    @"SlateTrackRuntime",
                                                                    trackRuntimeAvailable ? SlateRuntimeAcquisitionStatusAvailable : SlateRuntimeAcquisitionStatusMissing),
                         SlateRuntimeAcquisitionRuntimeEntryWithStatus(SlateRuntimeNameChapter,
                                                                    @"SlateChapterRuntime",
                                                                    chapterRuntimeAvailable ? SlateRuntimeAcquisitionStatusAvailable : SlateRuntimeAcquisitionStatusMissing),
                         SlateRuntimeAcquisitionRuntimeEntryWithStatus(SlateRuntimeNameReview,
                                                                    @"SlateReviewRuntime",
                                                                    reviewRuntimeAvailable ? SlateRuntimeAcquisitionStatusAvailable : SlateRuntimeAcquisitionStatusMissing),
                         SlateRuntimeAcquisitionRuntimeEntryWithStatus(SlateRuntimeNameTimeline,
                                                                    @"SlateTimelineRuntime",
                                                                    timelineRuntimeAvailable ? SlateRuntimeAcquisitionStatusAvailable : SlateRuntimeAcquisitionStatusMissing),
                         nil];

    return [NSDictionary dictionaryWithObjectsAndKeys:
            SlateRuntimeAcquisitionSchemaVersion1, SlateRuntimeAcquisitionKeySchemaVersion,
            [NSNumber numberWithBool:allRuntimeAvailable], SlateRuntimeAcquisitionKeyOK,
            allRuntimeAvailable ? SlateRuntimeAcquisitionModeExternal : (anyRuntimeAvailable ? SlateRuntimeAcquisitionModeHybrid : SlateRuntimeAcquisitionModeInProcess), SlateRuntimeAcquisitionKeyMode,
            message, SlateRuntimeAcquisitionKeyMessage,
            installLocations, SlateRuntimeAcquisitionKeyInstallLocations,
            runtimes, SlateRuntimeAcquisitionKeyRuntimes,
            @"Replace Slate.app with a complete build that includes its signed runtime helpers.", SlateRuntimeAcquisitionKeyDownloadHint,
            nil];
}

@end
