#include <stdlib.h>
#include <string.h>
#import <Cocoa/Cocoa.h>
#import "Slate.h"
#import "AppController.h"
#import "WorkspaceWindowController+PaneHost.h"
#import "WorkspaceWindowController+Timeline.h"
#import "PlayerView.h"
#import "TrackViewController.h"
#import "Subtitle/SMSubtitleSupport.h"

@interface TrackViewController (Acceptance)
- (id)trackCommandItemAtIndex:(NSInteger)row;
- (void)performTrackCommandToggleEnabledAtRow:(NSInteger)row;
- (void)performTrackCommandDeleteRow:(NSInteger)row;
@end

@interface NSTextField (Acceptance)
- (void)updateText:(NSAttributedString *)text content:(NSRect)content alignment:(SMSubtitleBlockAlignment)alignment;
@end

static WorkspaceWindowController *workspace;
static PlayerView *player;
static NSWindow *window;
static TrackViewController *tracks;
static NSString *moviePath, *fixturePath;
static NSRect normalFrame, minimumFrame;

static void check(BOOL passed, NSString *message)
{
    if (!passed) {
        fprintf(stderr, "FAIL %s\n", message.UTF8String);
        exit(1);
    }
}
static void logCheckpoint(NSString *message)
{
    printf("PASS %s\n", message.UTF8String);
    fflush(stdout);
}
static void mainTask(dispatch_block_t block) { dispatch_sync(dispatch_get_main_queue(), block); }
static void waitFor(NSString *message, BOOL (^condition)(void))
{
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:8];
    while (deadline.timeIntervalSinceNow > 0) {
        __block BOOL ready = NO;
        mainTask(^{ ready = condition(); });
        if (ready) return;
        [NSThread sleepForTimeInterval:.025];
    }
    check(NO, message);
}
static NSView *host(void) { return [player valueForKey:@"subtitleOverlayView"]; }
static NSRect picture(void) { return [host() convertRect:player.movieBounds fromView:player]; }
static NSDictionary *labels(void) { return [host() valueForKey:@"regionLabels"]; }
static SMSubtitleOverlayComposition *composition(void) { return [[player valueForKey:@"subtitleOverlayCache"] composition]; }
static SMSubtitleRenderEntry *entryNamed(NSString *key)
{
    for (SMSubtitleRenderEntry *entry in composition().entries)
        if ([entry.key isEqual:key]) return entry;
    return nil;
}
static SMSubtitleRenderEntry *region(NSUInteger sidecar, NSString *name)
{
    return entryNamed([NSString stringWithFormat:@"region:%lu:%@", sidecar, name]);
}
static NSTextField *label(SMSubtitleRenderEntry *entry)
{
    NSTextField *view = entry ? labels()[entry.key] : nil;
    check(view != nil && view.superview.superview == host() && !view.isHidden,
          [NSString stringWithFormat:@"attached subtitle label for %@", entry.key]);
    return view;
}
static BOOL nearRect(NSRect a, NSRect b)
{
    return fabs(NSMinX(a)-NSMinX(b)) < .05 && fabs(NSMinY(a)-NSMinY(b)) < .05
        && fabs(NSWidth(a)-NSWidth(b)) < .05 && fabs(NSHeight(a)-NSHeight(b)) < .05;
}
static NSRect box(CGFloat x, CGFloat y, CGFloat w, CGFloat h)
{
    NSRect p = picture();
    CGFloat top = host().isFlipped ? y : 1 - y - h;
    return NSMakeRect(NSMinX(p) + NSWidth(p)*x, NSMinY(p) + NSHeight(p)*top,
                      NSWidth(p)*w, NSHeight(p)*h);
}
static void checkEntry(SMSubtitleRenderEntry *entry, NSString *text, NSRect expectedClip)
{
    NSTextField *view = label(entry);
    check([entry.text.string isEqual:text] && [view.stringValue isEqual:text],
          [NSString stringWithFormat:@"%@ expected %@, got %@", entry.key, text, view.stringValue]);
    check(nearRect(entry.clipRect, expectedClip) && nearRect(view.superview.frame, expectedClip)
          && view.superview.layer.masksToBounds, [NSString stringWithFormat:@"%@ expected clip %@, got %@",
                                                 entry.key, NSStringFromRect(expectedClip), NSStringFromRect(view.superview.frame)]);
}
static void countEntries(NSUInteger expected)
{
    check(labels().count == expected && host().subviews.count == expected && composition().entries.count == expected,
          [NSString stringWithFormat:@"expected %lu rendered entries; labels %@; composition %@",
           expected, labels().allKeys, [composition().entries valueForKey:@"key"]]);
}
static NSTimeInterval seconds(void) { return CMTimeGetSeconds(player.player.currentTime); }
static void seek(NSTimeInterval target)
{
    mainTask(^{ [workspace seekTimelineImmediatelyToTime:target]; });
    waitFor([NSString stringWithFormat:@"seek to %.3f", target], ^BOOL { return fabs(seconds() - target) < .015; });
    [NSThread sleepForTimeInterval:.10];
}
static void setFrame(NSRect frame)
{
    mainTask(^{ [window setFrame:frame display:YES]; });
    [NSThread sleepForTimeInterval:.2];
    mainTask(^{
        check(fabs(NSWidth(window.frame)-NSWidth(frame)) < .1, @"requested window width");
        [player layoutSubtreeIfNeeded];
        CGSize presentation = player.player.currentItem.presentationSize;
        check(presentation.width > 0 && presentation.height > 0, @"the source picture has a presentation size");
        NSRect expected = AVMakeRectWithAspectRatioInsideRect(presentation, player.bounds);
        NSRect video = player.videoBounds;
        // AVKit aligns the rendered picture to pixels.
        check(fabs(NSMinX(video) - NSMinX(expected)) <= 1 && fabs(NSMinY(video) - NSMinY(expected)) <= 1
              && fabs(NSWidth(video) - NSWidth(expected)) <= 1 && fabs(NSHeight(video) - NSHeight(expected)) <= 1,
              [NSString stringWithFormat:@"source %@ fits the player, expected %@, got %@",
                                         NSStringFromSize(presentation), NSStringFromRect(expected), NSStringFromRect(video)]);
    });
}
static NSBitmapImageRep *snapshot(NSView *view)
{
    NSBitmapImageRep *rep = [view bitmapImageRepForCachingDisplayInRect:view.bounds];
    check(rep != nil, @"allocate AppKit overlay bitmap");
    [view cacheDisplayInRect:view.bounds toBitmapImageRep:rep];
    return rep;
}
static NSRect ink(NSBitmapImageRep *rep)
{
    NSRect bounds = NSZeroRect;
    for (NSInteger y = 0; y < rep.pixelsHigh; y++) {
        for (NSInteger x = 0; x < rep.pixelsWide; x++) {
            NSUInteger values[4] = {};
            [rep getPixel:values atX:x y:y];
            if ((rep.hasAlpha ? values[rep.samplesPerPixel-1] : values[0]) > 28)
                bounds = NSUnionRect(bounds, NSMakeRect(x, y, 1, 1));
        }
    }
    return bounds;
}
static NSRect rangeInk(SMSubtitleRenderEntry *entry, NSRange range)
{
    NSTextField *view = label(entry);
    NSRect content = [view convertRect:entry.contentRect fromView:host()];
    NSMutableAttributedString *text = [[entry.text mutableCopy] autorelease];
    [text removeAttribute:@"SMTTMLParagraphPaint" range:NSMakeRange(0, text.length)];
    [text removeAttribute:@"SMTTMLInlinePaint" range:NSMakeRange(0, text.length)];
    [text addAttribute:NSForegroundColorAttributeName value:NSColor.clearColor range:NSMakeRange(0, text.length)];
    [text addAttribute:NSForegroundColorAttributeName value:NSColor.whiteColor range:range];
    [view updateText:text content:content alignment:entry.blockAlignment];
    NSRect bounds = ink(snapshot(view.superview));
    [view updateText:entry.text content:content alignment:entry.blockAlignment];
    return bounds;
}
static NSRect wordInk(SMSubtitleRenderEntry *entry, NSString *word)
{
    NSRange range = [entry.text.string rangeOfString:word];
    check(range.location != NSNotFound, [NSString stringWithFormat:@"find %@ in %@", word, entry.text.string]);
    return rangeInk(entry, range);
}
static NSArray *sidecars(void) { return player.movie.subtitleSidecarTracks; }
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

