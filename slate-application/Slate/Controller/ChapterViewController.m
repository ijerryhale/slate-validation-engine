//
//  ChapterViewController.m
//  Slate
//
//  Created by Jerry Hale on 3/20/26
//  Copyright (c) 2026 Jerry Hale. All rights reserved.

#import "DictionaryKeys.h"

#import "MediaSupport/SMCropDetector.h"
#import "WorkspaceWindowController.h"
#import "WorkspaceWindowController+Crop.h"
#import "WorkspaceWindowController+Status.h"
#import "WorkspaceWindowController+Package.h"
#import "Validation/SMValidationCanonicalDictionaryKeys.h"
#import "Validation/SMValidationFindingCodes.h"
#import "Runtime/SlateChapterSnapshotContract.h"
#import "Runtime/SlateReviewSnapshotContract.h"
#import "Runtime/SlateRuntimeBridge.h"

#import "PlayerView.h"

#import "ChapterViewController.h"
#import "UtilLayoutMetrics.h"
#import "UtilInspectorRailContract.h"
#import "UtilReadinessRailPresenter.h"
#import "VertCenterTextFieldCell.h"

#pragma mark - Local Types and Keys

typedef NS_ENUM(NSInteger, SMChapterCropMode) {
    SMChapterCropModeManual = 0,
    SMChapterCropModeConservativeAuto = 1,
    SMChapterCropModeNone = 2,
};

static BOOL SMChapterStringHasContent(NSString *value)
{
    if (![value isKindOfClass:[NSString class]]) {
        return NO;
    }

    return [[value stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] length] > 0;
}

static NSString *SlateChapterSnapshotRawString(id value)
{
    if ([value isKindOfClass:[NSString class]]) {
        return value;
    }
    if ([value respondsToSelector:@selector(stringValue)]) {
        return [value stringValue];
    }
    return @"";
}

static NSString *SlateChapterSnapshotSafeString(id value)
{
    NSString *stringValue = SlateChapterSnapshotRawString(value);
    return ([stringValue length] > 0) ? stringValue : @"(none)";
}

static NSString *SlateChapterSnapshotRowString(NSDictionary *row, NSString *key)
{
    return SlateChapterSnapshotRawString([row objectForKey:key]);
}

static BOOL SlateChapterSnapshotRowBool(NSDictionary *row, NSString *key)
{
    id value = [row objectForKey:key];
    return [value respondsToSelector:@selector(boolValue)] ? [value boolValue] : NO;
}

static NSImage *SMChapterImageScaledToWidth(NSImage *image, CGFloat width)
{
    if (image == nil || width <= 0.0 || [image size].height <= 0.0) {
        return nil;
    }

    NSSize oldSize = [image size];
    CGFloat ratio = oldSize.width / oldSize.height;
    NSSize size = NSMakeSize(width, width / ratio);
    if (fmod(round(size.height), 2.0) == 1.0) {
        size.height = round(size.height) + 1.0;
    }

    NSImage *resizedImage = [[NSImage alloc] initWithSize:size];
    [resizedImage lockFocus];
    [[NSGraphicsContext currentContext] setImageInterpolation:NSImageInterpolationHigh];
    [image drawInRect:NSMakeRect(0.0, 0.0, size.width, size.height)
             fromRect:NSMakeRect(0.0, 0.0, oldSize.width, oldSize.height)
            operation:NSCompositeSourceOver
             fraction:1.0];
    [resizedImage unlockFocus];

    return [resizedImage autorelease];
}

static NSImage *SMChapterRescaledImage(NSImage *image, NSString **scaleString)
{
    CGFloat scaledWidth = 640.0;
    NSString *label = @"SD NTSC 4x3 scaled to 640";

    if ([image size].width < 660.0) {
        /* default */
    } else if ([image size].width < 874.0 && [image size].width > 800.0) {
        scaledWidth = 854.0;
        label = @"SD NTSC 16x9 1.78 scaled to 854";
    } else if ([image size].width < 801.0 && [image size].width > 770.0) {
        scaledWidth = 796.0;
        label = @"SD NTSC 16x9 1.78 scaled to 796";
    } else if ([image size].width < 771.0 && [image size].width > 700.0) {
        scaledWidth = 768.0;
        label = @"SD PAL 16x9 1.33  scaled to 768";
    } else if ([image size].width < 971.0 && [image size].width > 900.0) {
        scaledWidth = 956.0;
        label = @"SD PAL 16x9 1.66  scaled to 956";
    } else if ([image size].width < 1044.0 && [image size].width > 970.0) {
        scaledWidth = 1024.0;
        label = @"SD PAL 16x9 1.78 scaled to 1024";
    } else if ([image size].width < 1940.0 && [image size].width > 1820.0) {
        scaledWidth = 1920.0;
        label = @"HD 1.78 scaled to 1920";
    } else if ([image size].width < 1821.0 && [image size].width > 1460.0) {
        scaledWidth = 1792.0;
        label = @"HD 1.66 scaled to 1792";
    } else if ([image size].width < 1461.0 && [image size].width > 1390.0) {
        scaledWidth = 1440.0;
        label = @"HD 1.33 scaled to 1440";
    }

    if (scaleString != NULL) {
        *scaleString = label;
    }

    return SMChapterImageScaledToWidth(image, scaledWidth);
}

static NSImage *SMChapterImageFromRect(NSImage *image, CGRect rect)
{
    if (image == nil || rect.size.width <= 0.0 || rect.size.height <= 0.0) {
        return nil;
    }

    NSSize size = NSMakeSize(rect.size.width, rect.size.height);
    NSAffineTransform *transform = [NSAffineTransform transform];
    [transform translateXBy:-rect.origin.x yBy:-rect.origin.y];

    NSImage *canvas = [[NSImage alloc] initWithSize:[transform transformSize:size]];
    [canvas lockFocus];
    [transform concat];

    NSImageRep *rep = [image bestRepresentationForDevice:nil];
    [rep drawAtPoint:NSZeroPoint];
    [canvas unlockFocus];

    return [canvas autorelease];
}

static long long SlateChapterSnapshotRowLongLong(NSDictionary *row, NSString *key)
{
    id value = [row objectForKey:key];
    return [value respondsToSelector:@selector(longLongValue)] ? [value longLongValue] : 0;
}

static NSDictionary *SMChapterCanonicalFindingWithCode(NSArray *findings, NSString *code)
{
    for (NSDictionary *finding in findings) {
        if (![finding isKindOfClass:[NSDictionary class]]) {
            continue;
        }

        NSString *findingCode = [finding objectForKey:SMValidationFindingKeyCode];
        if (SMChapterStringHasContent(code) && [findingCode isEqualToString:code]) {
            return finding;
        }
    }

    return nil;
}

static NSDictionary *SMChapterDetailsPairDictionary(NSString *key, id value)
{
    if (key.length == 0) {
        return nil;
    }
    return [NSDictionary dictionaryWithObjectsAndKeys:
            key, SlateChapterSnapshotDetailKeyKey,
            SlateChapterSnapshotSafeString(value), SlateChapterSnapshotDetailKeyValue,
            nil];
}

static void SMChapterAppendDetailsPairToArray(NSMutableArray *pairs, NSString *key, id value)
{
    NSDictionary *pair = SMChapterDetailsPairDictionary(key, value);
    if (pair != nil) {
        [pairs addObject:pair];
    }
}

static void SMChapterAppendDetailsPair(NSMutableString *details, NSString *key, id value)
{
    if (details == nil || key.length == 0) {
        return;
    }
    if ([details length] > 0 && ![details hasSuffix:@"\n"]) {
        [details appendString:@"\n"];
    }
    [details appendFormat:@"%@: %@", key, SlateChapterSnapshotSafeString(value)];
}

static NSInteger SMChapterRowIndexFromFindingScope(NSString *scope)
{
    return SlateInspectorRailRowIndexFromScope(scope,
                                                 [NSArray arrayWithObject:SMValidationScopeChapterRowPrefix]);
}

#pragma mark - Layout Constants

static const CGFloat SMChapterInspectorRailPadding = 8.0;
static const CGFloat SMChapterInspectorPopupHeight = 19.0;
static const CGFloat SMChapterInspectorCropPopupWidth = 116.0;
static const CGFloat SMChapterInspectorCropPopupTopOffset = 4.0;
static const CGFloat SMChapterInspectorZoomPopupWidth = 68.0;
static const CGFloat SMChapterQuadrantCanvasSideLength = 256.0;
static const CGFloat SMChapterTitleColumnMinimumWidth = 118.0;
static const CGFloat SMChapterFixedHeaderColumnHorizontalPadding = 6.0; // 3px left + 3px right
static const CGFloat SMChapterTimeColumnCropTransferWidth = 4.0;
static const CGFloat SMChapterCropColumnBaseWidth = 106.0;

static const CGFloat SMChapterTableEmptyStateInset = 18.0;
static const CGFloat SMChapterTableEmptyStateHeight = 40.0;

static const CGFloat SMChapterInspectorGroupHeaderInsetX = 10.0;
static const CGFloat SMChapterInspectorGroupHeaderTopInset = 6.0;
static const NSInteger SMChapterTableMaximumVisibleRows = 12;
static const CGFloat SMChapterTableRowHeight = 28.0;
static const CGFloat SMChapterTableIntercellVerticalSpacing = 4.0;
static const CGFloat SMChapterTableHeaderHeight = 34.0;

static NSString * const SMChapterReadinessStatusNoPackageLoaded = @"No package loaded";
static NSString * const SMChapterReadinessFindingsToolTipTitle = @"Readiness findings (chapters)";
static NSString * const SMChapterReadinessStatusNoFindings = @"No chapter findings";
static NSString * const SMChapterReadinessEmptyMessageNoFindings = @"No chapter readiness findings.";
static NSString * const SMChapterTableNoRowsMessage = @"No chapter rows are declared in this package.";
static NSString * const SMChapterResizableColumnWidthsDefaultsKey = @"SMChapterResizableColumnWidths";
static NSString * const SMChapterJumpBlockedStatusFormat = @"Chapter row %ld %@ marker %@ exceeds movie duration %@. Jump blocked.";

static BOOL SMChapterColumnWidthIsLocked(NSString *columnIdentifier)
{
    if (![columnIdentifier isKindOfClass:[NSString class]]) {
        return NO;
    }

    return [columnIdentifier isEqualToString:KEY_CHAPTITLE]
        || [columnIdentifier isEqualToString:KEY_MEDIA_CHAPSMPTE]
        || [columnIdentifier isEqualToString:KEY_MEDIA_IMGSMPTE]
        || [columnIdentifier isEqualToString:KEY_ABS_CHAPSMPTE]
        || [columnIdentifier isEqualToString:KEY_ABS_IMGSMPTE]
        || [columnIdentifier isEqualToString:KEY_CROP]
        || [columnIdentifier isEqualToString:KEY_IMAGEFILEPATH];
}

static NSFont *SMChapterTableBodyFont(void)
{
    return [NSFont systemFontOfSize:12.0 weight:NSFontWeightRegular];
}

static NSFont *SMChapterTableHeaderFont(void)
{
    return [NSFont systemFontOfSize:16.0 weight:NSFontWeightSemibold];
}

static CGFloat SMChapterMaximumTableHeightForVisibleRows(void)
{
    CGFloat rowSlotHeight = SMChapterTableRowHeight + SMChapterTableIntercellVerticalSpacing;
    return SMChapterTableHeaderHeight + (rowSlotHeight * (CGFloat)SMChapterTableMaximumVisibleRows);
}

static NSString * const SMChapterInspectorRailPinnedDefaultsKey = @"SMChapterInspectorRailPinned";
static void *SMChapterHasMovieKVOContext = &SMChapterHasMovieKVOContext;

static NSRect SMChapterDefaultRootFrame(void) { return NSMakeRect(0.0, 0.0, 1280.0, SlateWorkspacePrimaryPaneDesignHeight()); }
static NSRect SMChapterDefaultTableScrollFrame(void) { return NSMakeRect(14.0, 14.0, 881.0, 346.0); }
static NSRect SMChapterDefaultQuadrantFrame(void)
{
    return NSMakeRect(960.0, 128.0, SMChapterQuadrantCanvasSideLength, SMChapterQuadrantCanvasSideLength);
}
static NSRect SMChapterDefaultJumpToImageTimeFrame(void) { return NSMakeRect(1092.0, 18.0, 142.0, 18.0); }
static NSRect SMChapterDefaultCropModePopupFrame(void) { return NSMakeRect(992.0, 80.0, 116.0, 15.0); }

#pragma mark - Layout Helpers

static CGFloat SMChapterFixedWidthForHeaderTitle(NSString *title)
{
    NSFont *headerFont = SMChapterTableHeaderFont();
    CGFloat textWidth = ceil([title sizeWithAttributes:[NSDictionary dictionaryWithObject:headerFont
                                                                                    forKey:NSFontAttributeName]].width);
    return MAX(1.0, textWidth + SMChapterFixedHeaderColumnHorizontalPadding);
}

#pragma mark - Snapshot Helpers

static NSDictionary *SMChapterScrollSnapshotForScrollView(NSScrollView *scrollView)
{
    if (scrollView == nil) {
        return nil;
    }

    NSClipView *clipView = [scrollView contentView];
    NSRect clipBounds = [clipView bounds];
    return [NSDictionary dictionaryWithObjectsAndKeys:
            [NSNumber numberWithDouble:clipBounds.origin.x], @"x",
            [NSNumber numberWithDouble:clipBounds.origin.y], @"y",
            nil];
}

static void SMChapterRestoreScrollSnapshotForScrollView(NSScrollView *scrollView, NSDictionary *snapshot)
{
    if (scrollView == nil || ![snapshot isKindOfClass:[NSDictionary class]]) {
        return;
    }

    NSNumber *xValue = [snapshot objectForKey:@"x"];
    NSNumber *yValue = [snapshot objectForKey:@"y"];
    if (![xValue isKindOfClass:[NSNumber class]] || ![yValue isKindOfClass:[NSNumber class]]) {
        return;
    }

    NSClipView *clipView = [scrollView contentView];
    NSRect proposedBounds = [clipView bounds];
    proposedBounds.origin = NSMakePoint([xValue doubleValue], [yValue doubleValue]);
    // AppKit can use a negative origin to make room for the table header.
    NSRect constrainedBounds = [clipView constrainBoundsRect:proposedBounds];
    [clipView scrollToPoint:constrainedBounds.origin];
    [scrollView reflectScrolledClipView:clipView];
}

static NSDictionary *SMChapterProbeRect(NSRect rect)
{
    return [NSDictionary dictionaryWithObjectsAndKeys:
            [NSNumber numberWithDouble:rect.origin.x], @"x",
            [NSNumber numberWithDouble:rect.origin.y], @"y",
            [NSNumber numberWithDouble:rect.size.width], @"w",
            [NSNumber numberWithDouble:rect.size.height], @"h",
            nil];
}

static NSString *SMChapterProbeWidthClassCode(CGFloat workspaceWidth)
{
    switch (SMWorkspaceWidthClassForWidth(workspaceWidth))
    {
        case SMWorkspaceWidthClass2:
            return @"2";
        case SMWorkspaceWidthClass1:
            return @"1";
        case SMWorkspaceWidthClass0:
        default:
            return @"0";
    }
}

#pragma mark - Chapter Quadrant Preview

