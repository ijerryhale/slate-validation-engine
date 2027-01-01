// A focused regression for the paint order of two overlapping subtitle tracks.

#include <stdlib.h>
#include <string.h>
#import <Cocoa/Cocoa.h>
#import "Slate.h"
#import "AppController.h"
#import "WorkspaceWindowController+PaneHost.h"
#import "PlayerView.h"
#import "TrackViewController.h"
#import "Subtitle/SMSubtitleSupport.h"

static WorkspaceWindowController *workspace;
static PlayerView *player;
static TrackViewController *tracks;

static void check(BOOL passed, NSString *message)
{
    if (passed) return;
    fprintf(stderr, "FAIL %s\n", message.UTF8String);
    exit(EXIT_FAILURE);
}

static void checkpoint(const char *message)
{
    printf("PASS %s\n", message);
    fflush(stdout);
}

static void onMain(dispatch_block_t block)
{
    dispatch_sync(dispatch_get_main_queue(), ^{
        @autoreleasepool { block(); }
    });
}

static void waitFor(NSString *message, BOOL (^condition)(void))
{
    NSTimeInterval deadline = NSProcessInfo.processInfo.systemUptime + 8;
    while (NSProcessInfo.processInfo.systemUptime < deadline) {
        __block BOOL ready = NO;
        onMain(^{ ready = condition(); });
        if (ready) return;
        [NSThread sleepForTimeInterval:.025];
    }
    check(NO, message);
}

static NSView *overlay(void)
{
    return [player valueForKey:@"subtitleOverlayView"];
}

static NSArray<SMSubtitleRenderEntry *> *activeEntries(void)
{
    SMSubtitleOverlayCache *cache = [player valueForKey:@"subtitleOverlayCache"];
    return cache.composition.entries;
}

static NSString *regionKey(NSUInteger sidecarID)
{
    return [NSString stringWithFormat:@"region:%lu:shared", sidecarID];
}

static NSView *clipForEntry(SMSubtitleRenderEntry *entry)
{
    NSDictionary *labels = [overlay() valueForKey:@"regionLabels"];
    NSTextField *label = labels[entry.key];
    NSView *clip = label.superview;
    check(clip.superview == overlay() && !label.isHidden && [label.stringValue isEqual:entry.text.string],
          [NSString stringWithFormat:@"expected an attached subtitle view for %@", entry.key]);
    return clip;
}

static void seekTo(NSTimeInterval target)
{
    onMain(^{ [workspace seekTimelineImmediatelyToTime:target]; });
    waitFor([NSString stringWithFormat:@"player reaches %.1f s", target], ^BOOL {
        return fabs(CMTimeGetSeconds(player.player.currentTime) - target) < .015;
    });
    // The player clock can settle before the subtitle overlay refreshes.
    [NSThread sleepForTimeInterval:.10];
}

static NSString *importAlertText(NSView *view)
{
    if ([view isKindOfClass:NSTextField.class]) {
        return [(NSTextField *)view stringValue];
    }
    NSMutableArray *parts = [NSMutableArray array];
    for (NSView *child in view.subviews) {
        NSString *text = importAlertText(child);
        if (text.length > 0) [parts addObject:text];
    }
    return [parts componentsJoinedByString:@" "];
}

static NSUInteger importSubtitle(NSString *path)
{
    check([NSFileManager.defaultManager isReadableFileAtPath:path],
          [NSString stringWithFormat:@"fixture is missing or unreadable at %@", path]);
    NSURL *url = [NSURL fileURLWithPath:path];
    __block NSUInteger before = 0;
    onMain(^{
        before = player.movie.subtitleSidecarTracks.count;
        [tracks createReferenceTrack:@[url]];
    });

    __block NSUInteger sidecarID = 0;
    waitFor([NSString stringWithFormat:@"import %@", path.lastPathComponent], ^BOOL {
        NSString *alert = importAlertText(workspace.window.attachedSheet.contentView);
        check(alert.length == 0, alert);
        NSArray *sidecars = player.movie.subtitleSidecarTracks;
        if (sidecars.count != before + 1) return NO;
        sidecarID = [sidecars.lastObject subtitleSidecarID];
        return sidecarID > 0;
    });
    return sidecarID;
}

static void expectBluePixel(NSTimeInterval time)
{
    NSView *host = overlay();
    NSRect bounds = host.bounds;
    NSRect picture = [host convertRect:player.movieBounds fromView:player];
    check(!NSIsEmptyRect(picture), @"video picture has a visible area");
    NSBitmapImageRep *bitmap = [host bitmapImageRepForCachingDisplayInRect:bounds];
    check(bitmap != nil, @"capture the subtitle overlay");
    [host cacheDisplayInRect:bounds toBitmapImageRep:bitmap];

    // Sample the shared colored background away from either cue's glyphs.
    CGFloat x = (NSMinX(picture) + .75 * NSWidth(picture) - NSMinX(bounds)) / NSWidth(bounds);
    CGFloat pictureTop = host.isFlipped ? NSMinY(picture) - NSMinY(bounds) : NSMaxY(bounds) - NSMaxY(picture);
    CGFloat y = (pictureTop + .22 * NSHeight(picture)) / NSHeight(bounds);
    NSColor *pixel = [[bitmap colorAtX:(NSInteger)(x * bitmap.pixelsWide) y:(NSInteger)(y * bitmap.pixelsHigh)]
                      colorUsingColorSpace:NSColorSpace.sRGBColorSpace];
    check(pixel.alphaComponent > .9 && pixel.blueComponent > pixel.redComponent + .35,
          [NSString stringWithFormat:@"%.1f s expected blue at the overlap, sampled %@", time, pixel]);
}