static NSUInteger importFixture(NSString *relative)
{
    NSURL *url = [NSURL fileURLWithPath:(relative.isAbsolutePath ? relative : [fixturePath stringByAppendingPathComponent:relative])];
    __block NSUInteger before = 0;
    mainTask(^{ before = sidecars().count; [tracks createReferenceTrack:@[url]]; });
    waitFor([NSString stringWithFormat:@"normal reference import of %@", relative], ^BOOL {
        NSString *alert = importAlertText(window.attachedSheet.contentView);
        check(alert.length == 0, alert);
        return sidecars().count == before + 1;
    });
    __block NSUInteger sidecar = 0;
    mainTask(^{ sidecar = [sidecars().lastObject subtitleSidecarID]; });
    check(sidecar > 0, @"import receives a session sidecar ID");
    return sidecar;
}
static NSInteger rowForSidecar(NSUInteger sidecar)
{
    for (NSInteger i = 0; i < tracks.tracks.numberOfRows; i++) {
        SMTrack *track = [[tracks trackCommandItemAtIndex:i] valueForKey:@"track"];
        if (track.subtitleSidecarID == sidecar) return i;
    }
    return NSNotFound;
}
static void toggle(NSUInteger sidecar)
{
    mainTask(^{
        NSInteger row = rowForSidecar(sidecar);
        check(row != NSNotFound, @"find track row for individual toggle");
        [tracks performTrackCommandToggleEnabledAtRow:row];
    });
}
static void removeTrack(NSUInteger sidecar)
{
    mainTask(^{
        NSInteger row = rowForSidecar(sidecar);
        check(row != NSNotFound, @"find track row for removal");
        [tracks performTrackCommandDeleteRow:row];
        check(rowForSidecar(sidecar) == NSNotFound, @"removed track leaves the table");
    });
}
static void openReference(void)
{
    mainTask(^{
        [(AppController *)NSApp.delegate openInputAtURL:[NSURL fileURLWithPath:moviePath] inWorkspace:workspace];
    });
    waitFor(@"reference movie is ready", ^BOOL {
        return player.movie && player.player.currentItem.status == AVPlayerItemStatusReadyToPlay
            && !NSIsEmptyRect(player.videoBounds);
    });
    mainTask(^{ countEntries(0); check(sidecars().count == 0 && host().isHidden, @"new movie clears old overlay and sidecars"); });
}