typedef NS_ENUM(NSInteger, SMChapterCorner) {
    SMChapterCornerTopLeft,
    SMChapterCornerTopRight,
    SMChapterCornerBottomLeft,
    SMChapterCornerBottomRight,
};

static const CGFloat SMChapterQuadrantDisabledAlpha = 0.42;
static const CGFloat SMChapterQuadrantEnabledAlpha = 1.0;
static const NSRect SMChapterFullFrame = {{0.0, 0.0}, {1.0, 1.0}};
static NSString * const SMChapterCapturePath = @"path";
static NSString * const SMChapterCaptureTime = @"time";
static NSString * const SMChapterCaptureCropRect = @"cropRect";

static NSRect SMChapterQuadrantSourceRect(NSSize sourceSize, NSSize targetSize, SMChapterCorner corner)
{
    CGFloat cropWidth = MIN(sourceSize.width, targetSize.width);
    CGFloat cropHeight = MIN(sourceSize.height, targetSize.height);
    CGFloat rightX = MAX(0.0, sourceSize.width - cropWidth);
    CGFloat topY = MAX(0.0, sourceSize.height - cropHeight);

    switch (corner) {
        case SMChapterCornerTopLeft:
            return NSMakeRect(0.0, topY, cropWidth, cropHeight);
        case SMChapterCornerTopRight:
            return NSMakeRect(rightX, topY, cropWidth, cropHeight);
        case SMChapterCornerBottomLeft:
            return NSMakeRect(0.0, 0.0, cropWidth, cropHeight);
        case SMChapterCornerBottomRight:
            return NSMakeRect(rightX, 0.0, cropWidth, cropHeight);
    }

    return NSZeroRect;
}

static NSImage *SMChapterQuadrantCornerImage(NSImage *image, NSImageView *imageView, SMChapterCorner corner)
{
    NSSize sourceSize = image.size;
    if (sourceSize.width <= 0.0 || sourceSize.height <= 0.0) {
        return nil;
    }

    NSSize targetSize = imageView.bounds.size;
    if (targetSize.width <= 0.0 || targetSize.height <= 0.0) {
        targetSize = imageView.frame.size;
    }

    NSRect sourceRect = SMChapterQuadrantSourceRect(sourceSize, targetSize, corner);
    if (NSIsEmptyRect(sourceRect)) {
        return nil;
    }

    NSImage *cropped = [[[NSImage alloc] initWithSize:sourceRect.size] autorelease];
    [cropped lockFocus];
    [image drawInRect:NSMakeRect(0.0, 0.0, NSWidth(sourceRect), NSHeight(sourceRect))
             fromRect:sourceRect
            operation:NSCompositingOperationSourceOver
             fraction:1.0];
    [cropped unlockFocus];
    return cropped;
}

static NSRect SMChapterMapImageRect(NSRect rect, NSSize imageSize, NSRect destination)
{
    CGFloat scaleX = NSWidth(destination) / imageSize.width;
    CGFloat scaleY = NSHeight(destination) / imageSize.height;
    return NSMakeRect(NSMinX(destination) + NSMinX(rect) * scaleX,
                      NSMinY(destination) + NSMinY(rect) * scaleY,
                      NSWidth(rect) * scaleX, NSHeight(rect) * scaleY);
}

typedef struct {
    NSRect viewport;
    NSRect movie;
    NSRect poster;
    NSRect comparison;
    CGFloat leftOrRightMargin;
    CGFloat topOrBottomMargin;
} SMChapterWipeLayout;

static BOOL SMChapterCornerIsRight(SMChapterCorner corner)
{
    return corner == SMChapterCornerTopRight || corner == SMChapterCornerBottomRight;
}

static BOOL SMChapterCornerIsTop(SMChapterCorner corner)
{
    return corner == SMChapterCornerTopLeft || corner == SMChapterCornerTopRight;
}

static SMChapterWipeLayout SMChapterLayoutWipe(NSRect bounds, NSSize posterSize, NSRect crop,
                                             SMChapterCorner corner, CGFloat zoom)
{
    SMChapterWipeLayout layout = {0};
    layout.viewport = NSInsetRect(bounds, 5.0, 5.0);
    layout.viewport.origin.y += 34.0;
    layout.viewport.size.height -= 34.0;
    if (NSIsEmptyRect(layout.viewport) || posterSize.width <= 0.0 || posterSize.height <= 0.0) {
        return layout;
    }

    BOOL right = SMChapterCornerIsRight(corner);
    BOOL top = SMChapterCornerIsTop(corner);
    layout.leftOrRightMargin = right ? 1.0 - NSMaxX(crop) : NSMinX(crop);
    layout.topOrBottomMargin = top ? 1.0 - NSMaxY(crop) : NSMinY(crop);

    NSSize movieSize = NSMakeSize(posterSize.width / NSWidth(crop), posterSize.height / NSHeight(crop));
    CGFloat outsideX = layout.leftOrRightMargin * movieSize.width;
    CGFloat outsideY = layout.topOrBottomMargin * movieSize.height;
    // Preserve the selected zoom unless the crop strip would take over half the view.
    if (outsideX * zoom > NSWidth(layout.viewport) / 2.0) {
        zoom = NSWidth(layout.viewport) / (2.0 * outsideX);
    }
    if (outsideY * zoom > NSHeight(layout.viewport) / 2.0) {
        zoom = NSHeight(layout.viewport) / (2.0 * outsideY);
    }

    movieSize.width *= zoom;
    movieSize.height *= zoom;
    CGFloat x = right ? NSMaxX(layout.viewport) - movieSize.width : NSMinX(layout.viewport);
    CGFloat y = top ? NSMaxY(layout.viewport) - movieSize.height : NSMinY(layout.viewport);
    layout.movie = NSMakeRect(x, y, movieSize.width, movieSize.height);
    layout.poster = SMChapterMapImageRect(crop, SMChapterFullFrame.size, layout.movie);
    layout.comparison = NSIntersectionRect(layout.poster, layout.viewport);
    return layout;
}

static void SMChapterDrawWipeImage(NSImage *image, NSRect imageRect, NSRect clip)
{
    NSRect destination = NSIntersectionRect(imageRect, clip);
    if (NSIsEmptyRect(destination)) {
        return;
    }
    NSRect offset = NSOffsetRect(destination, -NSMinX(imageRect), -NSMinY(imageRect));
    NSRect source = SMChapterMapImageRect(offset, imageRect.size,
                                         NSMakeRect(0.0, 0.0, image.size.width, image.size.height));
    [image drawInRect:destination fromRect:source operation:NSCompositingOperationSourceOver fraction:1.0];
}

static void SMChapterStrokeWipeGuide(NSBezierPath *path, NSColor *color, BOOL dashed)
{
    const CGFloat dash[] = {4.0, 3.0};
    if (dashed) {
        [path setLineDash:dash count:2 phase:0.0];
    }
    [NSColor.blackColor setStroke];
    path.lineWidth = 3.0;
    [path stroke];
    [color setStroke];
    path.lineWidth = 1.5;
    [path stroke];
}

static void SMChapterDrawWipeLegend(NSRect bounds, NSColor *originalColor, NSColor *cropColor, NSString *amount)
{
    NSDictionary *attributes = @{
        NSFontAttributeName: [NSFont systemFontOfSize:11.0 weight:NSFontWeightMedium],
        NSForegroundColorAttributeName: NSColor.whiteColor,
    };
    NSString *original = @"Original edge";
    NSString *crop = @"Crop boundary";
    CGFloat originalWidth = [original sizeWithAttributes:attributes].width + 22.0;
    CGFloat cropWidth = cropColor != nil ? [crop sizeWithAttributes:attributes].width + 34.0 : 0.0;
    CGFloat y = NSMinY(bounds) + 22.0;
    CGFloat x = NSMidX(bounds) - (originalWidth + cropWidth) / 2.0;
    NSBezierPath *originalSwatch = [NSBezierPath bezierPath];
    [originalSwatch moveToPoint:NSMakePoint(x, y)];
    [originalSwatch lineToPoint:NSMakePoint(x + 16.0, y)];
    SMChapterStrokeWipeGuide(originalSwatch, originalColor, NO);
    [original drawAtPoint:NSMakePoint(x + 22.0, y - 7.0) withAttributes:attributes];
    if (cropColor != nil) {
        x += originalWidth + 12.0;
        NSBezierPath *cropSwatch = [NSBezierPath bezierPath];
        [cropSwatch moveToPoint:NSMakePoint(x, y)];
        [cropSwatch lineToPoint:NSMakePoint(x + 16.0, y)];
        SMChapterStrokeWipeGuide(cropSwatch, cropColor, YES);
        [crop drawAtPoint:NSMakePoint(x + 22.0, y - 7.0) withAttributes:attributes];
    }
    CGFloat amountWidth = [amount sizeWithAttributes:attributes].width;
    [amount drawAtPoint:NSMakePoint(NSMidX(bounds) - amountWidth / 2.0, NSMinY(bounds) + 1.0)
         withAttributes:attributes];
}

static void SMChapterDrawWipeLabel(NSString *title, NSRect region, BOOL atTop)
{
    NSDictionary *attributes = @{
        NSFontAttributeName: [NSFont boldSystemFontOfSize:12.0],
        NSForegroundColorAttributeName: NSColor.whiteColor,
    };
    NSSize textSize = [title sizeWithAttributes:attributes];
    CGFloat width = ceil(textSize.width) + 12.0;
    CGFloat height = ceil(textSize.height) + 6.0;
    if (NSWidth(region) < width + 8.0 || NSHeight(region) < height + 8.0) {
        return;
    }

    CGFloat x = floor(NSMidX(region) - width / 2.0);
    CGFloat y = atTop ? NSMaxY(region) - height - 4.0 : NSMinY(region) + 4.0;
    [[NSColor colorWithWhite:0.0 alpha:0.8] setFill];
    [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(x, y, width, height) xRadius:4.0 yRadius:4.0] fill];
    [title drawAtPoint:NSMakePoint(x + 6.0, y + 3.0) withAttributes:attributes];
}

@class SMChapterQuadrantView;

@protocol SMChapterQuadrantDelegate <NSObject>
- (void)loadMovieFrameForQuadrantView:(SMChapterQuadrantView *)quadrantView;
- (void)quadrantViewDidEndCornerPress:(SMChapterQuadrantView *)quadrantView;
@end

@interface SMChapterQuadrantView : NSView
@property (nonatomic, retain) NSColor *backgroundColor;
@property (nonatomic, assign) BOOL disabledAppearanceEnabled;
@property (nonatomic, assign) id<SMChapterQuadrantDelegate> delegate;
@property (nonatomic, assign) CGFloat cornerInspectionScale;
- (void)setImage:(NSImage *)image;
- (void)loadMovieFrameFromMovie:(SMMovie *)movie timeValue:(long long)timeValue cropRect:(NSRect)cropRect;
- (void)resetMovieFrame;
- (void)endCornerPress;
@end

@implementation SMChapterQuadrantView
{
    NSImageView *_cornerViews[SMChapterCornerBottomRight + 1];
    NSImage *_posterImage;
    NSImage *_movieFrame;
    SMMovie *_frameMovie;
    AVAssetImageGenerator *_movieFrameGenerator;
    NSUInteger _movieFrameRequest;
    NSRect _movieCropRect;
    NSSize _movieSourceSize;
    BOOL _comparingCorner;
    SMChapterCorner _comparisonCorner;
    CGFloat _wipeFraction;
    CGFloat _dragX;
}

@synthesize backgroundColor = _backgroundColor;
@synthesize disabledAppearanceEnabled = _disabledAppearanceEnabled;

- (instancetype)initWithFrame:(NSRect)frame
{
    self = [super initWithFrame:frame];
    if (self == nil) {
        return nil;
    }

    self.wantsLayer = YES;
    self.layer.masksToBounds = YES;
    self.autoresizesSubviews = NO;
    self.backgroundColor = NSColor.blackColor;
    self.toolTip = @"Hold a corner to compare the poster, movie edge, and crop boundary. Drag to move the divider.";

    const NSRect frames[] = {
        [SMChapterCornerTopLeft] = NSMakeRect(6.0, 130.0, 120.0, 120.0),
        [SMChapterCornerTopRight] = NSMakeRect(131.0, 130.0, 120.0, 120.0),
        [SMChapterCornerBottomLeft] = NSMakeRect(5.0, 5.0, 120.0, 120.0),
        [SMChapterCornerBottomRight] = NSMakeRect(129.0, 5.0, 120.0, 120.0),
    };
    const NSImageAlignment alignments[] = {
        [SMChapterCornerTopLeft] = NSImageAlignTopLeft,
        [SMChapterCornerTopRight] = NSImageAlignTopRight,
        [SMChapterCornerBottomLeft] = NSImageAlignBottomLeft,
        [SMChapterCornerBottomRight] = NSImageAlignBottomRight,
    };
    for (SMChapterCorner corner = SMChapterCornerTopLeft; corner <= SMChapterCornerBottomRight; corner++) {
        NSImageView *imageView = [[[NSImageView alloc] initWithFrame:frames[corner]] autorelease];
        imageView.wantsLayer = YES;
        imageView.layer.masksToBounds = YES;
        imageView.imageScaling = NSImageScaleNone;
        imageView.imageAlignment = alignments[corner];
        [self addSubview:imageView];
        _cornerViews[corner] = imageView;
    }

    return self;
}

- (void)setBackgroundColor:(NSColor *)backgroundColor
{
    if (_backgroundColor == backgroundColor || [_backgroundColor isEqual:backgroundColor]) {
        return;
    }

    [_backgroundColor release];
    _backgroundColor = [backgroundColor retain];
    self.wantsLayer = YES;
    NSColor *color = _disabledAppearanceEnabled ? [NSColor colorWithCalibratedWhite:0.12 alpha:1.0] : _backgroundColor;
    self.layer.backgroundColor = color.CGColor;
    self.needsDisplay = YES;
}

- (void)setDisabledAppearanceEnabled:(BOOL)disabledAppearanceEnabled
{
    if (_disabledAppearanceEnabled == disabledAppearanceEnabled) {
        return;
    }

    _disabledAppearanceEnabled = disabledAppearanceEnabled;
    if (_disabledAppearanceEnabled) {
        [self endCornerPress];
        [self resetMovieFrame];
    }
    CGFloat alpha = _disabledAppearanceEnabled ? SMChapterQuadrantDisabledAlpha : SMChapterQuadrantEnabledAlpha;
    for (SMChapterCorner corner = SMChapterCornerTopLeft; corner <= SMChapterCornerBottomRight; corner++) {
        _cornerViews[corner].alphaValue = alpha;
    }

    self.wantsLayer = YES;
    NSColor *color = _disabledAppearanceEnabled ? [NSColor colorWithCalibratedWhite:0.12 alpha:1.0] : _backgroundColor;
    self.layer.backgroundColor = color.CGColor;
    self.needsDisplay = YES;
}

- (void)setImage:(NSImage *)image
{
    [self endCornerPress];
    [self resetMovieFrame];
    if (_posterImage != image) {
        [_posterImage release];
        _posterImage = [image retain];
    }
    for (SMChapterCorner corner = SMChapterCornerTopLeft; corner <= SMChapterCornerBottomRight; corner++) {
        NSImageView *imageView = _cornerViews[corner];
        imageView.image = image != nil ? SMChapterQuadrantCornerImage(image, imageView, corner) : nil;
    }
}