static NSView *expectOverlap(NSUInteger red, NSUInteger blue, NSString *redCue, NSTimeInterval time)
{
    NSArray<SMSubtitleRenderEntry *> *entries = activeEntries();
    SMSubtitleRenderEntry *first = entries.firstObject;
    SMSubtitleRenderEntry *last = entries.lastObject;
    check(entries.count == 2 && [first.key isEqual:regionKey(red)] && [last.key isEqual:regionKey(blue)]
          && [first.text.string isEqual:redCue] && [last.text.string isEqual:@"B"],
          [NSString stringWithFormat:@"%.1f s expected composition %@ then B, got %@",
                                     time, redCue, [entries valueForKeyPath:@"text.string"]]);

    NSView *redClip = clipForEntry(first);
    NSView *blueClip = clipForEntry(last);
    expectBluePixel(time);
    check([overlay().subviews isEqualToArray:@[redClip, blueClip]],
          [NSString stringWithFormat:@"%.1f s expected red clip below blue clip", time]);
    return blueClip;
}

static void runChecks(void)
{
    NSDictionary *environment = NSProcessInfo.processInfo.environment;
    NSString *movie = environment[@"SLATE_PROBE_MOVIE"];
    NSString *fixtures = environment[@"SLATE_PROBE_FIXTURE_DIR"];
    NSString *scratch = environment[@"SLATE_PROBE_DIR"];
    check(movie.length && fixtures.length && scratch.length, @"launch with the subtitle order run.sh");

    waitFor(@"Slate review window and player are ready", ^BOOL {
        workspace = [(AppController *)NSApp.delegate workspaceController];
        player = workspace.playerView;
        return NSApp.isRunning && player.window != nil;
    });
    onMain(^{
        tracks = [workspace ensureTrackViewControllerLoaded];
        check(tracks != nil, @"load the track controller");
        [(AppController *)NSApp.delegate openInputAtURL:[NSURL fileURLWithPath:movie] inWorkspace:workspace];
    });
    waitFor(@"reference movie is ready", ^BOOL {
        return player.movie && player.player.currentItem.status == AVPlayerItemStatusReadyToPlay
            && !NSIsEmptyRect(player.videoBounds);
    });
    onMain(^{ check(player.movie.subtitleSidecarTracks.count == 0, @"start with no subtitle sidecars"); });

    NSUInteger red = importSubtitle([fixtures stringByAppendingPathComponent:@"a.ttml"]);
    seekTo(1.5);
    NSUInteger blue = importSubtitle([fixtures stringByAppendingPathComponent:@"b.ttml"]);

    __block NSView *blueClip = nil;
    onMain(^{ blueClip = [expectOverlap(red, blue, @"A", 1.5) retain]; });
    checkpoint("1.5 s before gap: both cues active, blue paints on top");

    seekTo(3);
    onMain(^{
        NSArray<SMSubtitleRenderEntry *> *entries = activeEntries();
        check(entries.count == 1 && [entries.firstObject.key isEqual:regionKey(blue)]
              && [overlay().subviews isEqualToArray:@[blueClip]], @"3.0 s expected only the existing blue clip");
        expectBluePixel(3);
    });
    checkpoint("3.0 s in gap: red clears, blue stays visible");

    seekTo(4.5);
    onMain(^{ check(expectOverlap(red, blue, @"A returns", 4.5) == blueClip, @"4.5 s keeps the existing blue clip"); });
    checkpoint("4.5 s after gap: the next red cue returns underneath blue");

    seekTo(1.5);
    onMain(^{
        check(expectOverlap(red, blue, @"A", 1.5) == blueClip, @"backward seek keeps the existing blue clip");
        [blueClip release];
    });
    checkpoint("1.5 s after backward seek: the original cues return with blue still on top");

    NSString *resultPath = [scratch stringByAppendingPathComponent:@"passed"];
    check([@"pass\n" writeToFile:resultPath atomically:YES encoding:NSUTF8StringEncoding error:NULL],
          @"write completion marker");
}

__attribute__((constructor)) static void startProbe(void)
{
    // Helper processes can inherit DYLD_INSERT_LIBRARIES from the test app.
    if (strcmp(getprogname(), "Slate") != 0) return;

    // Let the main queue run AppKit and AVPlayer while the probe waits.
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        @autoreleasepool { runChecks(); }
        exit(EXIT_SUCCESS);
    });
}