static void testFallbackAndTimedSpan(void)
{
    NSUInteger srt = importFixture(@"valid/srt/inline-formatting.srt");
    NSUInteger ttml = importFixture(@"valid/ttml/timed-spans-playback.ttml");
    NSUInteger scc = importFixture(@"valid/scc/caption-basic.scc");
    seek(4.0);
    mainTask(^{
        countEntries(3);
        SMSubtitleRenderEntry *cap = entryNamed([NSString stringWithFormat:@"cea608:%lu",scc]);
        check(cap.mode == SMSubtitleRenderModeCEA608 && [label(cap).stringValue containsString:@"MARA"]
              && nearRect(cap.clipRect, picture()) && NSContainsRect(picture(), cap.contentRect)
              && [(NSTextFieldCell *)label(cap).cell alignment] == NSTextAlignmentLeft, @"CEA-608 grid, caption text, and left alignment");
        printf("SCC @ 4 s: %s, grid %s\n", cap.text.string.UTF8String, NSStringFromRect(cap.contentRect).UTF8String);
    });
    toggle(scc);
    for (NSUInteger stage = 0; stage < 3; stage++) {
        setFrame(stage == 1 ? minimumFrame : normalFrame);
        mainTask(^{
            countEntries(2);
            SMSubtitleRenderEntry *s = entryNamed(@"fallback:srt");
            SMSubtitleRenderEntry *t = entryNamed(@"fallback:ttml:0");
            check([label(t).stringValue isEqual:@"BASE FIRST TAIL"] && !NSIsEmptyRect(ink(snapshot(label(t).superview))),
                  @"shaped TTML text paints in its own fallback band");
            NSRange underlined = [label(s).stringValue rangeOfString:@"Underline"];
            NSTextFieldCell *cell = (NSTextFieldCell *)label(s).cell;
            check(underlined.location != NSNotFound && cell.drawsBackground && cell.backgroundColor.alphaComponent > .3
                  && cell.alignment == NSTextAlignmentCenter && [[cell.attributedStringValue attribute:NSUnderlineStyleAttributeName
                       atIndex:underlined.location effectiveRange:NULL] integerValue] == NSUnderlineStyleSingle,
                  @"SRT centered dark backing and underline");
            NSBitmapImageRep *paint = snapshot(label(s));
            NSColor *corner = [[paint colorAtX:2 y:2] colorUsingColorSpace:NSColorSpace.sRGBColorSpace];
            check(corner.alphaComponent > .28 && corner.redComponent < .18, @"SRT backing paints in the actual text field");
            check(NSContainsRect(picture(), s.clipRect) && NSContainsRect(picture(), t.clipRect)
                  && !NSIntersectsRect(s.clipRect, t.clipRect)
                  && fabs(NSMidX(s.contentRect)-NSMidX(picture())) < .05
                  && (host().isFlipped ? NSMidY(s.clipRect) > NSMidY(t.clipRect) : NSMidY(s.clipRect) < NSMidY(t.clipRect)),
                  @"mixed fallback is centered with SRT below TTML and disjoint clips");
        });
    }
    toggle(ttml);
    mainTask(^{ countEntries(1); check(entryNamed(@"fallback:srt") != nil, @"SRT alone"); });
    toggle(srt);
    toggle(scc);
    mainTask(^{ countEntries(1); check(composition().entries.firstObject.mode == SMSubtitleRenderModeCEA608, @"SCC alone"); });
    toggle(scc);
    toggle(ttml);
    mainTask(^{ countEntries(1); check([label(entryNamed(@"fallback:ttml:0")).stringValue isEqual:@"BASE FIRST TAIL"], @"TTML alone"); });

    NSDictionary *checkpoints = @{@1.9:@"BASE TAIL",@2.1:@"BASE FIRST TAIL",@4.9:@"BASE FIRST TAIL",
                                  @5.1:@"BASE FIRST SECOND TAIL",@7.9:@"BASE FIRST SECOND TAIL",
                                  @8.1:@"BASE SECOND TAIL",@10.1:@"BASE TAIL"};
    for (NSNumber *time in @[@1.9,@2.1,@4.9,@5.1,@7.9,@8.1,@10.1,@5.1,@2.1]) {
        seek(time.doubleValue);
        mainTask(^{ countEntries(1); check([label(entryNamed(@"fallback:ttml:0")).stringValue isEqual:checkpoints[time]],
                                          [NSString stringWithFormat:@"timed span state at %@", time]); });
    }
    seek(4.7);
    mainTask(^{ [player togglePlayPause:nil]; });
    waitFor(@"normal play crosses the overlapping span at 5 seconds", ^BOOL {
        return seconds() >= 5.05 && [entryNamed(@"fallback:ttml:0").text.string isEqual:@"BASE FIRST SECOND TAIL"];
    });
    __block double pausedAt;
    mainTask(^{ [player togglePlayPause:nil]; pausedAt = seconds(); });
    [NSThread sleepForTimeInterval:.25];
    mainTask(^{ check(player.player.rate == 0 && fabs(seconds()-pausedAt) < .05, @"pause preserves time and active overlay"); });
    removeTrack(ttml);
    mainTask(^{ countEntries(0); check(host().isHidden, @"remove active track clears view"); });
    NSUInteger reimport = importFixture(@"valid/ttml/timed-spans-playback.ttml");
    mainTask(^{ countEntries(1); check(reimport != ttml && [entryNamed(@"fallback:ttml:0").text.string isEqual:@"BASE FIRST SECOND TAIL"], @"reimport restores the current cue"); });
    seek(12.1);
    mainTask(^{ countEntries(0); check(host().isHidden, @"timed-span track clears at end"); });
    logCheckpoint(@"mixed fallback, SRT backing and underline, SCC grid, individual toggles, span overlap, live play/pause, forward/back seeks, and removal/reimport");
}