- (void)resetMovieFrame
{
    _movieFrameRequest++;
    [_movieFrameGenerator cancelAllCGImageGeneration];
    [_movieFrameGenerator release];
    _movieFrameGenerator = nil;
    [_movieFrame release];
    _movieFrame = nil;
    [_frameMovie release];
    _frameMovie = nil;
    _movieCropRect = NSZeroRect;
    self.needsDisplay = YES;
}

- (void)loadMovieFrameFromMovie:(SMMovie *)movie timeValue:(long long)timeValue cropRect:(NSRect)cropRect
{
    if (_frameMovie == movie && (_movieFrame != nil || _movieFrameGenerator != nil)) {
        return;
    }

    [self resetMovieFrame];
    _frameMovie = [movie retain];
    _movieCropRect = cropRect;
    _movieSourceSize = [[movie attributeForKey:SMMovieNaturalSizeAttribute] sizeValue];
    _movieFrameGenerator = [[movie frameImageGeneratorWithExactTiming:YES] retain];
    NSUInteger request = _movieFrameRequest;
    CMTime time = CMTimeMake(timeValue, [movie timeScale]);
    [_movieFrameGenerator generateCGImageAsynchronouslyForTime:time
                                            completionHandler:^(CGImageRef image, CMTime actualTime, NSError *error) {
        #pragma unused(actualTime, error)
        CGImageRef frame = image != NULL ? CGImageRetain(image) : NULL;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (request == self->_movieFrameRequest) {
                [self->_movieFrameGenerator release];
                self->_movieFrameGenerator = nil;
                if (frame != NULL) {
                    self->_movieFrame = [[NSImage alloc] initWithCGImage:frame size:NSZeroSize];
                }
                self.needsDisplay = YES;
            }
            if (frame != NULL) {
                CGImageRelease(frame);
            }
        });
    }];
}

- (SMChapterWipeLayout)wipeLayout
{
    NSRect crop = NSIsEmptyRect(_movieCropRect) ? SMChapterFullFrame : _movieCropRect;
    return SMChapterLayoutWipe(self.bounds, _posterImage.size, crop, _comparisonCorner, self.cornerInspectionScale);
}

- (void)drawRect:(NSRect)dirtyRect
{
    [super drawRect:dirtyRect];
    if (!_comparingCorner) {
        return;
    }

    NSRect bounds = self.bounds;
    SMChapterWipeLayout layout = [self wipeLayout];
    if (NSIsEmptyRect(layout.comparison)) {
        return;
    }

    BOOL top = SMChapterCornerIsTop(_comparisonCorner);
    if (_movieFrame == nil) {
        SMChapterDrawWipeImage(_posterImage, layout.poster, layout.comparison);
        NSString *title = _movieFrameGenerator != nil ? @"Loading movie frame…" : @"Movie frame unavailable";
        SMChapterDrawWipeLabel(title, layout.viewport, !top);
        return;
    }

    NSRect comparison = layout.comparison;
    CGFloat dividerX = NSMinX(comparison) + NSWidth(comparison) * _wipeFraction;
    NSRect posterSide = NSMakeRect(NSMinX(comparison), NSMinY(comparison), dividerX - NSMinX(comparison), NSHeight(comparison));
    NSRect movieSide = NSMakeRect(dividerX, NSMinY(comparison), NSMaxX(comparison) - dividerX, NSHeight(comparison));

    SMChapterDrawWipeImage(_movieFrame, layout.movie, layout.viewport);
    [self.backgroundColor setFill];
    NSRectFill(posterSide);
    SMChapterDrawWipeImage(_posterImage, layout.poster, posterSide);

    BOOL hasCrop = !NSIsEmptyRect(_movieCropRect);
    if (hasCrop && !NSEqualRects(_movieCropRect, SMChapterFullFrame)) {
        NSBezierPath *removedArea = [NSBezierPath bezierPathWithRect:NSIntersectionRect(layout.movie, layout.viewport)];
        [removedArea appendBezierPathWithRect:comparison];
        removedArea.windingRule = NSEvenOddWindingRule;
        [[NSColor colorWithWhite:0.0 alpha:0.25] setFill];
        [removedArea fill];
    }

    if (_wipeFraction > 0.0 && _wipeFraction < 1.0) {
        [[NSColor colorWithWhite:0.0 alpha:0.75] setFill];
        NSRectFillUsingOperation(NSMakeRect(dividerX - 1.5, NSMinY(comparison), 3.0, NSHeight(comparison)),
                                 NSCompositingOperationSourceOver);
        [NSColor.whiteColor setFill];
        NSRectFill(NSMakeRect(dividerX - 0.5, NSMinY(comparison), 1.0, NSHeight(comparison)));
    }
    SMChapterDrawWipeLabel(@"Poster", posterSide, !top);
    SMChapterDrawWipeLabel(@"Movie", movieSide, !top);

    NSColor *originalColor = NSColor.whiteColor;
    NSColor *cropColor = hasCrop ? [NSColor colorWithSRGBRed:1.0 green:0.73 blue:0.24 alpha:1.0] : nil;
    [NSGraphicsContext saveGraphicsState];
    NSRectClip(NSInsetRect(layout.viewport, -2.0, -2.0));
    SMChapterStrokeWipeGuide([NSBezierPath bezierPathWithRect:layout.movie], originalColor, NO);
    if (hasCrop) {
        SMChapterStrokeWipeGuide([NSBezierPath bezierPathWithRect:layout.poster], cropColor, YES);
    }
    [NSGraphicsContext restoreGraphicsState];

    [[NSColor colorWithWhite:0.10 alpha:1.0] setFill];
    NSRectFill(NSMakeRect(NSMinX(bounds), NSMinY(bounds), NSWidth(bounds), NSMinY(layout.viewport) - NSMinY(bounds) - 3.0));
    NSString *amount = hasCrop ? [NSString stringWithFormat:@"%@ %.6g px  ·  %@ %.6g px",
        SMChapterCornerIsRight(_comparisonCorner) ? @"Right" : @"Left",
        MAX(0.0, layout.leftOrRightMargin * _movieSourceSize.width),
        top ? @"Top" : @"Bottom", MAX(0.0, layout.topOrBottomMargin * _movieSourceSize.height)]
        : @"Crop values unavailable";
    SMChapterDrawWipeLegend(bounds, originalColor, cropColor, amount);
}

- (BOOL)acceptsFirstMouse:(NSEvent *)event
{
    #pragma unused(event)
    return YES;
}

- (NSView *)hitTest:(NSPoint)point
{
    NSView *hit = [super hitTest:point];
    for (SMChapterCorner corner = SMChapterCornerTopLeft; corner <= SMChapterCornerBottomRight; corner++) {
        if (hit == _cornerViews[corner]) {
            return self;
        }
    }
    return hit;
}

- (void)mouseDown:(NSEvent *)event
{
    if (_disabledAppearanceEnabled || _comparingCorner) {
        return;
    }

    NSPoint point = [self convertPoint:event.locationInWindow fromView:nil];
    for (SMChapterCorner corner = SMChapterCornerTopLeft; corner <= SMChapterCornerBottomRight; corner++) {
        NSImageView *cornerView = _cornerViews[corner];
        if (cornerView.image != nil && NSPointInRect(point, cornerView.frame)) {
            _comparingCorner = YES;
            _comparisonCorner = corner;
            _wipeFraction = 0.5;
            _dragX = point.x;
            [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(windowDidResignKey:)
                                                         name:NSWindowDidResignKeyNotification object:self.window];
            for (NSImageView *thumbnail in self.subviews) {
                thumbnail.hidden = YES;
            }
            [self.delegate loadMovieFrameForQuadrantView:self];
            self.needsDisplay = YES;
            return;
        }
    }
}

- (void)mouseDragged:(NSEvent *)event
{
    if (_comparingCorner) {
        CGFloat comparisonWidth = NSWidth([self wipeLayout].comparison);
        if (comparisonWidth <= 0.0) {
            return;
        }
        CGFloat x = [self convertPoint:event.locationInWindow fromView:nil].x;
        _wipeFraction = SMCropClamp(_wipeFraction + (x - _dragX) / comparisonWidth, 0.0, 1.0);
        _dragX = x;
        self.needsDisplay = YES;
    }
}

- (void)endCornerPress
{
    if (_comparingCorner) {
        _comparingCorner = NO;
        [[NSNotificationCenter defaultCenter] removeObserver:self name:NSWindowDidResignKeyNotification object:nil];
        for (NSImageView *thumbnail in self.subviews) {
            thumbnail.hidden = NO;
        }
        [self.delegate quadrantViewDidEndCornerPress:self];
        self.needsDisplay = YES;
    }
}

- (void)mouseUp:(NSEvent *)event
{
    #pragma unused(event)
    [self endCornerPress];
}

- (void)windowDidResignKey:(NSNotification *)notification
{
    #pragma unused(notification)
    [self endCornerPress];
}

- (void)viewDidHide
{
    [self endCornerPress];
    [super viewDidHide];
}

- (void)viewWillMoveToWindow:(NSWindow *)newWindow
{
    if (newWindow != self.window && self.window != nil) {
        [self endCornerPress];
        [self resetMovieFrame];
    }
    [super viewWillMoveToWindow:newWindow];
}

- (void)dealloc
{
    [_backgroundColor release];
    [_posterImage release];
    [_movieFrame release];
    [_frameMovie release];
    [_movieFrameGenerator cancelAllCGImageGeneration];
    [_movieFrameGenerator release];
    [super dealloc];
}

@end

#pragma mark - Private Interface

@interface ChapterViewController () <SMInspectorRailModeAdapter, SMChapterQuadrantDelegate>
{
    SMChapterQuadrantView *_quadrantView;
    NSDictionary *_chapterSnapshot;
    NSMutableDictionary *_capturedImagesByRow;
    NSDictionary *_quadrantCapture;
    NSPopUpButton *_zoomPopUpButton;
    CAShapeLayer *_quadrantCropLayer;
    BOOL _hadCropBeforeQuadrantHold;
    SMCropMargins _cropBeforeQuadrantHold;
}

- (void)configureChapterControls;
- (void)updateChapterControlEnabledStates;
- (BOOL)isQuadrantViewEnabledForCurrentContext;
- (void)updateQuadrantViewForCurrentContext;
- (NSScrollView *)newPrimaryChapterScrollView;
- (NSTableView *)newPrimaryChapterTableView;
- (NSTableColumn *)newPrimaryChapterTextColumnWithIdentifier:(NSString *)identifier
                                                        title:(NSString *)title
                                                        width:(CGFloat)width
                                                     minWidth:(CGFloat)minWidth
                                                     maxWidth:(CGFloat)maxWidth
                                                dataAlignment:(NSTextAlignment)dataAlignment;
- (NSTableColumn *)newPrimaryChapterImageColumnWithIdentifier:(NSString *)identifier
                                                        title:(NSString *)title
                                                        width:(CGFloat)width
                                                     minWidth:(CGFloat)minWidth
                                                     maxWidth:(CGFloat)maxWidth;
- (void)updateCornerInspectionScale:(NSPopUpButton *)sender;
- (void)startObservingWorkspaceHasMovieIfNeeded;
- (void)stopObservingWorkspaceHasMovieIfNeeded;
- (void)restorePersistedChapterColumnWidthsForTableView:(NSTableView *)tableView;
- (void)persistResizableChapterColumnWidths;
- (void)applyPrimaryChapterTableColumnWidthsForWidthClass:(SMWorkspaceWidthClass)widthClass;
- (BOOL)shouldJumpToImageTimeForChapterSelection;
- (void)rebuildChapterSnapshot;
- (NSDictionary *)chapterSnapshot;
- (NSArray *)chapterSnapshotRows;
- (NSInteger)chapterSnapshotRowCount;
- (NSDictionary *)chapterSnapshotRowAtIndex:(NSInteger)rowIndex;
- (NSArray *)chapterInspectorDetailsForSnapshotRow:(NSDictionary *)snapshotRow;
- (NSString *)chapterInspectorDetailsTextForSnapshotRow:(NSDictionary *)snapshotRow;
- (NSImage *)chapterImageForSnapshotRow:(NSDictionary *)snapshotRow usedCapture:(NSDictionary **)usedCapture;
- (NSString *)chapterImageStatusForSnapshotRow:(NSDictionary *)snapshotRow;
- (BOOL)showChapterCropRectStatusForSnapshotRow:(NSDictionary *)snapshotRow;
@end

@implementation ChapterViewController

#pragma mark - Lifecycle and View Surface

@synthesize playerView = _playerView;

- (void)syncQuadrantBackgroundToPlayerView
{
    if (_quadrantView == nil) {
        return;
    }

    NSColor *backgroundColor = nil;
    if (_playerView != nil) {
        CGColorRef playerBackgroundCGColor = _playerView.layer.backgroundColor;
        if (playerBackgroundCGColor != NULL) {
            backgroundColor = [NSColor colorWithCGColor:playerBackgroundCGColor];
        }
    }

    if (backgroundColor == nil) {
        backgroundColor = [NSColor darkGrayColor];
    }

    [_quadrantView setBackgroundColor:backgroundColor];
    [_quadrantView setNeedsDisplay:YES];
}

- (id)init
{
    self = [super initWithNibName:nil bundle:nil];
    if (self) {
        [self configureChapterControls];
    }
    return self;
}

- (void)setPlayerView:(PlayerView *)playerView
{
    if (_playerView != playerView) {
        [_quadrantView endCornerPress];
        [_quadrantView resetMovieFrame];
    }
    _playerView = playerView;
    [self syncQuadrantBackgroundToPlayerView];
    [self updateChapterControlEnabledStates];
}