static void testITT(void)
{
    openReference();
    NSUInteger itt = importFixture(@"valid/itt/region-layout.itt");
    seek(2.0);
    mainTask(^{
        countEntries(2);
        checkEntry(region(itt, @"upper"), @"BODY INHERITED UPPER REGION", box(.08,.08,.84,.18));
        checkEntry(region(itt, @"lower"), @"DIV INHERITED LOWER REGION", box(.08,.72,.84,.20));
        check(!NSIsEmptyRect(ink(snapshot(label(region(itt, @"upper")).superview))), @"iTT draws positioned text");
    });
    seek(5.0);
    mainTask(^{ countEntries(1); checkEntry(region(itt, @"upper"), @"PARAGRAPH OVERRIDE TO UPPER", box(.08,.08,.84,.18)); });
    seek(7.0);
    mainTask(^{ countEntries(1); checkEntry(entryNamed(@"fallback:ttml:0"), @"UNRESOLVED DIV REGION", picture()); });
    seek(9.0);
    mainTask(^{ countEntries(1); checkEntry(entryNamed(@"fallback:ttml:0"), @"UNRESOLVED PARAGRAPH REGION", picture()); });
    seek(10.1);
    mainTask(^{ countEntries(0); check(host().isHidden, @"iTT clears"); });
    logCheckpoint(@"iTT inherited and overridden regions, centered fallback for unresolved regions, and cue clear");
}

static void testParagraphOrder(void)
{
    openReference();
    NSString *path = [[NSProcessInfo.processInfo.environment objectForKey:@"SLATE_SUB25_PROBE"] stringByAppendingPathComponent:@"paragraph-order.ttml"];
    NSString *xml = @"<tt xmlns:s='http://www.w3.org/ns/ttml#styling'><head><layout>"
                    "<region xml:id='shared' s:origin='10% 20%' s:extent='80% 60%'/></layout></head>"
                    "<body><div region='shared'><p begin='0s' end='10s'>FIRST<span begin='4s' end='6s'> timed</span></p>"
                    "<p begin='0s' end='10s'>SECOND</p></div></body></tt>";
    check([xml writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:NULL], @"write temporary two-paragraph fixture");
    NSUInteger ttml = importFixture(path);
    for (NSNumber *time in @[@3.9,@4.1,@5.9,@6.1,@4.1,@3.9]) {
        seek(time.doubleValue);
        mainTask(^{
            countEntries(1);
            double t = time.doubleValue;
            checkEntry(region(ttml, @"shared"), t >= 4.0 && t < 6.0 ? @"FIRST timed\nSECOND" : @"FIRST\nSECOND",
                       box(.1,.2,.8,.6));
        });
    }
    logCheckpoint(@"two same-region paragraphs keep source order across both timed-span boundaries and a backward seek");
}

#include "layout-checks.m"

static void runChecks(void)
{
    NSDictionary *env = NSProcessInfo.processInfo.environment;
    moviePath = [env[@"SLATE_SUB25_MOVIE"] copy];
    NSString *scratch = env[@"SLATE_SUB25_PROBE"];
    check(moviePath.length && scratch.length, @"launch with the SUB25 run.sh");
    fixturePath = [[moviePath.stringByDeletingLastPathComponent.stringByDeletingLastPathComponent.stringByDeletingLastPathComponent
        stringByAppendingPathComponent:@"media_sub"] copy];
    waitFor(@"Slate review window and player are ready", ^BOOL {
        workspace = [(AppController *)NSApp.delegate workspaceController];
        player = workspace.playerView;
        window = workspace.window;
        return NSApp.isRunning && player.window == window && window != nil;
    });
    mainTask(^{
        tracks = [workspace ensureTrackViewControllerLoaded];
        check(tracks != nil, @"load the track controller");
        normalFrame = window.frame;
        normalFrame.size = NSMakeSize(1280, 1000);
        minimumFrame = normalFrame;
        minimumFrame.size = window.minSize;
    });
    openReference();
    mainTask(^{
        NSSize source = player.player.currentItem.presentationSize;
        check(source.width > 0 && fabs(source.width * 9.0 - source.height * 16.0) < .05,
              @"the generated movie presents a 16:9 picture");
    });
    setFrame(normalFrame);
    testFallbackAndTimedSpan();
    testITT();
    testParagraphOrder();
    testWrap();
    testWritingModes();
    testBackgrounds();

    NSString *resultPath = [scratch stringByAppendingPathComponent:@"passed"];
    check([@"pass\n" writeToFile:resultPath atomically:YES encoding:NSUTF8StringEncoding error:NULL],
          @"write completion marker");
    logCheckpoint(@"SUB25 live subtitle acceptance");
}

__attribute__((constructor)) static void startProbe(void)
{
    // Helper processes can inherit DYLD_INSERT_LIBRARIES from the test app.
    if (strcmp(getprogname(), "Slate") != 0) return;

    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 750 * NSEC_PER_MSEC), dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        @autoreleasepool { runChecks(); }
        exit(0);
    });
}