- (void)loadView
{
    NSView *rootView = [[[NSView alloc] initWithFrame:SMChapterDefaultRootFrame()] autorelease];
    [rootView setHidden:YES];
    [rootView setWantsLayer:YES];
    [rootView setFocusRingType:NSFocusRingTypeNone];
    [rootView setAutoresizingMask:(NSViewWidthSizable | NSViewMinYMargin)];

    NSScrollView *tableScrollView = [self newPrimaryChapterScrollView];
    _tableView = [self newPrimaryChapterTableView];
    [tableScrollView setDocumentView:_tableView];
    [rootView addSubview:tableScrollView];

    _quadrantView = [[[SMChapterQuadrantView alloc] initWithFrame:SMChapterDefaultQuadrantFrame()] autorelease];
    _quadrantView.delegate = self;
    [_quadrantView setAutoresizingMask:(NSViewMinXMargin | NSViewMaxYMargin)];
    [rootView addSubview:_quadrantView];

     NSButton *button = [[[NSButton alloc] initWithFrame:SMChapterDefaultJumpToImageTimeFrame()] autorelease];
    [button setButtonType:NSSwitchButton];
    [button setAllowsMixedState:NO];
    [button setTitle:@"Jump To Media Image Time"];
    [button setAlignment:NSTextAlignmentLeft];
    [button setImagePosition:NSImageLeft];
    [button setControlSize:NSMiniControlSize];
    [button setState:NSControlStateValueOn];
    [button setAutoresizingMask:(NSViewMinXMargin | NSViewMinYMargin | NSViewMaxYMargin)];
    _jumpToImgTC = button;
    
    [rootView addSubview:_jumpToImgTC];
    
    NSPopUpButton *cmp = [[[NSPopUpButton alloc] initWithFrame:SMChapterDefaultCropModePopupFrame() pullsDown:YES] autorelease];

    [cmp setControlSize:NSControlSizeSmall];
    [cmp setAutoenablesItems:NO];
    [[cmp cell] setBezelStyle:NSRoundedBezelStyle];
    [[cmp cell] setLineBreakMode:NSLineBreakByTruncatingTail];
    [[cmp cell] setFont:[NSFont systemFontOfSize:[NSFont systemFontSizeForControlSize:NSMiniControlSize]]];
    [cmp setAutoresizingMask:(NSViewMinXMargin | NSViewMinYMargin | NSViewMaxYMargin)];

    [cmp addItemWithTitle:@"Crop Mode..."];
    [[cmp itemAtIndex:0] setTag:-1];
    [[cmp itemAtIndex:0] setEnabled:NO];
    [cmp addItemWithTitle:@"Manual"];
    [[cmp itemAtIndex:1] setTag:SMChapterCropModeManual];
    [cmp addItemWithTitle:@"Conservative Auto"];
    [[cmp itemAtIndex:2] setTag:SMChapterCropModeConservativeAuto];
    [cmp addItemWithTitle:@"None"];
    [[cmp itemAtIndex:3] setTag:SMChapterCropModeNone];

    _cropModePopup = cmp;
    
    [rootView addSubview:_cropModePopup];

    NSPopUpButton *zpu = [[[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO] autorelease];
    [zpu setControlSize:NSMiniControlSize];
    [zpu setAutoenablesItems:NO];
    [[zpu cell] setBezelStyle:NSRoundedBezelStyle];
    [[zpu cell] setFont:[NSFont systemFontOfSize:[NSFont systemFontSizeForControlSize:NSMiniControlSize]]];
    [zpu setAccessibilityLabel:@"Corner zoom"];
    [zpu setToolTip:@"Magnification for the poster and movie corner comparison"];

    for (NSInteger scale = 2;scale <= 4;scale++)
    {
        [zpu addItemWithTitle:[NSString stringWithFormat:@"%ld%%", (long)scale * 100]];
        [[zpu lastItem] setTag:scale];
    }

    [zpu selectItemAtIndex:0];
    [zpu setTarget:self];
    [zpu setAction:@selector(updateCornerInspectionScale:)];
    _zoomPopUpButton = zpu;
 
    [rootView addSubview:_zoomPopUpButton];
    [self updateCornerInspectionScale:_zoomPopUpButton];
    [self setView:rootView];

    [self configureChapterControls];
    [self applyChapterScanabilityMetrics];
    [self updateChapterReadinessPanelPresentation];
    [self applyWorkspaceLayoutForWidth:NSWidth([[self view] bounds])];
}

#pragma mark - View Construction

- (void)updateCornerInspectionScale:(NSPopUpButton *)sender
{
    _quadrantView.cornerInspectionScale = [sender selectedTag];
}

- (NSTableColumn *)newPrimaryChapterTextColumnWithIdentifier:(NSString *)identifier
                title:(NSString *)title
                width:(CGFloat)width
                minWidth:(CGFloat)minWidth
                maxWidth:(CGFloat)maxWidth
                dataAlignment:(NSTextAlignment)dataAlignment
{
    NSTableColumn *column = [[[NSTableColumn alloc] initWithIdentifier:identifier] autorelease];
    [column setEditable:NO];
    [column setWidth:width];
    [column setMinWidth:minWidth];
    [column setMaxWidth:maxWidth];
    [column setResizingMask:NSTableColumnNoResizing];

    NSTableHeaderCell *headerCell = [column headerCell];
    [headerCell setStringValue:(title ?: @"")];
    [headerCell setControlSize:NSControlSizeRegular];
    [headerCell setAlignment:NSTextAlignmentCenter];
    [headerCell setLineBreakMode:NSLineBreakByTruncatingTail];

    VertCenterTextFieldCell *dataCell = [[[VertCenterTextFieldCell alloc] initTextCell:@""] autorelease];
    [dataCell setControlSize:NSSmallControlSize];
    [dataCell setSelectable:YES];
    [dataCell setEditable:NO];
    [dataCell setLineBreakMode:NSLineBreakByTruncatingTail];
    [dataCell setAlignment:dataAlignment];
    [dataCell setFont:SMChapterTableBodyFont()];
    [column setDataCell:dataCell];

    return column;
}

- (NSTableColumn *)newPrimaryChapterImageColumnWithIdentifier:(NSString *)identifier
                                                        title:(NSString *)title
                                                        width:(CGFloat)width
                                                     minWidth:(CGFloat)minWidth
                                                     maxWidth:(CGFloat)maxWidth
{
    NSTableColumn *column = [[[NSTableColumn alloc] initWithIdentifier:identifier] autorelease];
    [column setEditable:NO];
    [column setWidth:width];
    [column setMinWidth:minWidth];
    [column setMaxWidth:maxWidth];
    [column setResizingMask:NSTableColumnNoResizing];

    NSTableHeaderCell *headerCell = [column headerCell];
    [headerCell setStringValue:(title ?: @"")];
    [headerCell setControlSize:NSControlSizeRegular];
    [headerCell setAlignment:NSTextAlignmentCenter];
    [headerCell setLineBreakMode:NSLineBreakByTruncatingTail];

    NSImageCell *dataCell = [[[NSImageCell alloc] init] autorelease];
    [dataCell setControlSize:NSSmallControlSize];
    [dataCell setRefusesFirstResponder:YES];
    [dataCell setAlignment:NSTextAlignmentLeft];
    [dataCell setImageScaling:NSImageScaleProportionallyUpOrDown];
    [column setDataCell:dataCell];
    return column;
}

- (NSTableView *)newPrimaryChapterTableView
{
    NSTableView *tableView = [[[NSTableView alloc] initWithFrame:NSMakeRect(0.0, 0.0, 879.0, 316.0)] autorelease];
    [tableView setFocusRingType:NSFocusRingTypeNone];
    [tableView setAllowsExpansionToolTips:YES];
    [tableView setColumnAutoresizingStyle:NSTableViewNoColumnAutoresizing];
    [tableView setUsesAlternatingRowBackgroundColors:YES];
    [tableView setAllowsColumnSelection:YES];
    [tableView setAllowsMultipleSelection:NO];
    [tableView setAutosaveName:@"SLATE_CHAPTER_VIEW"];
    [tableView setRowSizeStyle:NSTableViewRowSizeStyleLarge];
    [tableView setIntercellSpacing:NSMakeSize(3.0, SMChapterTableIntercellVerticalSpacing)];
    [tableView setBackgroundColor:[NSColor whiteColor]];
    [tableView setGridStyleMask:(NSTableViewSolidVerticalGridLineMask | NSTableViewSolidHorizontalGridLineMask)];
    [tableView setGridColor:[NSColor separatorColor]];
    NSRect headerFrame = NSMakeRect(0.0, 0.0, 879.0, SMChapterTableHeaderHeight);
    [tableView setHeaderView:[[[NSTableHeaderView alloc] initWithFrame:headerFrame] autorelease]];
    [tableView setAutoresizingMask:(NSViewWidthSizable | NSViewHeightSizable)];

    CGFloat defaultImageColumnWidth = 106.0;
    CGFloat imageHeaderWidth = ceil([@"Image" sizeWithAttributes:[NSDictionary dictionaryWithObject:SMChapterTableHeaderFont()
                                                                                               forKey:NSFontAttributeName]].width) + 10.0;
    CGFloat imageColumnWidth = MAX(1.0, imageHeaderWidth);
    CGFloat titleColumnWidth = SMChapterTitleColumnMinimumWidth + MAX(0.0, defaultImageColumnWidth - imageColumnWidth);

    NSTableColumn *titleColumn = [self newPrimaryChapterTextColumnWithIdentifier:KEY_CHAPTITLE
                                                                           title:@"Title"
                                                                           width:titleColumnWidth
                                                                        minWidth:SMChapterTitleColumnMinimumWidth
                                                                        maxWidth:FLT_MAX
                                                                   dataAlignment:NSTextAlignmentLeft];
    [tableView addTableColumn:titleColumn];
    CGFloat mediaChapterTimeWidth = MAX(1.0, SMChapterFixedWidthForHeaderTitle(@"Media Chapter Time") - SMChapterTimeColumnCropTransferWidth);
    NSTableColumn *mediaChapterTimeColumn = [self newPrimaryChapterTextColumnWithIdentifier:KEY_MEDIA_CHAPSMPTE
                                                                                        title:@"Media Chapter Time"
                                                                                        width:mediaChapterTimeWidth
                                                                                     minWidth:mediaChapterTimeWidth
                                                                                     maxWidth:mediaChapterTimeWidth
                                                                                dataAlignment:NSTextAlignmentCenter];
    [tableView addTableColumn:mediaChapterTimeColumn];

    CGFloat mediaImageTimeWidth = MAX(1.0, SMChapterFixedWidthForHeaderTitle(@"Media Image Time") - SMChapterTimeColumnCropTransferWidth);
    NSTableColumn *mediaImageTimeColumn = [self newPrimaryChapterTextColumnWithIdentifier:KEY_MEDIA_IMGSMPTE
                                                                                      title:@"Media Image Time"
                                                                                      width:mediaImageTimeWidth
                                                                                   minWidth:mediaImageTimeWidth
                                                                                   maxWidth:mediaImageTimeWidth
                                                                              dataAlignment:NSTextAlignmentCenter];
    [tableView addTableColumn:mediaImageTimeColumn];

    CGFloat absChapterTimeWidth = MAX(1.0, SMChapterFixedWidthForHeaderTitle(@"Abs. Chapter Time") - SMChapterTimeColumnCropTransferWidth);
    NSTableColumn *absChapterTimeColumn = [self newPrimaryChapterTextColumnWithIdentifier:KEY_ABS_CHAPSMPTE
                                                                                      title:@"Abs. Chapter Time"
                                                                                      width:absChapterTimeWidth
                                                                                   minWidth:absChapterTimeWidth
                                                                                   maxWidth:absChapterTimeWidth
                                                                              dataAlignment:NSTextAlignmentCenter];
    [tableView addTableColumn:absChapterTimeColumn];

    CGFloat absImageTimeWidth = MAX(1.0, SMChapterFixedWidthForHeaderTitle(@"Abs. Image Time") - SMChapterTimeColumnCropTransferWidth);
    NSTableColumn *absImageTimeColumn = [self newPrimaryChapterTextColumnWithIdentifier:KEY_ABS_IMGSMPTE
                                                                                    title:@"Abs. Image Time"
                                                                                    width:absImageTimeWidth
                                                                                 minWidth:absImageTimeWidth
                                                                                 maxWidth:absImageTimeWidth
                                                                            dataAlignment:NSTextAlignmentCenter];
    [tableView addTableColumn:absImageTimeColumn];
    CGFloat cropColumnWidth = SMChapterCropColumnBaseWidth + (SMChapterTimeColumnCropTransferWidth * 4.0);
    [tableView addTableColumn:[self newPrimaryChapterTextColumnWithIdentifier:KEY_CROP
                                                                         title:@"Crop Values"
                                                                         width:cropColumnWidth
                                                                      minWidth:cropColumnWidth
                                                                      maxWidth:cropColumnWidth
                                                                 dataAlignment:NSTextAlignmentLeft]];
    NSTableColumn *imageColumn = [self newPrimaryChapterImageColumnWithIdentifier:KEY_IMAGEFILEPATH
                                                                            title:@"Image"
                                                                            width:imageColumnWidth
                                                                         minWidth:imageColumnWidth
                                                                         maxWidth:imageColumnWidth];
    [tableView addTableColumn:imageColumn];

    [self restorePersistedChapterColumnWidthsForTableView:tableView];
    [tableView setDelegate:self];
    [tableView setDataSource:self];
    return tableView;
}

#pragma mark - Table Column Widths

- (void)restorePersistedChapterColumnWidthsForTableView:(NSTableView *)tableView
{
    if (tableView == nil) {
        return;
    }

    NSDictionary *widthByColumn = [[NSUserDefaults standardUserDefaults] objectForKey:SMChapterResizableColumnWidthsDefaultsKey];
    if (![widthByColumn isKindOfClass:[NSDictionary class]]) {
        return;
    }

    for (NSTableColumn *column in [tableView tableColumns]) {
        NSString *columnID = [column identifier];
        if (SMChapterColumnWidthIsLocked(columnID)) {
            continue;
        }

        NSNumber *storedWidth = [widthByColumn objectForKey:columnID];
        if (![storedWidth isKindOfClass:[NSNumber class]]) {
            continue;
        }

        CGFloat clampedWidth = [storedWidth doubleValue];
        clampedWidth = MAX([column minWidth], MIN([column maxWidth], clampedWidth));
        [column setWidth:clampedWidth];
    }
}

- (void)persistResizableChapterColumnWidths
{
    if (_tableView == nil) {
        return;
    }

    NSMutableDictionary *widthByColumn = [NSMutableDictionary dictionary];
    for (NSTableColumn *column in [_tableView tableColumns]) {
        NSString *columnID = [column identifier];
        if (SMChapterColumnWidthIsLocked(columnID)) {
            continue;
        }

        [widthByColumn setObject:[NSNumber numberWithDouble:[column width]]
                          forKey:columnID];
    }

    [[NSUserDefaults standardUserDefaults] setObject:widthByColumn
                                              forKey:SMChapterResizableColumnWidthsDefaultsKey];
}

- (void)applyPrimaryChapterTableColumnWidthsForWidthClass:(SMWorkspaceWidthClass)widthClass
{
    if (_tableView == nil) {
        return;
    }

    NSTableColumn *titleColumn = [_tableView tableColumnWithIdentifier:KEY_CHAPTITLE];
    if (titleColumn == nil) {
        return;
    }
    NSTableColumn *imageColumn = [_tableView tableColumnWithIdentifier:KEY_IMAGEFILEPATH];
    NSScrollView *scrollView = [_tableView enclosingScrollView];
    CGFloat availableWidth = (scrollView != nil) ? NSWidth([[scrollView contentView] bounds]) : NSWidth([_tableView bounds]);
    if (availableWidth <= 0.0 && scrollView != nil) {
        availableWidth = NSWidth([scrollView bounds]);
    }
    if (availableWidth <= 0.0) {
        return;
    }

    NSArray *fixedColumnIdentifiersBeforeImage = [NSArray arrayWithObjects:
                                                  KEY_MEDIA_CHAPSMPTE,
                                                  KEY_MEDIA_IMGSMPTE,
                                                  KEY_ABS_CHAPSMPTE,
                                                  KEY_ABS_IMGSMPTE,
                                                  KEY_CROP,
                                                  nil];
    CGFloat fixedColumnWidthBeforeImage = 0.0;
    for (NSString *columnIdentifier in fixedColumnIdentifiersBeforeImage) {
        NSTableColumn *column = [_tableView tableColumnWithIdentifier:columnIdentifier];
        if (column == nil) {
            continue;
        }
        fixedColumnWidthBeforeImage += [column width];
    }

    CGFloat imageColumnWidth = (imageColumn != nil) ? [imageColumn width] : 0.0;
    NSUInteger columnCountBeforeImage = 1 + [fixedColumnIdentifiersBeforeImage count];
    CGFloat intercolumnSpacingBeforeImage = (columnCountBeforeImage > 1)
        ? ([_tableView intercellSpacing].width * (CGFloat)(columnCountBeforeImage - 1))
        : 0.0;
    NSUInteger visibleColumnCount = columnCountBeforeImage + ((imageColumn != nil) ? 1 : 0);
    CGFloat intercolumnSpacingWidth = (visibleColumnCount > 1)
        ? ([_tableView intercellSpacing].width * (CGFloat)(visibleColumnCount - 1))
        : 0.0;
    CGFloat titleWidthForVisibleImage = availableWidth - fixedColumnWidthBeforeImage - imageColumnWidth - intercolumnSpacingWidth;
    // Class 0 keeps Image in the table document but just beyond the initial clip.
    CGFloat titleWidthForScrolledImage = availableWidth - fixedColumnWidthBeforeImage - intercolumnSpacingBeforeImage;
    CGFloat targetTitleWidth = ((widthClass == SMWorkspaceWidthClass0) && imageColumn != nil)
        ? titleWidthForScrolledImage
        : titleWidthForVisibleImage;
    CGFloat titleWidth = MAX(SMChapterTitleColumnMinimumWidth, targetTitleWidth);

    [titleColumn setMinWidth:SMChapterTitleColumnMinimumWidth];
    [titleColumn setMaxWidth:FLT_MAX];
    [titleColumn setWidth:titleWidth];

    NSRect tableFrame = [_tableView frame];
    tableFrame.size.width = fixedColumnWidthBeforeImage + imageColumnWidth + intercolumnSpacingWidth + titleWidth;
    [_tableView setFrame:tableFrame];
}

#pragma mark - Root View Assembly

- (NSScrollView *)newPrimaryChapterScrollView
{
    NSScrollView *scrollView = [[[NSScrollView alloc] initWithFrame:SMChapterDefaultTableScrollFrame()] autorelease];
    SlateApplyWorkspaceTableBorder(scrollView);
    [scrollView setAutohidesScrollers:YES];
    [scrollView setHasHorizontalScroller:YES];
    [scrollView setHasVerticalScroller:YES];
    [scrollView setHorizontalLineScroll:24.0];
    [scrollView setHorizontalPageScroll:10.0];
    [scrollView setVerticalPageScroll:10.0];
    [scrollView setUsesPredominantAxisScrolling:NO];
    [scrollView setAutoresizingMask:(NSViewMinXMargin | NSViewMaxXMargin | NSViewMinYMargin | NSViewMaxYMargin)];
    return scrollView;
}

#pragma mark - Controller State and Observation

- (void)configureChapterControls
{
    [_cropModePopup selectItemWithTag:SMChapterCropModeManual];
    [self startObservingWorkspaceHasMovieIfNeeded];
    [self updateChapterControlEnabledStates];
}

- (void)updateChapterControlEnabledStates
{
    BOOL hasMovie = [_workspaceController hasMovie];
    BOOL jumpEnabledForCurrentContext = [self isQuadrantViewEnabledForCurrentContext];

    [_cropModePopup setEnabled:hasMovie];
    [_jumpToImgTC setEnabled:jumpEnabledForCurrentContext];
    [_zoomPopUpButton setEnabled:jumpEnabledForCurrentContext];
    if (!jumpEnabledForCurrentContext && _jumpToImgTC != nil && [_jumpToImgTC state] != NSControlStateValueOff) {
        [_jumpToImgTC setState:NSControlStateValueOff];
    }

    [self updateQuadrantViewForCurrentContext];
}

- (BOOL)isQuadrantViewEnabledForCurrentContext
{
    if (_workspaceController == nil
            || ![_workspaceController hasMovie]
            || !_hasPackageContext) { return NO; }

    if (_playerView.movie == nil) { return NO; }

    NSURL *movieURL = [_playerView.movie URL];
    NSString *moviePath = [movieURL path];

    if (!SMChapterStringHasContent(moviePath)) { return NO; }

    return [_workspaceController packageMatchesMovieAtURL:[NSURL fileURLWithPath:moviePath]];
}

- (void)updateQuadrantViewForCurrentContext
{
    if (_quadrantView == nil) { return; }

    if ([self isQuadrantViewEnabledForCurrentContext])
    {
        [self syncQuadrantBackgroundToPlayerView];
        [_quadrantView setDisabledAppearanceEnabled:NO];
        return;
    }

    [_quadrantView setDisabledAppearanceEnabled:YES];
}

- (BOOL)canJumpToChapterMarkerTime:(long long)targetTime
                        markerLabel:(NSString *)markerLabel
                           rowIndex:(NSInteger)rowIndex
{
    if (_playerView.movie == nil) { return NO; }

    long long durationTime = [_playerView.movie durationTimeValue];

    if (durationTime <= 0) { return NO; }

    if (targetTime < 0 || targetTime > durationTime) {
        NSString *markerTimecode = [self getTimeCodeStringForTimeValue:MAX(0LL, targetTime)];
        NSString *durationTimecode = [self getTimeCodeStringForTimeValue:durationTime];
        NSString *status = [NSString stringWithFormat:SMChapterJumpBlockedStatusFormat,
                            (long)rowIndex + 1,
                            (SMChapterStringHasContent(markerLabel) ? markerLabel : @"chapter"),
                            (markerTimecode ?: @""),
                            (durationTimecode ?: @"")];
        [_workspaceController showStatusMessage:status persist:NO];
        return NO;
    }

    return YES;
}

@synthesize workspaceController = _workspaceController;

- (void)setWorkspaceController:(WorkspaceWindowController *)workspaceController
{
    if (_workspaceController == workspaceController) {
        return;
    }
    [_quadrantView endCornerPress];
    [self stopObservingWorkspaceHasMovieIfNeeded];

    _workspaceController = workspaceController;

    if (self.isViewLoaded)
    {
        [self startObservingWorkspaceHasMovieIfNeeded];
        [self updateChapterControlEnabledStates];
    }
}

- (void)startObservingWorkspaceHasMovieIfNeeded
{
    if (_isObservingHasMovie) {
        return;
    }

    WorkspaceWindowController *workspace = _workspaceController;
    if (workspace == nil) {
        return;
    }

    @try {
        [workspace addObserver:self
                      forKeyPath:@"hasMovie"
                         options:NSKeyValueObservingOptionInitial
                         context:SMChapterHasMovieKVOContext];
        _isObservingHasMovie = YES;
    } @catch (NSException *exception) {
        #pragma unused(exception)
        _isObservingHasMovie = NO;
    }
}

- (void)stopObservingWorkspaceHasMovieIfNeeded
{
    if (!_isObservingHasMovie) { return; }

    WorkspaceWindowController *workspace = _workspaceController;
    @try {
        [workspace removeObserver:self forKeyPath:@"hasMovie" context:SMChapterHasMovieKVOContext];
    } @catch (NSException *exception) {
        #pragma unused(exception)
    }
    _isObservingHasMovie = NO;
}

- (void)observeValueForKeyPath:(NSString *)keyPath
                      ofObject:(id)object
                        change:(NSDictionary *)change
                       context:(void *)context
{
    #pragma unused(object, change)
    if (context == SMChapterHasMovieKVOContext && [keyPath isEqualToString:@"hasMovie"]) {
        [self updateChapterControlEnabledStates];
        return;
    }

    [super observeValueForKeyPath:keyPath ofObject:object change:change context:context];
}

#pragma mark - Validation

- (void)applyCanonicalValidationFindings:(NSArray *)findings
{
    NSArray *canonicalFindings = SlateInspectorRailCanonicalFindingsArray(findings);
    [_canonicalValidationFindings release];
    _canonicalValidationFindings = [canonicalFindings copy];

    NSString *toolTip = SlateInspectorRailFindingsSummaryToolTip(_canonicalValidationFindings,
                                                                   SMChapterReadinessFindingsToolTipTitle);
    [_tableView setToolTip:SlateInspectorRailCopyHintTooltip(toolTip)];
    [self updateChapterReadinessPanelPresentation];
}

- (NSArray *)canonicalValidationFindings
{
    return (_canonicalValidationFindings ?: [NSArray array]);
}

- (BOOL)shouldJumpToImageTimeForChapterSelection
{
    return (!_suppressChapterSelectionJump
            && _jumpToImgTC != nil
            && [_jumpToImgTC isEnabled]
            && ([_jumpToImgTC state] == NSControlStateValueOn));
}

#pragma mark - Scanability

- (void)applyChapterScanabilityMetrics
{
    if (_tableView != nil) {
        [_tableView setRowHeight:SMChapterTableRowHeight];

        NSFont *headerFont = SMChapterTableHeaderFont();
        for (NSTableColumn *column in [_tableView tableColumns]) {
            [[column headerCell] setFont:headerFont];
        }
        NSScrollView *tableScrollView = [_tableView enclosingScrollView];
        [tableScrollView setFocusRingType:NSFocusRingTypeNone];
        [tableScrollView setVerticalLineScroll:[_tableView rowHeight]];
    }
}

#pragma mark - Readiness Rail

- (NSTextField *)newChapterOverlayLabelWithString:(NSString *)stringValue
                                              font:(NSFont *)font
                                         textColor:(NSColor *)textColor
                                         alignment:(NSTextAlignment)alignment
                                         multiLine:(BOOL)multiLine
{
    return SlateInspectorRailCreateLabel(stringValue,
                                           font,
                                           textColor,
                                           alignment,
                                           multiLine);
}

- (void)ensureChapterLayoutSupplementaryViews
{
    if (_inspectorGroupBox == nil) {
        _inspectorGroupBox = [[NSBox alloc] initWithFrame:NSZeroRect];
        SlateInspectorRailApplyToolGroupBoxStyle(_inspectorGroupBox);
        [_inspectorGroupBox setHidden:YES];
        [[self view] addSubview:_inspectorGroupBox positioned:NSWindowBelow relativeTo:nil];
    }

    if (_inspectorSectionLabel == nil) {
        _inspectorSectionLabel = [[self newChapterOverlayLabelWithString:@"Crop + Image Inspector"
                                                                    font:[NSFont boldSystemFontOfSize:11.5]
                                                               textColor:[NSColor secondaryLabelColor]
                                                               alignment:NSTextAlignmentLeft
                                                             multiLine:NO] retain];
        SlateInspectorRailApplySectionHeaderStyle(_inspectorSectionLabel);
        [[self view] addSubview:_inspectorSectionLabel];
    }

    if (_readinessPresenter == nil) {
        _readinessPresenter = [[UtilReadinessRailPresenter alloc] initWithFindingsToolTipTitle:SMChapterReadinessFindingsToolTipTitle
                                                                  pinDefaultsKey:SMChapterInspectorRailPinnedDefaultsKey
                                                                           owner:self];
    }
    [_readinessPresenter ensureViewsInSuperview:[self view]];

    if (_tableEmptyStateLabel == nil) {
        _tableEmptyStateLabel = [[self newChapterOverlayLabelWithString:@""
                                                                   font:[NSFont systemFontOfSize:12.0]
                                                              textColor:[NSColor secondaryLabelColor]
                                                              alignment:NSTextAlignmentCenter
                                                            multiLine:YES] retain];
        SlateInspectorRailApplyStateMessageStyle(_tableEmptyStateLabel);
        [_tableEmptyStateLabel setHidden:YES];
        [[self view] addSubview:_tableEmptyStateLabel];
    }

    [_readinessPresenter restoreSubviewOrderWithOverlays:@[_tableEmptyStateLabel]];
}

- (NSInteger)chapterRowIndexForReadinessFinding:(NSDictionary *)finding
{
    if (![finding isKindOfClass:[NSDictionary class]]) {
        return NSNotFound;
    }

    NSInteger rowIndex = SMChapterRowIndexFromFindingScope([finding objectForKey:SMValidationFindingKeyScope]);
    if (rowIndex != NSNotFound) {
        return rowIndex;
    }

    NSString *code = [finding objectForKey:SMValidationFindingKeyCode];
    if (SMChapterStringHasContent(code) && [code isEqualToString:SMValidationFindingCodeChaptersChapterImageIsNotMarkedValid]) {
        return [self firstInvalidImageRowIndex];
    }

    return NSNotFound;
}

- (void)updateChapterReadinessPanelPresentation
{
    [self ensureChapterLayoutSupplementaryViews];

    NSString *emptyStatus = _hasPackageContext ? SMChapterReadinessStatusNoFindings : SMChapterReadinessStatusNoPackageLoaded;
    NSString *emptyMessage = _hasPackageContext ? SMChapterReadinessEmptyMessageNoFindings : @"";
    [_readinessPresenter presentFindings:[self canonicalValidationFindings]
                                 paneKey:SlateReviewPaneKeyChapter
                             emptyStatus:emptyStatus
                            emptyMessage:emptyMessage
                      jumpLinkForFinding:^NSString *(NSDictionary *finding) {
        NSInteger rowIndex = [self chapterRowIndexForReadinessFinding:finding];
        return rowIndex >= 0 && rowIndex < [_tableView numberOfRows]
            ? SlateInspectorRailJumpLink(@"chapters", rowIndex) : nil;
    }];
}

- (BOOL)textView:(NSTextView *)textView clickedOnLink:(id)link atIndex:(NSUInteger)charIndex
{
    #pragma unused(charIndex)
    if (![_readinessPresenter ownsTextView:textView]) {
        return NO;
    }

    NSInteger rowIndex = NSNotFound;
    NSString *target = SlateInspectorRailJumpTargetFromLink(link, &rowIndex);
    if (![target isEqualToString:@"chapters"]) {
        return NO;
    }

    if (rowIndex >= 0 && rowIndex < [_tableView numberOfRows] && SlateInspectorRailFocusView(_tableView)) {
        _suppressChapterSelectionJump = YES;
        @try {
            [_tableView selectRowIndexes:[NSIndexSet indexSetWithIndex:rowIndex] byExtendingSelection:NO];
        } @finally {
            _suppressChapterSelectionJump = NO;
        }
        [_tableView scrollRowToVisible:rowIndex];
    }

    return YES;
}

#pragma mark - Rail Layout Helpers

- (void)setChapterPanelView:(NSView *)view frame:(NSRect)frame hidden:(BOOL)hidden
{
    if (view == nil) {
        return;
    }

    [view setHidden:hidden];
    [view setFrame:frame];
}

- (void)hideChapterInspectorControls
{
    [self setChapterPanelView:_jumpToImgTC frame:SMChapterDefaultJumpToImageTimeFrame() hidden:YES];
    [self setChapterPanelView:_cropModePopup frame:SMChapterDefaultCropModePopupFrame() hidden:YES];
    [self setChapterPanelView:_zoomPopUpButton frame:NSZeroRect hidden:YES];
}

- (void)hideChapterInspectorRail
{
    [self setChapterPanelView:_inspectorSectionLabel frame:NSZeroRect hidden:YES];
    [self setChapterPanelView:_inspectorGroupBox frame:NSZeroRect hidden:YES];
    [self hideChapterInspectorControls];
    [self setChapterPanelView:_quadrantView frame:SMChapterDefaultQuadrantFrame() hidden:YES];
}

- (void)applyChapterInspectorRailFrame:(NSRect)inspectorGroupFrame
                     sectionLabelHeight:(CGFloat)sectionLabelHeight
{
    [_inspectorSectionLabel setHidden:NO];

    CGFloat inspectorHeaderInsetX = SMChapterInspectorGroupHeaderInsetX;
    CGFloat inspectorHeaderTopInset = SMChapterInspectorGroupHeaderTopInset;
    [_inspectorGroupBox setFrame:inspectorGroupFrame];
    [_inspectorGroupBox setHidden:NO];
    CGFloat headerX = NSMinX(inspectorGroupFrame) + inspectorHeaderInsetX;
    CGFloat headerY = NSMaxY(inspectorGroupFrame) - sectionLabelHeight - inspectorHeaderTopInset;
    CGFloat popupWidth = SMChapterInspectorCropPopupWidth;
    CGFloat popupHeight = SMChapterInspectorPopupHeight;
    CGFloat popupX = NSMaxX(inspectorGroupFrame) - inspectorHeaderInsetX - popupWidth;
    CGFloat popupY = headerY + (sectionLabelHeight - popupHeight) / 2.0 - SMChapterInspectorCropPopupTopOffset;
    NSRect cropPopupFrame = NSMakeRect(popupX, popupY, popupWidth, popupHeight);
    [_inspectorSectionLabel setFrame:NSMakeRect(headerX, headerY,
                                                popupX - headerX - SlateInspectorRailSectionGap(),
                                                sectionLabelHeight)];
    [self setChapterPanelView:_cropModePopup frame:cropPopupFrame hidden:NO];

    [self layoutChapterInspectorControlsInRailFrame:inspectorGroupFrame];
}

- (void)layoutChapterInspectorControlsInRailFrame:(NSRect)railFrame
{
    CGFloat railPadding = SMChapterInspectorRailPadding;

    CGFloat controlY = railFrame.origin.y + railPadding;
    CGFloat controlInsetX = 12.0;
    NSRect jumpFrame = [_jumpToImgTC frame];
    jumpFrame.origin.x = NSMinX(railFrame) + controlInsetX;
    jumpFrame.origin.y = controlY;

    CGFloat popupWidth = SMChapterInspectorZoomPopupWidth;
    CGFloat popupHeight = SMChapterInspectorPopupHeight;
    CGFloat popupX = NSMaxX(railFrame) - controlInsetX - popupWidth;
    jumpFrame.size.width = MIN(240.0, popupX - NSMinX(jumpFrame) - SlateInspectorRailColumnGap());
    NSRect zoomPopupFrame = NSMakeRect(popupX, NSMidY(jumpFrame) - popupHeight / 2.0,
                                      popupWidth, popupHeight);

    [self setChapterPanelView:_jumpToImgTC frame:jumpFrame hidden:NO];
    [self setChapterPanelView:_zoomPopUpButton frame:zoomPopupFrame hidden:NO];

    NSRect quadrantFrame = SlateInspectorRailSquareContentFrame(railFrame);
    [self setChapterPanelView:_quadrantView frame:quadrantFrame hidden:NO];
    // Preserve the poster crops and wipe magnification as the display frame resizes.
    [_quadrantView setBoundsSize:NSMakeSize(SMChapterQuadrantCanvasSideLength, SMChapterQuadrantCanvasSideLength)];
}

- (void)updateChapterEmptyStatePresentation
{
    [self ensureChapterLayoutSupplementaryViews];

    NSScrollView *tableScrollView = [_tableView enclosingScrollView];
    if (tableScrollView == nil || _quadrantView == nil) {
        return;
    }

    NSInteger rowCount = [self chapterSnapshotRowCount];
    BOOL hasRows = rowCount > 0;

    NSString *tableMessage = @"";
    if (!hasRows) {
        tableMessage = _hasPackageContext
            ? SMChapterTableNoRowsMessage
            : @"";
    }
    BOOL showTableMessage = SMChapterStringHasContent(tableMessage) && !hasRows;
    [_tableEmptyStateLabel setStringValue:showTableMessage ? tableMessage : @""];
    [_tableEmptyStateLabel setHidden:!showTableMessage];

    NSRect tableFrame = [tableScrollView frame];
    NSRect tableEmptyFrame = NSInsetRect(tableFrame, SMChapterTableEmptyStateInset, SMChapterTableEmptyStateInset);
    tableEmptyFrame.origin.y = tableFrame.origin.y + floor((tableFrame.size.height - SMChapterTableEmptyStateHeight) / 2.0);
    tableEmptyFrame.size.height = SMChapterTableEmptyStateHeight;
    [_tableEmptyStateLabel setFrame:tableEmptyFrame];

    BOOL inspectorRailVisible = (_inspectorSectionLabel != nil && ![_inspectorSectionLabel isHidden]);
    if (!inspectorRailVisible) {
        [self setChapterPanelView:_quadrantView frame:SMChapterDefaultQuadrantFrame() hidden:YES];
        return;
    }

    [_quadrantView setHidden:NO];
}

#pragma mark - Workspace Layout

// Width class drives the rail choreography; table columns stay boring.
- (void)applyWorkspaceLayoutForWidth:(CGFloat)workspaceWidth
{
    [self ensureChapterLayoutSupplementaryViews];
    [self updateChapterControlEnabledStates];

    SMWorkspaceWidthClass widthClass = SMWorkspaceWidthClassForWidth(workspaceWidth);
    NSScrollView *tableScrollView = [_tableView enclosingScrollView];
    if (tableScrollView != nil && _quadrantView != nil) {
        NSRect viewBounds = [[self view] bounds];
        NSRect defaultRootFrame = SMChapterDefaultRootFrame();
        NSRect layoutBounds = SlateWorkspaceCenteredContentEnvelope(viewBounds,
                                                                    NSWidth(defaultRootFrame),
                                                                    NSHeight(defaultRootFrame),
                                                                    SlateWorkspaceHorizontalExpansionAllowance(),
                                                                    SlateWorkspaceVerticalExpansionAllowance());
        CGFloat tableStartX = NSMinX(layoutBounds) + SlateWorkspacePrimaryPaneTableAnchorX();
        CGFloat workspaceBottomY = NSMinY(layoutBounds) + SlateInspectorRailEffectiveBottomInsetForHostView([self view]);
        CGFloat sectionLabelHeight = SlateInspectorRailSectionHeaderHeight();
        CGFloat railContentTopY = NSMaxY(layoutBounds) - (NSHeight(defaultRootFrame) - SlateInspectorRailDesignTopY());
        CGFloat maxTableContentTopY = workspaceBottomY + SMChapterMaximumTableHeightForVisibleRows();
        CGFloat tableContentTopY = MIN(maxTableContentTopY, railContentTopY);
        CGFloat tableWidth = MAX(0.0, NSMaxX(layoutBounds) - SlateInspectorRailRightInset() - tableStartX);
        NSRect tableFrame = NSMakeRect(tableStartX,
                                       workspaceBottomY,
                                       tableWidth,
                                       MAX(1.0, tableContentTopY - workspaceBottomY));
        SlateInspectorRailTableLayout layout = SlateInspectorRailLayoutForTable(layoutBounds, tableFrame, railContentTopY, widthClass,
                                                                                [_readinessPresenter isPinned]);
        [tableScrollView setFrame:layout.tableFrame];

        if (layout.showInspector) {
            [self applyChapterInspectorRailFrame:layout.inspectorFrame
                              sectionLabelHeight:sectionLabelHeight];
        } else {
            [self hideChapterInspectorRail];
        }

        if (layout.showReadiness) {
            [_readinessPresenter layoutRailAtX:layout.readinessX
                                         topY:railContentTopY
                                      bottomY:workspaceBottomY];
        } else {
            [_readinessPresenter hideRail];
        }
    } else {
        [self hideChapterInspectorRail];
        [_readinessPresenter hideRail];
    }

    [self applyPrimaryChapterTableColumnWidthsForWidthClass:widthClass];
    [[_tableView headerView] setNeedsDisplay:YES];
    [self updateChapterEmptyStatePresentation];
}

#pragma mark - Mode Switch and Probe

- (NSDictionary *)modeSwitchContextSnapshot
{
    NSMutableDictionary *snapshot = [NSMutableDictionary dictionary];
    [snapshot setObject:[NSNumber numberWithInteger:[_tableView selectedRow]]
                 forKey:@"selectedRow"];
    [snapshot setObject:[NSNumber numberWithInteger:[_cropModePopup selectedTag]]
                 forKey:@"cropModeTag"];

    NSDictionary *tableScrollSnapshot = SMChapterScrollSnapshotForScrollView([_tableView enclosingScrollView]);
    if (tableScrollSnapshot != nil) {
        [snapshot setObject:tableScrollSnapshot forKey:@"tableScroll"];
    }

    NSDictionary *readinessScrollSnapshot = SMChapterScrollSnapshotForScrollView([_readinessPresenter scrollView]);
    if (readinessScrollSnapshot != nil) {
        [snapshot setObject:readinessScrollSnapshot forKey:@"readinessScroll"];
    }

    return snapshot;
}

- (NSDictionary *)layoutProbeSnapshot
{
    NSView *rootView = [self view];
    NSRect rootBounds = (rootView != nil) ? [rootView bounds] : NSZeroRect;
    NSScrollView *tableScrollView = [_tableView enclosingScrollView];
    NSRect tableFrame = (tableScrollView != nil) ? [tableScrollView frame] : NSZeroRect;
    NSRect inspectorFrame = (_quadrantView != nil) ? [_quadrantView frame] : NSZeroRect;
    NSRect inspectorGroupFrame = (_inspectorGroupBox != nil) ? [_inspectorGroupBox frame] : NSZeroRect;
    NSScrollView *readinessScrollView = [_readinessPresenter scrollView];
    NSTextField *readinessSectionLabel = [_readinessPresenter sectionLabel];
    NSButton *inspectorPinButton = [_readinessPresenter pinButton];
    NSRect readinessFrame = (readinessScrollView != nil) ? [readinessScrollView frame] : NSZeroRect;
    NSRect readinessLabelFrame = (readinessSectionLabel != nil) ? [readinessSectionLabel frame] : NSZeroRect;
    NSRect pinFrame = (inspectorPinButton != nil) ? [inspectorPinButton frame] : NSZeroRect;

    BOOL inspectorVisible = (_quadrantView != nil && ![_quadrantView isHidden] && NSWidth(inspectorFrame) > 0.0)
        || (_inspectorGroupBox != nil && ![_inspectorGroupBox isHidden] && NSWidth(inspectorGroupFrame) > 0.0);
    BOOL readinessVisible = (readinessScrollView != nil && ![readinessScrollView isHidden] && NSWidth(readinessFrame) > 0.0);
    BOOL pinVisible = (inspectorPinButton != nil && ![inspectorPinButton isHidden]);
    CGFloat rootMaxX = NSMaxX(rootBounds);

    NSMutableDictionary *layoutProbe = [NSMutableDictionary dictionary];
    [layoutProbe setObject:SMChapterProbeRect(rootBounds) forKey:@"rootBounds"];
    [layoutProbe setObject:[NSNumber numberWithDouble:NSWidth(rootBounds)] forKey:@"workspaceWidth"];
    [layoutProbe setObject:SMChapterProbeWidthClassCode(NSWidth(rootBounds)) forKey:@"workspaceWidthClass"];
    [layoutProbe setObject:[NSNumber numberWithBool:inspectorVisible] forKey:@"showInspectorRail"];
    [layoutProbe setObject:[NSNumber numberWithBool:readinessVisible] forKey:@"showReadinessRail"];
    [layoutProbe setObject:[NSNumber numberWithBool:pinVisible] forKey:@"pinVisible"];
    [layoutProbe setObject:[NSNumber numberWithBool:[_readinessPresenter isPinned]] forKey:@"pinState"];
    [layoutProbe setObject:SMChapterProbeRect(tableFrame) forKey:@"tableFrame"];
    [layoutProbe setObject:SMChapterProbeRect(inspectorFrame) forKey:@"inspectorFrame"];
    [layoutProbe setObject:SMChapterProbeRect(inspectorGroupFrame) forKey:@"inspectorGroupFrame"];
    [layoutProbe setObject:SMChapterProbeRect(readinessFrame) forKey:@"readinessFrame"];
    [layoutProbe setObject:SMChapterProbeRect(readinessLabelFrame) forKey:@"readinessLabelFrame"];
    [layoutProbe setObject:SMChapterProbeRect(pinFrame) forKey:@"pinFrame"];

    if (inspectorVisible && NSWidth(tableFrame) > 0.0) {
        [layoutProbe setObject:[NSNumber numberWithDouble:(NSMinX(inspectorGroupFrame) - NSMaxX(tableFrame))]
                        forKey:@"gapTableToInspector"];
        [layoutProbe setObject:[NSNumber numberWithDouble:(rootMaxX - NSMaxX(inspectorGroupFrame))]
                        forKey:@"rightInsetInspector"];
    }
    if (inspectorVisible && readinessVisible) {
        [layoutProbe setObject:[NSNumber numberWithDouble:(NSMinX(readinessFrame) - NSMaxX(inspectorGroupFrame))]
                        forKey:@"gapInspectorToReadiness"];
    }
    if (readinessVisible) {
        [layoutProbe setObject:[NSNumber numberWithDouble:(rootMaxX - NSMaxX(readinessFrame))]
                        forKey:@"rightInsetReadiness"];
    }
    if (pinVisible && readinessSectionLabel != nil) {
        [layoutProbe setObject:[NSNumber numberWithDouble:(NSMinY(pinFrame) - NSMinY(readinessLabelFrame))]
                        forKey:@"pinLabelDeltaY"];
    }

    return layoutProbe;
}

- (void)restoreModeSwitchContextSnapshot:(NSDictionary *)snapshot
{
    if (![snapshot isKindOfClass:[NSDictionary class]]) {
        return;
    }

    NSNumber *cropModeTagValue = [snapshot objectForKey:@"cropModeTag"];
    if ([cropModeTagValue isKindOfClass:[NSNumber class]] && _cropModePopup != nil) {
        NSInteger tagValue = [cropModeTagValue integerValue];
        NSMenuItem *targetItem = [[_cropModePopup menu] itemWithTag:tagValue];
        if (targetItem != nil) {
            [_cropModePopup selectItem:targetItem];
        }
    }

    NSInteger rowCount = [self chapterSnapshotRowCount];
    NSNumber *selectedRowValue = [snapshot objectForKey:@"selectedRow"];
    if ([selectedRowValue isKindOfClass:[NSNumber class]]) {
        NSInteger selectedRow = [selectedRowValue integerValue];
        _suppressChapterSelectionJump = YES;
        @try {
            if (selectedRow >= 0 && selectedRow < rowCount) {
                if ([_tableView selectedRow] != selectedRow) {
                    [_tableView selectRowIndexes:[NSIndexSet indexSetWithIndex:selectedRow] byExtendingSelection:NO];
                }
            } else if (selectedRow < 0 && [_tableView selectedRow] != -1) {
                [_tableView deselectAll:nil];
            }
        } @finally {
            _suppressChapterSelectionJump = NO;
        }
    }

    NSDictionary *tableScrollSnapshot = [snapshot objectForKey:@"tableScroll"];
    SMChapterRestoreScrollSnapshotForScrollView([_tableView enclosingScrollView], tableScrollSnapshot);
    NSDictionary *readinessScrollSnapshot = [snapshot objectForKey:@"readinessScroll"];
    SMChapterRestoreScrollSnapshotForScrollView([_readinessPresenter scrollView], readinessScrollSnapshot);
    [self updateChapterEmptyStatePresentation];
}

- (NSView *)preferredModeFirstResponderView
{
    return _tableView;
}

#pragma mark - Chapter Snapshots

- (void)rebuildChapterSnapshot
{
    WorkspaceWindowController *workspace = _workspaceController;
    NSString *packagePath = [workspace respondsToSelector:@selector(currentPackagePath)]
        ? [workspace currentPackagePath]
        : nil;
    NSDictionary *snapshot = [SlateRuntimeBridge chapterSnapshotForPackagePath:packagePath
                                                                         movie:_playerView.movie
                                                                    hasPackage:_hasPackageContext];
    [_chapterSnapshot release];
    _chapterSnapshot = [snapshot retain];
}

- (NSDictionary *)chapterSnapshot
{
    if (_chapterSnapshot == nil) {
        [self rebuildChapterSnapshot];
    }
    return _chapterSnapshot;
}

- (NSArray *)chapterSnapshotRows
{
    NSArray *rows = [[self chapterSnapshot] objectForKey:SlateChapterSnapshotKeyRows];
    return [rows isKindOfClass:[NSArray class]] ? rows : [NSArray array];
}

- (NSInteger)chapterSnapshotRowCount
{
    return (NSInteger)[[self chapterSnapshotRows] count];
}

- (NSDictionary *)chapterSnapshotRowAtIndex:(NSInteger)rowIndex
{
    NSArray *rows = [self chapterSnapshotRows];
    if (rowIndex < 0
        || rowIndex >= (NSInteger)[rows count]) {
        return nil;
    }

    NSDictionary *row = [rows objectAtIndex:rowIndex];
    return [row isKindOfClass:[NSDictionary class]] ? row : nil;
}

- (NSArray *)chapterInspectorDetailsForSnapshotRow:(NSDictionary *)snapshotRow
{
    if (![snapshotRow isKindOfClass:[NSDictionary class]]) {
        return [NSArray array];
    }

    NSMutableArray *pairs = [NSMutableArray array];
    SMChapterAppendDetailsPairToArray(pairs, @"Title", [snapshotRow objectForKey:SlateChapterSnapshotRowKeyTitle]);
    SMChapterAppendDetailsPairToArray(pairs, @"Media Chapter Time", [snapshotRow objectForKey:SlateChapterSnapshotRowKeyMediaChapterTimecode]);
    SMChapterAppendDetailsPairToArray(pairs, @"Media Image Time", [snapshotRow objectForKey:SlateChapterSnapshotRowKeyMediaImageTimecode]);
    SMChapterAppendDetailsPairToArray(pairs, @"Abs. Chapter Time", [snapshotRow objectForKey:SlateChapterSnapshotRowKeyAbsoluteChapterTimecode]);
    SMChapterAppendDetailsPairToArray(pairs, @"Abs. Image Time", [snapshotRow objectForKey:SlateChapterSnapshotRowKeyAbsoluteImageTimecode]);
    SMChapterAppendDetailsPairToArray(pairs, @"Chapter Time Value", [snapshotRow objectForKey:SlateChapterSnapshotRowKeyChapterTimeValue]);
    SMChapterAppendDetailsPairToArray(pairs, @"Image Time Value", [snapshotRow objectForKey:SlateChapterSnapshotRowKeyImageTimeValue]);
    SMChapterAppendDetailsPairToArray(pairs, @"Crop Values", [snapshotRow objectForKey:SlateChapterSnapshotRowKeyCropDisplay]);
    SMChapterAppendDetailsPairToArray(pairs, @"Image Valid", SlateChapterSnapshotRowBool(snapshotRow, SlateChapterSnapshotRowKeyImageValid) ? @"Yes" : @"No");
    SMChapterAppendDetailsPairToArray(pairs, @"Declared Image Path", [snapshotRow objectForKey:SlateChapterSnapshotRowKeyDeclaredImagePath]);
    SMChapterAppendDetailsPairToArray(pairs, @"Resolved Image Path", [snapshotRow objectForKey:SlateChapterSnapshotRowKeyResolvedImagePath]);
    SMChapterAppendDetailsPairToArray(pairs, @"Image Status", [snapshotRow objectForKey:SlateChapterSnapshotRowKeyImageStatus]);
    return pairs;
}

- (NSString *)chapterInspectorDetailsTextForSnapshotRow:(NSDictionary *)snapshotRow
{
    if (![snapshotRow isKindOfClass:[NSDictionary class]]) {
        return @"";
    }

    NSMutableString *details = [NSMutableString stringWithFormat:@"Row: %@ | Chapter ID: %@ | Title: %@\n\n",
                                SlateChapterSnapshotSafeString([snapshotRow objectForKey:SlateChapterSnapshotRowKeyRow]),
                                SlateChapterSnapshotSafeString([snapshotRow objectForKey:SlateChapterSnapshotRowKeyChapterID]),
                                SlateChapterSnapshotSafeString([snapshotRow objectForKey:SlateChapterSnapshotRowKeyTitle])];

    NSArray *pairs = [snapshotRow objectForKey:SlateChapterSnapshotRowKeyDetails];
    if (![pairs isKindOfClass:[NSArray class]]) {
        pairs = [self chapterInspectorDetailsForSnapshotRow:snapshotRow];
    }
    for (NSDictionary *pair in pairs) {
        if (![pair isKindOfClass:[NSDictionary class]]) {
            continue;
        }
        SMChapterAppendDetailsPair(details,
                                   [pair objectForKey:SlateChapterSnapshotDetailKeyKey],
                                   [pair objectForKey:SlateChapterSnapshotDetailKeyValue]);
    }

    return details;
}

- (NSArray *)chapterInspectorDetailRows
{
    return [self chapterSnapshotRows];
}

- (NSArray *)validationObservedChapterRows
{
    return [NSArray arrayWithArray:[self chapterSnapshotRows]];
}

- (NSImage *)chapterImageForSnapshotRow:(NSDictionary *)snapshotRow usedCapture:(NSDictionary **)usedCapture
{
    NSNumber *rowIndex = [snapshotRow objectForKey:SlateChapterSnapshotRowKeyRowIndex];
    NSDictionary *capture = rowIndex == nil ? nil : [_capturedImagesByRow objectForKey:rowIndex];
    NSString *capturedPath = [capture objectForKey:SMChapterCapturePath];
    if (usedCapture != NULL) {
        *usedCapture = nil;
    }
    if (capturedPath != nil) {
        NSImage *image = [[[NSImage alloc] initWithContentsOfFile:capturedPath] autorelease];
        if (image != nil) {
            if (usedCapture != NULL) {
                *usedCapture = capture;
            }
            return image;
        }
    }

    NSString *resolvedPath = [snapshotRow objectForKey:SlateChapterSnapshotRowKeyResolvedImagePath];
    if (!SMChapterStringHasContent(resolvedPath)) {
        resolvedPath = [snapshotRow objectForKey:SlateChapterSnapshotRowKeyDeclaredImagePath];
    }

    if (!SMChapterStringHasContent(resolvedPath)) {
        return nil;
    }

    return [[[NSImage alloc] initWithContentsOfFile:resolvedPath] autorelease];
}

- (NSImage *)updateQuadrantImageForSnapshotRow:(NSDictionary *)snapshotRow
{
    NSDictionary *capture = nil;
    NSImage *image = [self chapterImageForSnapshotRow:snapshotRow usedCapture:&capture];
    if (_quadrantCapture != capture) {
        [_quadrantCapture release];
        _quadrantCapture = [capture retain];
    }
    [_quadrantView setImage:image];
    return image;
}

static BOOL SMChapterReadCropMargin(NSDictionary *row, NSString *key, CGFloat *margin)
{
    NSString *value = [SlateChapterSnapshotRowString(row, key)
        stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (value.length == 0) {
        *margin = 0.0;
        return YES;
    }
    NSScanner *scanner = [NSScanner scannerWithString:value];
    double parsed = 0.0;
    if (![scanner scanDouble:&parsed] || !scanner.isAtEnd || !isfinite(parsed) || parsed < 0.0) {
        return NO;
    }
    *margin = parsed;
    return YES;
}

static NSRect SMChapterImageCropRect(SMCropMargins margins, NSSize movieSize)
{
    CGRect crop = SMCropRectFromMargins(margins, NSSizeToCGSize(movieSize));
    if (CGRectIsEmpty(crop)) {
        return NSZeroRect;
    }
    // Crop margins start at the top. NSImage source rectangles start at the bottom.
    crop.origin.y = movieSize.height - CGRectGetMaxY(crop);
    return NSRectFromCGRect(crop);
}

static NSRect SMChapterPackagedImageCropRect(NSDictionary *row, NSSize movieSize)
{
    SMCropMargins margins;
    if (movieSize.width <= 0.0 || movieSize.height <= 0.0
        || !SMChapterReadCropMargin(row, SlateChapterSnapshotRowKeyCropLeft, &margins.left)
        || !SMChapterReadCropMargin(row, SlateChapterSnapshotRowKeyCropTop, &margins.top)
        || !SMChapterReadCropMargin(row, SlateChapterSnapshotRowKeyCropRight, &margins.right)
        || !SMChapterReadCropMargin(row, SlateChapterSnapshotRowKeyCropBottom, &margins.bottom)) {
        return NSZeroRect;
    }

    return SMChapterMapImageRect(SMChapterImageCropRect(margins, movieSize), movieSize, SMChapterFullFrame);
}

- (void)loadMovieFrameForQuadrantView:(SMChapterQuadrantView *)quadrantView
{
    if (![self isQuadrantViewEnabledForCurrentContext]) {
        [quadrantView resetMovieFrame];
        return;
    }

    SMMovie *movie = _playerView.movie;
    NSSize movieSize = [[movie attributeForKey:SMMovieNaturalSizeAttribute] sizeValue];
    long long imageTime = 0;
    NSRect cropRect;
    if (_quadrantCapture != nil) {
        imageTime = [[_quadrantCapture objectForKey:SMChapterCaptureTime] longLongValue];
        cropRect = [[_quadrantCapture objectForKey:SMChapterCaptureCropRect] rectValue];
    } else {
        NSDictionary *row = [self chapterSnapshotRowAtIndex:_tableView.selectedRow];
        NSString *timeString = [SlateChapterSnapshotRowString(row, SlateChapterSnapshotRowKeyImageTimeValue)
            stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        NSScanner *scanner = [NSScanner scannerWithString:timeString];
        if (![scanner scanLongLong:&imageTime] || !scanner.isAtEnd) {
            [quadrantView resetMovieFrame];
            return;
        }
        cropRect = SMChapterPackagedImageCropRect(row, movieSize);
    }

    if (imageTime < 0 || imageTime >= [movie durationTimeValue]) {
        [quadrantView resetMovieFrame];
        return;
    }
    [quadrantView loadMovieFrameFromMovie:movie timeValue:imageTime cropRect:cropRect];

    if (!NSIsEmptyRect(cropRect) && !NSIsEmptyRect(_playerView.movieBounds) && movie.rate == 0.0f
        && CMTIME_IS_NUMERIC(movie.player.currentTime) && [movie currentTimeValue] == imageTime) {
        _hadCropBeforeQuadrantHold = _playerView.cropLayer != nil;
        _cropBeforeQuadrantHold = [_playerView sourceCropMarginsFromOverlay];
        NSRect cropFromTop = NSMakeRect(NSMinX(cropRect), 1.0 - NSMaxY(cropRect), NSWidth(cropRect), NSHeight(cropRect));
        SMCropMargins margins = SMCropMarginsFromOverlayRect(NSRectToCGRect(cropFromTop),
            NSRectToCGRect(SMChapterFullFrame), NSSizeToCGSize(movieSize));
        [_workspaceController showCropOverlayWithSourceMargins:margins];
        _quadrantCropLayer = [_playerView.cropLayer retain];
    }
}

- (void)quadrantViewDidEndCornerPress:(SMChapterQuadrantView *)quadrantView
{
    #pragma unused(quadrantView)
    BOOL previewVisible = _quadrantCropLayer != nil && _playerView.cropLayer == _quadrantCropLayer;
    [_quadrantCropLayer release];
    _quadrantCropLayer = nil;
    if (previewVisible) {
        if (_hadCropBeforeQuadrantHold) {
            [_workspaceController showCropOverlayWithSourceMargins:_cropBeforeQuadrantHold];
        } else {
            [_playerView deleteCropRect];
        }
    }
}

- (NSString *)chapterImageStatusForSnapshotRow:(NSDictionary *)snapshotRow
{
    NSString *status = [snapshotRow objectForKey:SlateChapterSnapshotRowKeyImageStatus];
    return SMChapterStringHasContent(status) ? status : @"";
}

- (BOOL)showChapterCropRectStatusForSnapshotRow:(NSDictionary *)snapshotRow
{
    CGFloat top = [[snapshotRow objectForKey:SlateChapterSnapshotRowKeyCropTop] doubleValue];
    CGFloat left = [[snapshotRow objectForKey:SlateChapterSnapshotRowKeyCropLeft] doubleValue];
    CGFloat bottom = [[snapshotRow objectForKey:SlateChapterSnapshotRowKeyCropBottom] doubleValue];
    CGFloat right = [[snapshotRow objectForKey:SlateChapterSnapshotRowKeyCropRight] doubleValue];

    if (!SMChapterStringHasContent([snapshotRow objectForKey:SlateChapterSnapshotRowKeyCropTop])
        || !SMChapterStringHasContent([snapshotRow objectForKey:SlateChapterSnapshotRowKeyCropLeft])
        || !SMChapterStringHasContent([snapshotRow objectForKey:SlateChapterSnapshotRowKeyCropBottom])
        || !SMChapterStringHasContent([snapshotRow objectForKey:SlateChapterSnapshotRowKeyCropRight])) {
        return NO;
    }

    [_workspaceController showChapterCropRectStatusWithTop:top
                                                 left:left
                                               bottom:bottom
                                                right:right
                                              context:nil
                                               suffix:nil
                                              persist:NO];
    return YES;
}

#pragma mark - Chapter Data and Images

- (SMChapterCropMode)selectedChapterCropMode
{
    if (_cropModePopup == nil) {
        return SMChapterCropModeManual;
    }

    NSInteger selectedTag = [_cropModePopup selectedTag];
    if (selectedTag < SMChapterCropModeManual || selectedTag > SMChapterCropModeNone) {
        return SMChapterCropModeManual;
    }

    return (SMChapterCropMode)selectedTag;
}

- (NSArray *)cropDetectionSampleImagesForMovie:(SMMovie *)movie
                                     timeValue:(long long)timeValue
{
    if (movie == nil) {
        return [NSArray array];
    }

    long long originalTimeValue = [movie currentTimeValue];
    NSMutableArray *images = [NSMutableArray array];
    NSInteger offsets[] = { -12, -6, 0, 6, 12 };
    NSUInteger offsetCount = sizeof(offsets) / sizeof(offsets[0]);

    for (NSUInteger index = 0; index < offsetCount; index++) {
        [movie setCurrentTimeValue:(timeValue + offsets[index])];
        NSImage *image = [movie currentFrameImage];
        if (image != nil) {
            [images addObject:image];
        }
    }

    [movie setCurrentTimeValue:originalTimeValue];
    return images;
}

- (void)applyChapterSnapshot:(NSDictionary *)chapterSnapshot
{
    [_capturedImagesByRow removeAllObjects];
    _hasPackageContext = ([[chapterSnapshot objectForKey:SlateChapterSnapshotKeyHasPackage] boolValue]
                          && [[chapterSnapshot objectForKey:SlateChapterSnapshotKeySchemaVersion] isEqualToString:SlateChapterSnapshotSchemaVersion1]);
    [self updateQuadrantImageForSnapshotRow:nil];
    [self updateChapterControlEnabledStates];

    [_chapterSnapshot release];
    _chapterSnapshot = [chapterSnapshot retain];
    [_tableView reloadData];
    if ([self chapterSnapshotRowCount] > 0) {
        if ([_tableView selectedRow] == 0) {
            [self updateQuadrantImageForSnapshotRow:[self chapterSnapshotRowAtIndex:0]];
        } else {
            _suppressChapterSelectionJump = YES;
            @try {
                [_tableView selectRowIndexes:[NSIndexSet indexSetWithIndex:0] byExtendingSelection:NO];
            } @finally {
                _suppressChapterSelectionJump = NO;
            }
        }
    }
    [self updateChapterEmptyStatePresentation];
    [self updateChapterReadinessPanelPresentation];
}

- (NSInteger)firstInvalidImageRowIndex
{
    NSDictionary *finding = SMChapterCanonicalFindingWithCode([self canonicalValidationFindings],
                                                               SMValidationFindingCodeChaptersChapterImageIsNotMarkedValid);
    if (finding != nil) {
        NSInteger canonicalRowIndex = SMChapterRowIndexFromFindingScope([finding objectForKey:SMValidationFindingKeyScope]);
        if (canonicalRowIndex != NSNotFound) {
            return canonicalRowIndex;
        }
    }

    NSArray *snapshotRows = [self chapterSnapshotRows];
    for (NSInteger index = 0; index < (NSInteger)[snapshotRows count]; index++) {
        NSDictionary *snapshotRow = [snapshotRows objectAtIndex:index];
        if (![snapshotRow isKindOfClass:[NSDictionary class]]) {
            continue;
        }
        if (!SlateChapterSnapshotRowBool(snapshotRow, SlateChapterSnapshotRowKeyImageValid)) {
            return index;
        }
    }

    return NSNotFound;
}

-(BOOL)hasInvalidImageFlags
{
    NSDictionary *finding = SMChapterCanonicalFindingWithCode([self canonicalValidationFindings],
                                                               SMValidationFindingCodeChaptersChapterImageIsNotMarkedValid);
    if (finding == nil) {
        return NO;
    }

    NSInteger invalidRowIndex = [self firstInvalidImageRowIndex];
    NSString *title = [finding objectForKey:SMValidationFindingKeyTitle];
    NSString *evidence = [finding objectForKey:SMValidationFindingKeyEvidence];
    NSString *fallbackEvidence = (invalidRowIndex == NSNotFound)
        ? @"Readiness blocker active (code: chapters.chapter_image_is_not_marked_valid)."
        : [NSString stringWithFormat:@"Readiness blocker active (code: chapters.chapter_image_is_not_marked_valid) at chapter row %ld.", (long)invalidRowIndex + 1];

    NSAlert *alert = [[[NSAlert alloc] init] autorelease];

    [alert addButtonWithTitle:@"OK"];
    [alert setMessageText:(SMChapterStringHasContent(title) ? title : @"Chapter image readiness blocker")];
    [alert setInformativeText:(SMChapterStringHasContent(evidence) ? evidence : fallbackEvidence)];
    [alert setAlertStyle:NSCriticalAlertStyle];

    [alert beginSheetModalForWindow:[[self view]window] modalDelegate:self didEndSelector:nil contextInfo:nil];
    return YES;
}

#pragma mark - Table View

-(void)tableViewSelectionDidChange:(NSNotification *)aNotification
{
	#pragma unused(aNotification)
    NSInteger   rowIdx = [_tableView selectedRow];

    if (rowIdx > -1)
    {
        NSDictionary    *snapshotRow = [self chapterSnapshotRowAtIndex:rowIdx];

        NSString        *imageStatus = [self chapterImageStatusForSnapshotRow:snapshotRow];
        long long imageTime = SlateChapterSnapshotRowLongLong(snapshotRow, SlateChapterSnapshotRowKeyImageTimeValue);
        BOOL jumpToImageTime = [self shouldJumpToImageTimeForChapterSelection];
        if (jumpToImageTime) {
            long long targetTime = imageTime;
            NSString *targetLabel = @"image-time";
            if ([self canJumpToChapterMarkerTime:targetTime markerLabel:targetLabel rowIndex:rowIdx]) {
                [_playerView.movie setCurrentTimeValue:targetTime];
            }
        }

        NSImage *image = [self updateQuadrantImageForSnapshotRow:snapshotRow];
        if (image == nil && SMChapterStringHasContent(imageStatus)) {
            [_workspaceController showStatusMessage:imageStatus persist:NO];
        } else if (image != nil) {
            [self showChapterCropRectStatusForSnapshotRow:snapshotRow];
        }
    }
    else
    {
        [self updateQuadrantImageForSnapshotRow:nil];
    }

    [self updateChapterEmptyStatePresentation];
}

- (void)tableViewColumnDidResize:(NSNotification *)notification
{
    if ([notification object] != _tableView) {
        return;
    }

    [self persistResizableChapterColumnWidths];
}

-(NSInteger)numberOfRowsInTableView:(NSTableView *)aTableView
{
    #pragma unused(aTableView)
    return [self chapterSnapshotRowCount];
}

-(id)tableView:(NSTableView *)t objectValueForTableColumn:(NSTableColumn *)tableColumn row:(NSInteger)rowIdx
{
    #pragma unused(t)
    id              objectValue = nil;
    NSString        *colID = [tableColumn identifier];
	NSDictionary    *snapshotRow = [self chapterSnapshotRowAtIndex:rowIdx];

    if (snapshotRow == nil) return nil;

	if ([colID isEqualToString:SlateChapterSnapshotColumnTitle])
		objectValue = SlateChapterSnapshotRowString(snapshotRow, SlateChapterSnapshotRowKeyTitle);
    else if ([colID isEqualToString:SlateChapterSnapshotColumnMediaChapterTimecode])
        objectValue = SlateChapterSnapshotRowString(snapshotRow, SlateChapterSnapshotRowKeyMediaChapterTimecode);
    else if ([colID isEqualToString:SlateChapterSnapshotColumnMediaImageTimecode])
        objectValue = SlateChapterSnapshotRowString(snapshotRow, SlateChapterSnapshotRowKeyMediaImageTimecode);
    else if ([colID isEqualToString:SlateChapterSnapshotColumnAbsoluteChapterTimecode])
        objectValue = SlateChapterSnapshotRowString(snapshotRow, SlateChapterSnapshotRowKeyAbsoluteChapterTimecode);
    else if ([colID isEqualToString:SlateChapterSnapshotColumnAbsoluteImageTimecode])
        objectValue = SlateChapterSnapshotRowString(snapshotRow, SlateChapterSnapshotRowKeyAbsoluteImageTimecode);
    else if ([colID isEqualToString:SlateChapterSnapshotColumnCrop])
        objectValue = SlateChapterSnapshotRowString(snapshotRow, SlateChapterSnapshotRowKeyCropDisplay);
    else if ([colID isEqualToString:SlateChapterSnapshotColumnImageFilePath])
        objectValue = [self chapterImageForSnapshotRow:snapshotRow usedCapture:NULL];

    return (objectValue);
}

#pragma mark - Image Capture

- (NSString *)getLocalImageFullPath:(NSInteger)rowNumber
{
    NSFileManager *fileManager = [NSFileManager defaultManager];
    NSURL *picturesURL = [[fileManager URLsForDirectory:NSPicturesDirectory inDomains:NSUserDomainMask] firstObject];
    NSString *title = [[_playerView.movie attributeForKey:SMMovieDisplayNameAttribute] stringByDeletingPathExtension];
    if (picturesURL == nil || [title length] == 0) {
        return nil;
    }

    NSURL *directoryURL = [picturesURL URLByAppendingPathComponent:title isDirectory:YES];
    if (![fileManager createDirectoryAtURL:directoryURL withIntermediateDirectories:YES attributes:nil error:NULL]) {
        return nil;
    }
    NSString *fileName = [NSString stringWithFormat:@"CHAPTER_%ld.jpg", (long)rowNumber];
    return [[directoryURL URLByAppendingPathComponent:fileName isDirectory:NO] path];
}

- (NSDictionary *)captureImageForRow:(NSInteger)rowNumber atTime:(long long)timeValue
{
    SMMovie *movie = _playerView.movie;
    NSSize naturalSize = [[movie attributeForKey:SMMovieNaturalSizeAttribute] sizeValue];
    SMCropMargins margins = SMCropMarginsZero();
    NSString *cropModeLabel = @"Manual";
    SMChapterCropMode cropMode = [self selectedChapterCropMode];

    if (cropMode == SMChapterCropModeManual && _playerView.cropLayer) {
        margins = SMCropMarginsSnapToEven([_playerView sourceCropMarginsFromOverlay], NSSizeToCGSize(naturalSize));
    } else if (cropMode == SMChapterCropModeConservativeAuto) {
        NSArray *sampleImages = [self cropDetectionSampleImagesForMovie:movie timeValue:timeValue];
        SMCropDetectionResult detection = SMCropDetectorConservativeBlackBorderDetectionForImagesDefault(sampleImages,
                                                                                                               NSSizeToCGSize(naturalSize));
        if (detection.hasDetection) {
            margins = detection.margins;
            cropModeLabel = [NSString stringWithFormat:@"Conservative Auto %.0f%%", detection.confidence * 100.0f];
        } else {
            cropModeLabel = @"Conservative Auto 0%";
        }
    } else if (cropMode == SMChapterCropModeNone) {
        cropModeLabel = @"None";
    }

    [movie setCurrentTimeValue:timeValue];

    NSRect cropRect = SMChapterImageCropRect(margins, naturalSize);
    NSImage *normalizedImage = SMCropDetectorResizedImage([movie frameImageAtTimeValue:timeValue], naturalSize);
    NSImage *cropped = SMChapterImageFromRect(normalizedImage, NSRectToCGRect(cropRect));
    NSString *scaleString = nil;
    NSImage *scaled = SMChapterRescaledImage(cropped, &scaleString);

    NSData *tiff = [scaled TIFFRepresentation];
    NSBitmapImageRep *bitmap = [tiff length] > 0 ? [[NSBitmapImageRep alloc] initWithData:tiff] : nil;
    NSData *jpeg = [bitmap representationUsingType:NSJPEGFileType properties:@{}];
    [bitmap release];
    if ([jpeg length] == 0) {
        [_workspaceController showStatusMessage:@"Could not capture the current movie frame." persist:NO];
        return nil;
    }

    NSString *path = [self getLocalImageFullPath:rowNumber];
    if (path == nil || ![jpeg writeToFile:path atomically:YES]) {
        [_workspaceController showStatusMessage:@"Could not save the captured chapter image in Pictures." persist:NO];
        return nil;
    }

    [_workspaceController showChapterCropRectStatusWithTop:margins.top
                                                left:margins.left
                                              bottom:margins.bottom
                                               right:margins.right
                                             context:[NSString stringWithFormat:@"%@ chapter crop rect", cropModeLabel]
                                              suffix:scaleString
                                             persist:NO];
    NSRect comparisonCrop = SMChapterMapImageRect(cropRect, naturalSize, SMChapterFullFrame);
    return @{SMChapterCapturePath: path,
             SMChapterCaptureTime: @(timeValue),
             SMChapterCaptureCropRect: [NSValue valueWithRect:comparisonCrop]};
}

- (IBAction)grabChapterImage:(id)sender
{
    #pragma unused (sender)
    [self becomeFirstResponder];

    NSInteger rowIndex = [_tableView selectedRow];
    NSDictionary *row = [self chapterSnapshotRowAtIndex:rowIndex];
    if (row == nil) {
        [_workspaceController showStatusMessage:@"No Chapter Selected" persist:NO];
        return;
    }
    if (![self isQuadrantViewEnabledForCurrentContext]) {
        [_workspaceController showStatusMessage:@"Load the package's movie before capturing a chapter image." persist:NO];
        return;
    }

    long long timeValue = [_playerView.movie currentTimeValue];
    NSDictionary *nextRow = [self chapterSnapshotRowAtIndex:rowIndex + 1];
    BOOL isBeforeChapter = timeValue < SlateChapterSnapshotRowLongLong(row, SlateChapterSnapshotRowKeyChapterTimeValue);
    BOOL isAtOrAfterNextChapter = nextRow != nil
        && timeValue >= SlateChapterSnapshotRowLongLong(nextRow, SlateChapterSnapshotRowKeyChapterTimeValue);
    if (isBeforeChapter || isAtOrAfterNextChapter) {
        NSAlert *alert = [[[NSAlert alloc] init] autorelease];
        [alert addButtonWithTitle:@"OK"];
        if (isBeforeChapter) {
            [alert setMessageText:@"Image Time Before Current Chapter Time"];
            [_workspaceController showStatusMessage:@"Can't grab image for this Chapter before this Chapter's start time" persist:NO];
        } else {
            [alert setMessageText:@"Image Time At or After Next Chapter Time"];
            [_workspaceController showStatusMessage:@"Can't grab image for this Chapter at or after the next Chapter's start time" persist:NO];
        }
        [alert setAlertStyle:NSCriticalAlertStyle];
        [alert beginSheetModalForWindow:[[self view] window] modalDelegate:self didEndSelector:nil contextInfo:nil];
        return;
    }

    NSDictionary *capture = [self captureImageForRow:rowIndex + 1 atTime:timeValue];
    if (capture == nil) {
        return;
    }

    if (_capturedImagesByRow == nil) {
        _capturedImagesByRow = [[NSMutableDictionary alloc] init];
    }
    // Show the local capture without changing the package metadata used by validation.
    [_capturedImagesByRow setObject:capture forKey:@(rowIndex)];
    NSInteger imageColumn = [_tableView columnWithIdentifier:SlateChapterSnapshotColumnImageFilePath];
    if (imageColumn >= 0 && imageColumn < [_tableView numberOfColumns]) {
        [_tableView reloadDataForRowIndexes:[NSIndexSet indexSetWithIndex:rowIndex]
                             columnIndexes:[NSIndexSet indexSetWithIndex:imageColumn]];
    }
    [self updateQuadrantImageForSnapshotRow:row];
}

#pragma mark - Timecode Utilities

-(NSString *)getTimeCodeStringForTimeValue:(long long)timeValue
{
    return [_playerView.movie timeCodeStringForTimeValue:timeValue];
}

#pragma mark - Teardown

-(void) dealloc
{
    [self stopObservingWorkspaceHasMovieIfNeeded];

    [_inspectorSectionLabel release];
    [_readinessPresenter release];
    [_inspectorGroupBox release];
    [_tableEmptyStateLabel release];
    [_canonicalValidationFindings release];
    [_chapterSnapshot release];
    [_quadrantView endCornerPress];
    _quadrantView.delegate = nil;
    [_quadrantView resetMovieFrame];
    [_quadrantCapture release];
    [_capturedImagesByRow release];

    [super dealloc];
}

@end
