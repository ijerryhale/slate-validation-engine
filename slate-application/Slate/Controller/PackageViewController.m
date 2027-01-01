//
//  PackageViewController.m
//  Slate
//
//  Created by Jerry Hale on 3/20/26
//  Copyright (c) 2026 Jerry Hale. All rights reserved.


#import "Runtime/SlatePackageSnapshotContract.h"
#import "Runtime/SlateReviewSnapshotContract.h"
#import "Validation/SMValidationCanonicalDictionaryKeys.h"
#import "Validation/SMValidationFindingCodes.h"
#import "UtilInspectorRailContract.h"
#import "UtilLayoutMetrics.h"
#import "UtilReadinessRailPresenter.h"

#import "PackageViewController.h"
#import <QuartzCore/QuartzCore.h>
#include <math.h>

#pragma mark - Local Helpers

// Thin adapter: package dictionaries come in, fixed rails go out.
static BOOL SMPackStringHasContent(NSString *value)
{
    if (![value isKindOfClass:[NSString class]]) {
        return NO;
    }

    return [[value stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] length] > 0;
}

static NSDictionary *SMPackageDictionaryValue(id value)
{
    return [value isKindOfClass:[NSDictionary class]] ? value : [NSDictionary dictionary];
}

static NSString *SlatePackageSnapshotStringForKey(NSDictionary *dictionary, NSString *key)
{
    id value = [dictionary objectForKey:key];
    return [value isKindOfClass:[NSString class]] ? value : @"";
}

static BOOL SMPackageCodeContainsToken(NSString *code, NSString *token)
{
    return (SMPackStringHasContent(code)
            && SMPackStringHasContent(token)
            && [code rangeOfString:token].location != NSNotFound);
}

static NSString *SMPackageReadinessJumpTargetForFinding(NSDictionary *finding)
{
    NSString *scope = [[finding objectForKey:SMValidationFindingKeyScope] lowercaseString];
    if ([scope hasPrefix:SMValidationScopePlatformRowPrefix]) {
        return SlatePackageSnapshotTargetPlatforms;
    }
    if ([scope hasPrefix:SMValidationScopeLocaleRowPrefix]) {
        return SlatePackageSnapshotTargetLocales;
    }
    if ([scope hasPrefix:SMValidationScopeChapterRowPrefix]) {
        return SlatePackageSnapshotTargetChapters;
    }
    if ([scope hasPrefix:SMValidationScopeGenreRowPrefix]) {
        return SlatePackageSnapshotTargetGenres;
    }

    NSString *code = [[finding objectForKey:SMValidationFindingKeyCode] lowercaseString];
    if (SMPackageCodeContainsToken(code, @"short_synopsis")) {
        return SlatePackageSnapshotTargetSynopsisShort;
    }
    if (SMPackageCodeContainsToken(code, @"long_synopsis")) {
        return SlatePackageSnapshotTargetSynopsisLong;
    }
    if (SMPackageCodeContainsToken(code, @"poster_art_territory")) {
        return SlatePackageSnapshotTargetLocales;
    }
    if (SMPackageCodeContainsToken(code, @"poster_art")) {
        return SlatePackageSnapshotTargetPoster;
    }
    if ([code isEqualToString:@"metadata.declared_vendor_id_is_missing"]) {
        return SlatePackageSnapshotTargetVendor;
    }
    if (SMPackageCodeContainsToken(code, @"media_type")) {
        return SlatePackageSnapshotTargetMediaType;
    }
    if (SMPackageCodeContainsToken(code, @"theatrical_release_date")) {
        return SlatePackageSnapshotTargetReleaseDate;
    }
    if (SMPackageCodeContainsToken(code, @"rating_system")) {
        return SlatePackageSnapshotTargetRatingSystem;
    }
    if (SMPackageCodeContainsToken(code, @"rating")) {
        return SlatePackageSnapshotTargetRating;
    }
    if (SMPackageCodeContainsToken(code, @"chapter")) {
        return SlatePackageSnapshotTargetChapters;
    }
    if (SMPackageCodeContainsToken(code, @"genre")) {
        return SlatePackageSnapshotTargetGenres;
    }
    if (SMPackageCodeContainsToken(code, @"platform")) {
        return SlatePackageSnapshotTargetPlatforms;
    }
    if (SMPackageCodeContainsToken(code, @"cast")) {
        return SlatePackageSnapshotTargetCast;
    }
    if (SMPackageCodeContainsToken(code, @"crew")) {
        return SlatePackageSnapshotTargetCrew;
    }
    if ([code isEqualToString:@"metadata.primary_locale_name_is_missing"]) {
        return SlatePackageSnapshotTargetName;
    }
    if ([code isEqualToString:@"metadata.declared_package_type_is_missing"]) {
        return SlatePackageSnapshotTargetType;
    }
    if ([code isEqualToString:@"package.declared_locales_are_missing"] ||
        [code isEqualToString:@"metadata.primary_locale_is_missing"]) {
        return SlatePackageSnapshotTargetLocales;
    }

    return nil;
}

#pragma mark - Read-Only Focus

static void SMPackageSetFocusOutline(NSView *view, BOOL focused, NSColor *restingBorder)
{
    CALayer *layer = [view layer];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    NSColor *color = focused ? [NSColor keyboardFocusIndicatorColor] : restingBorder;
    layer.borderColor = color != nil ? [color CGColor] : NULL;
    layer.borderWidth = focused ? 2.0 : (restingBorder != nil ? 1.0 : 0.0);
    [CATransaction commit];
}

@interface SMPackageReadOnlyField : NSTextField
@end

@implementation SMPackageReadOnlyField

- (BOOL)acceptsFirstResponder
{
    return [self isEnabled] && [self isSelectable];
}

- (BOOL)becomeFirstResponder
{
    BOOL accepted = [super becomeFirstResponder];
    if (accepted) {
        SMPackageSetFocusOutline(self, YES, nil);
    }
    return accepted;
}

- (void)textDidEndEditing:(NSNotification *)notification
{
    [super textDidEndEditing:notification];
    SMPackageSetFocusOutline(self, NO, nil);
}

@end

@interface SMPackageReadOnlyTextView : NSTextView
@end

@implementation SMPackageReadOnlyTextView

- (BOOL)becomeFirstResponder
{
    BOOL accepted = [super becomeFirstResponder];
    if (accepted) {
        SMPackageSetFocusOutline([self enclosingScrollView], YES, nil);
    }
    return accepted;
}

- (BOOL)resignFirstResponder
{
    BOOL accepted = [super resignFirstResponder];
    if (accepted) {
        SMPackageSetFocusOutline([self enclosingScrollView], NO, nil);
    }
    return accepted;
}

@end

@interface SMPackagePosterArtView : NSImageView
@end

@implementation SMPackagePosterArtView
{
    NSUInteger _posterWindowCount;
}

- (BOOL)acceptsFirstResponder
{
    return [self isEnabled];
}

- (BOOL)becomeFirstResponder
{
    SMPackageSetFocusOutline(self, YES, [NSColor separatorColor]);
    return YES;
}

- (BOOL)resignFirstResponder
{
    SMPackageSetFocusOutline(self, NO, [NSColor separatorColor]);
    return YES;
}

- (void)showPosterWindow
{
    NSImage *image = self.image;
    NSImageRep *representation = image.representations.firstObject;
    if (representation == nil) {
        return;
    }

    NSRect screenFrame = NSScreen.mainScreen.frame;
    NSSize imageSize = NSMakeSize(representation.pixelsWide, representation.pixelsHigh);
    NSSize windowSize = NSMakeSize(imageSize.width, MIN(imageSize.height, NSHeight(screenFrame)));
    NSRect windowFrame = NSMakeRect((NSWidth(screenFrame) - imageSize.width) * 0.5,
                                    (NSHeight(screenFrame) - imageSize.height) * 0.5,
                                    windowSize.width, windowSize.height);
    NSWindow *posterWindow = [[NSWindow alloc] initWithContentRect:windowFrame
                                                       styleMask:(NSWindowStyleMaskClosable | NSWindowStyleMaskTitled | NSWindowStyleMaskResizable)
                                                         backing:NSBackingStoreBuffered
                                                           defer:NO];
    NSImageView *imageView = [[NSImageView alloc] initWithFrame:NSMakeRect(0.0, 0.0, imageSize.width, imageSize.height)];
    imageView.image = image;
    imageView.imageScaling = NSImageScaleProportionallyUpOrDown;

    NSScrollView *scrollView = [[NSScrollView alloc] initWithFrame:NSMakeRect(0.0, 0.0, windowSize.width, windowSize.height)];
    scrollView.borderType = NSNoBorder;
    scrollView.hasVerticalScroller = YES;
    scrollView.hasHorizontalScroller = YES;
    scrollView.autohidesScrollers = YES;
    scrollView.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    scrollView.documentView = imageView;
    [imageView release];
    [posterWindow.contentView addSubview:scrollView];
    [scrollView release];

    posterWindow.maxSize = NSMakeSize(imageSize.width, imageSize.height + 18.0);
    posterWindow.releasedWhenClosed = YES;
    [posterWindow makeKeyAndOrderFront:nil];
    [NSApp addWindowsItem:posterWindow title:[NSString stringWithFormat:@"Poster Art %lu", (unsigned long)++_posterWindowCount] filename:NO];
}

- (void)mouseDown:(NSEvent *)event
{
    if (event.clickCount >= 2) {
        [self showPosterWindow];
    } else {
        [super mouseDown:event];
    }
}

@end

typedef NS_ENUM(NSInteger, SMPackageRailMode) {
    SMPackageRailModeCompact = 0,
    SMPackageRailModeExpanded = 1,
};

#pragma mark - Layout Constants

static const CGFloat SMPackageWorkspaceExpandedBreakpoint = 900.0;

static const CGFloat SMPackageSynopsisScrollStep = 10.0;
static const CGFloat SMPackageLabelFontSize = 11.5;

static const CGFloat SMPackageScalarLabelX = 10.0;
static const CGFloat SMPackageScalarLabelWidth = 94.0;
static const CGFloat SMPackageScalarLabelHeight = 15.0;
static const CGFloat SMPackageScalarValueX = 104.0;
static const CGFloat SMPackageScalarValueWidth = 161.0;
static const CGFloat SMPackageScalarValueHeight = 17.0;
static const CGFloat SMPackageScalarValueCenterX = SMPackageScalarValueX + (SMPackageScalarValueWidth * 0.5);
static const CGFloat SMPackageTypeLabelY = 305.0;
static const CGFloat SMPackageTypeValueY = 307.0;
static const CGFloat SMPackageNameLabelY = 281.0;
static const CGFloat SMPackageNameValueY = 283.0;
static const CGFloat SMPackageVendorLabelY = 257.0;
static const CGFloat SMPackageVendorValueY = 259.0;
static const CGFloat SMPackageMediaTypeLabelY = 233.0;
static const CGFloat SMPackageMediaTypeValueY = 235.0;
static const CGFloat SMPackageReleaseDateLabelY = 208.0;
static const CGFloat SMPackageReleaseDateValueY = 210.0;
static const CGFloat SMPackageRatingSystemLabelY = 184.0;
static const CGFloat SMPackageRatingSystemValueY = 186.0;
static const CGFloat SMPackageRatingLabelY = 160.0;
static const CGFloat SMPackageRatingValueY = 162.0;
static const CGFloat SMPackagePosterArtLabelWidth = 61.0;
static const CGFloat SMPackagePosterArtViewWidth = 96.0;
static const CGFloat SMPackagePosterArtViewHeight = 96.0;
static const CGFloat SMPackagePosterArtLabelY = 125.0;
static const CGFloat SMPackagePosterArtViewY = 21.0;
static const CGFloat SMPackageAssetStackDownshift = 6.0;
static const CGFloat SMPackageCompactAssetStackLift = 16.0;
static const CGFloat SMPackageCompactScalarSpacingScale = 0.8;
static const CGFloat SMPackagePosterArtLabelGap = 8.0;
static const CGFloat SMPackagePosterArtRatingGap = 4.0;

static const CGFloat SMPackageMiddleRailExtraGap = 4.0;
static const CGFloat SMPackageCompactPinnedContentRailMinimumWidth = 480.0;
static const CGFloat SMPackageContentRailMinimumWidth = 520.0;
static const CGFloat SMPackageMetadataPanelLabelHeight = 16.0;
static const CGFloat SMPackageMetadataPanelLabelGap = 4.0;
static const CGFloat SMPackageMetadataMinimumScrollHeight = 4.0;
static const CGFloat SMPackageMetadataMatrixVerticalInset = 5.0;
static const CGFloat SMPackageMetadataMinimumWidth = 220.0;
static const CGFloat SMPackageMetadataSingleColumnThreshold = 170.0;
static const CGFloat SMPackageMetadataColumnMinimumWidth = 160.0;
static const CGFloat SMPackageSynopsisMinimumWidth = 150.0;
static const CGFloat SMPackageMetadataGroupHeaderInsetX = 10.0;
static const CGFloat SMPackageMetadataGroupHeaderTopInset = 6.0;

static NSString * const SMPackageSectionTitleMetadata = @"Metadata";
static NSString * const SMPackageReadinessStatusNoPackageLoaded = @"No package loaded";
static NSString * const SMPackageReadinessStatusNoFindings = @"No package/metadata findings";
static NSString * const SMPackageReadinessEmptyMessageNoFindings = @"No package/metadata readiness findings.";
static NSString * const SMPackageReadinessPassedStatus = @"Package readiness checks passed";
static NSString * const SMPackageReadinessPassedMessage = @"No package or metadata readiness findings.";
static NSString * const SMPackageReadinessFindingsToolTipTitle = @"Readiness findings (package + metadata)";

static SMPackageRailMode SMPackageRailModeForWidth(CGFloat workspaceWidth)
{
    if (workspaceWidth >= SMPackageWorkspaceExpandedBreakpoint) {
        return SMPackageRailModeExpanded;
    }
    return SMPackageRailModeCompact;
}

static NSString * const SMPackageInspectorRailPinnedDefaultsKey = @"SMPackageInspectorRailPinned";
static NSString * const SMPackageMetadataPanelKeyTarget = @"target";
static NSString * const SMPackageMetadataPanelKeySnapshot = @"snapshot";
static NSString * const SMPackageMetadataPanelKeyTextView = @"textView";
static NSString * const SMPackageMetadataPanelKeyScrollView = @"scrollView";
static NSString * const SMPackageMetadataPanelKeyLabel = @"label";
static NSString * const SMPackageMetadataPanelKeyLabelText = @"labelText";
static NSString * const SMPackageSynopsisPanelKeyLabel = @"label";
static NSString * const SMPackageSynopsisPanelKeyLabelFrame = @"labelFrame";
static NSString * const SMPackageSynopsisPanelKeyScrollFrame = @"scrollFrame";

static CGFloat SMPackageResponsiveOuterMargin(void) { return 16.0; }
static CGFloat SMPackageResponsiveColumnGap(void) { return 10.0; }
static CGFloat SMPackageSynopsisStackXOffset(void) { return -10.0; }
static CGFloat SMPackageMetadataMatrixXOffset(void) { return -3.0; }
static NSRect SMPackageDefaultRootFrame(void) { return NSMakeRect(0.0, 0.0, 1280.0, 360.0); }

#pragma mark - Panel Specs

static NSArray *SMPackageSynopsisPanelSpecs(void)
{
    static NSArray *specs = nil;
    if (specs == nil) {
        specs = [[NSArray alloc] initWithObjects:
                 [NSDictionary dictionaryWithObjectsAndKeys:
                  SlatePackageSnapshotTargetSynopsisShort, SMPackageMetadataPanelKeyTarget,
                  @"shortSynopsisScroll", SMPackageMetadataPanelKeySnapshot,
                  @"Short Synopsis:", SMPackageSynopsisPanelKeyLabel,
                  NSStringFromRect(NSMakeRect(268.0, 308.0, 120.0, 15.0)), SMPackageSynopsisPanelKeyLabelFrame,
                  NSStringFromRect(NSMakeRect(270.0, 173.0, 153.0, 130.0)), SMPackageSynopsisPanelKeyScrollFrame,
                  nil],
                 [NSDictionary dictionaryWithObjectsAndKeys:
                  SlatePackageSnapshotTargetSynopsisLong, SMPackageMetadataPanelKeyTarget,
                  @"longSynopsisScroll", SMPackageMetadataPanelKeySnapshot,
                  @"Long Synopsis:", SMPackageSynopsisPanelKeyLabel,
                  NSStringFromRect(NSMakeRect(268.0, 155.0, 120.0, 15.0)), SMPackageSynopsisPanelKeyLabelFrame,
                  NSStringFromRect(NSMakeRect(270.0, 17.0, 151.0, 130.0)), SMPackageSynopsisPanelKeyScrollFrame,
                  nil],
                 nil];
    }
    return specs;
}

static NSArray *SMPackageMetadataPanelSpecs(void)
{
    static NSArray *specs = nil;
    if (specs == nil) {
        specs = [[NSArray alloc] initWithObjects:
                 [NSDictionary dictionaryWithObjectsAndKeys:SlatePackageSnapshotTargetLocales, SMPackageMetadataPanelKeyTarget, @"localeScroll", SMPackageMetadataPanelKeySnapshot, @"Locale", SMPackageMetadataPanelKeyLabelText, nil],
                 [NSDictionary dictionaryWithObjectsAndKeys:SlatePackageSnapshotTargetChapters, SMPackageMetadataPanelKeyTarget, @"chapterScroll", SMPackageMetadataPanelKeySnapshot, @"Chapter", SMPackageMetadataPanelKeyLabelText, nil],
                 [NSDictionary dictionaryWithObjectsAndKeys:SlatePackageSnapshotTargetPlatforms, SMPackageMetadataPanelKeyTarget, @"platformScroll", SMPackageMetadataPanelKeySnapshot, @"Platform", SMPackageMetadataPanelKeyLabelText, nil],
                 [NSDictionary dictionaryWithObjectsAndKeys:SlatePackageSnapshotTargetGenres, SMPackageMetadataPanelKeyTarget, @"genreScroll", SMPackageMetadataPanelKeySnapshot, @"Genre", SMPackageMetadataPanelKeyLabelText, nil],
                 [NSDictionary dictionaryWithObjectsAndKeys:SlatePackageSnapshotTargetCast, SMPackageMetadataPanelKeyTarget, @"castScroll", SMPackageMetadataPanelKeySnapshot, @"Cast", SMPackageMetadataPanelKeyLabelText, nil],
                 [NSDictionary dictionaryWithObjectsAndKeys:SlatePackageSnapshotTargetCrew, SMPackageMetadataPanelKeyTarget, @"crewScroll", SMPackageMetadataPanelKeySnapshot, @"Crew", SMPackageMetadataPanelKeyLabelText, nil],
                 nil];
    }
    return specs;
}

static NSDictionary *SMPackageSynopsisSpecForTarget(NSString *target)
{
    if (![target isKindOfClass:[NSString class]]) {
        return nil;
    }

    for (NSDictionary *spec in SMPackageSynopsisPanelSpecs()) {
        NSString *specTarget = [spec objectForKey:SMPackageMetadataPanelKeyTarget];
        if ([specTarget isEqualToString:target]) {
            return spec;
        }
    }

    return nil;
}

#pragma mark - Snapshot Helpers

static NSDictionary *SMPackageScrollSnapshotForScrollView(NSScrollView *scrollView)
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

static void SMPackageRestoreScrollSnapshotForScrollView(NSScrollView *scrollView, NSDictionary *snapshot)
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
    NSView *documentView = [scrollView documentView];
    NSRect clipBounds = [clipView bounds];
    NSRect documentBounds = (documentView != nil) ? [documentView bounds] : NSZeroRect;
    CGFloat maxX = MAX(0.0, NSWidth(documentBounds) - NSWidth(clipBounds));
    CGFloat maxY = MAX(0.0, NSHeight(documentBounds) - NSHeight(clipBounds));
    NSPoint origin = NSMakePoint(MIN(MAX([xValue doubleValue], 0.0), maxX),
                                 MIN(MAX([yValue doubleValue], 0.0), maxY));

    [clipView scrollToPoint:origin];
    [scrollView reflectScrolledClipView:clipView];
}

static NSDictionary *SMPackageProbeRect(NSRect rect)
{
    return [NSDictionary dictionaryWithObjectsAndKeys:
            [NSNumber numberWithDouble:rect.origin.x], @"x",
            [NSNumber numberWithDouble:rect.origin.y], @"y",
            [NSNumber numberWithDouble:rect.size.width], @"w",
            [NSNumber numberWithDouble:rect.size.height], @"h",
            nil];
}

static NSString *SMPackageProbeRailModeCode(CGFloat workspaceWidth)
{
    switch (SMPackageRailModeForWidth(workspaceWidth))
    {
        case SMPackageRailModeExpanded:
            return @"1";
        case SMPackageRailModeCompact:
        default:
            return @"0";
    }
}

static NSString *SMPackageProbeRailModeName(CGFloat workspaceWidth)
{
    return (SMPackageRailModeForWidth(workspaceWidth) == SMPackageRailModeExpanded) ? @"expanded" : @"compact";
}

#pragma mark - Private Interface

@interface PackageViewController () <SMInspectorRailModeAdapter>
{
    SMPackagePosterArtView *_posterArtView;
}

- (void)initializePackageControllerDataIfNeeded;
- (NSTextField *)newPackageScalarLabelWithTitle:(NSString *)title frame:(NSRect)frame;
- (NSTextField *)newPackageScalarValueFieldWithFrame:(NSRect)frame;
- (SMPackagePosterArtView *)newPackagePosterArtViewWithFrame:(NSRect)frame;
- (NSTextField *)packageStaticLabelWithExactTitle:(NSString *)title;
- (void)layoutPosterArtAboveBottomY:(CGFloat)bottomY;
- (void)positionPackageScalarLabelWithTitle:(NSString *)title baselineY:(CGFloat)baselineY verticalOffset:(CGFloat)verticalOffset;
- (void)positionPackageScalarValueField:(NSTextField *)field baselineY:(CGFloat)baselineY verticalOffset:(CGFloat)verticalOffset;
- (void)applyAssetStackHorizontalOffset:(CGFloat)horizontalOffset;
- (void)applyAssetStackVerticalOffset:(CGFloat)verticalOffset rowSpacingScale:(CGFloat)rowSpacingScale;
@end

@implementation PackageViewController

#pragma mark - Lifecycle and Root View

- (id)init
{
    self = [super initWithNibName:nil bundle:nil];
    if (self) {
        [self initializePackageControllerDataIfNeeded];
    }
    return self;
}

- (void)loadView
{
    NSView *rootView = [[[NSView alloc] initWithFrame:SMPackageDefaultRootFrame()] autorelease];
    [rootView setHidden:YES];
    [rootView setWantsLayer:YES];
    [rootView setFocusRingType:NSFocusRingTypeNone];
    [rootView setAutoresizingMask:(NSViewWidthSizable | NSViewMinYMargin)];

    [rootView addSubview:[self newPackageScalarLabelWithTitle:@"Type:"
        frame:NSMakeRect(SMPackageScalarLabelX, SMPackageTypeLabelY, SMPackageScalarLabelWidth, SMPackageScalarLabelHeight)]];
    _typeField = [self newPackageScalarValueFieldWithFrame:NSMakeRect(SMPackageScalarValueX, SMPackageTypeValueY, SMPackageScalarValueWidth, SMPackageScalarValueHeight)];
    [rootView addSubview:_typeField];

    [rootView addSubview:[self newPackageScalarLabelWithTitle:@"Name:"
                                                        frame:NSMakeRect(SMPackageScalarLabelX, SMPackageNameLabelY, SMPackageScalarLabelWidth, SMPackageScalarLabelHeight)]];
    _name = [self newPackageScalarValueFieldWithFrame:NSMakeRect(SMPackageScalarValueX, SMPackageNameValueY, SMPackageScalarValueWidth, SMPackageScalarValueHeight)];
    [rootView addSubview:_name];

    [rootView addSubview:[self newPackageScalarLabelWithTitle:@"Vendor ID:"
                                                        frame:NSMakeRect(SMPackageScalarLabelX, SMPackageVendorLabelY, SMPackageScalarLabelWidth, SMPackageScalarLabelHeight)]];
    _vendorid = [self newPackageScalarValueFieldWithFrame:NSMakeRect(SMPackageScalarValueX, SMPackageVendorValueY, SMPackageScalarValueWidth, SMPackageScalarValueHeight)];
    [rootView addSubview:_vendorid];

    [rootView addSubview:[self newPackageScalarLabelWithTitle:@"Media Type:"
                                                        frame:NSMakeRect(SMPackageScalarLabelX, SMPackageMediaTypeLabelY, SMPackageScalarLabelWidth, SMPackageScalarLabelHeight)]];
    _mediaType = [self newPackageScalarValueFieldWithFrame:NSMakeRect(SMPackageScalarValueX, SMPackageMediaTypeValueY, SMPackageScalarValueWidth, SMPackageScalarValueHeight)];
    [rootView addSubview:_mediaType];

    [rootView addSubview:[self newPackageScalarLabelWithTitle:@"Release Date:"
                                                        frame:NSMakeRect(SMPackageScalarLabelX, SMPackageReleaseDateLabelY, SMPackageScalarLabelWidth, SMPackageScalarLabelHeight)]];
    _releaseDate = [self newPackageScalarValueFieldWithFrame:NSMakeRect(SMPackageScalarValueX, SMPackageReleaseDateValueY, SMPackageScalarValueWidth, SMPackageScalarValueHeight)];
    [rootView addSubview:_releaseDate];

    [rootView addSubview:[self newPackageScalarLabelWithTitle:@"Rating System:"
                                                        frame:NSMakeRect(SMPackageScalarLabelX, SMPackageRatingSystemLabelY, SMPackageScalarLabelWidth, SMPackageScalarLabelHeight)]];
    _ratingSystem = [self newPackageScalarValueFieldWithFrame:NSMakeRect(SMPackageScalarValueX, SMPackageRatingSystemValueY, SMPackageScalarValueWidth, SMPackageScalarValueHeight)];
    [rootView addSubview:_ratingSystem];

    [rootView addSubview:[self newPackageScalarLabelWithTitle:@"Rating:"
                                                        frame:NSMakeRect(SMPackageScalarLabelX, SMPackageRatingLabelY, SMPackageScalarLabelWidth, SMPackageScalarLabelHeight)]];
    _rating = [self newPackageScalarValueFieldWithFrame:NSMakeRect(SMPackageScalarValueX, SMPackageRatingValueY, SMPackageScalarValueWidth, SMPackageScalarValueHeight)];
    [rootView addSubview:_rating];

    [rootView addSubview:[self newPackageScalarLabelWithTitle:@"Poster Art:"
                                                        frame:NSMakeRect(floor(SMPackageScalarValueCenterX - (SMPackagePosterArtLabelWidth * 0.5)),
                                                                         SMPackagePosterArtLabelY,
                                                                         SMPackagePosterArtLabelWidth,
                                                                         SMPackageScalarLabelHeight)]];
    _posterArtView = [self newPackagePosterArtViewWithFrame:NSMakeRect(floor(SMPackageScalarValueCenterX - (SMPackagePosterArtViewWidth * 0.5)),
                                                                       SMPackagePosterArtViewY,
                                                                       SMPackagePosterArtViewWidth,
                                                                       SMPackagePosterArtViewHeight)];
    [rootView addSubview:_posterArtView];
    [self setView:rootView];

    [self initializePackageControllerDataIfNeeded];
    [self ensureCodeOwnedSynopsisViews];
    [self ensureCodeOwnedMetadataCollectionViews];
    [self updateReadinessPanelPresentation];
    [self applyWorkspaceLayoutForWidth:NSWidth([[self view] bounds])];
}

- (void)initializePackageControllerDataIfNeeded
{
    if (_didInitializePackageControllerData) {
        return;
    }

    _hasPackageContext = NO;
    _didInitializePackageControllerData = YES;
}

#pragma mark - Asset Stack

- (NSTextField *)newPackageScalarLabelWithTitle:(NSString *)title frame:(NSRect)frame
{
    NSTextField *label = [[[NSTextField alloc] initWithFrame:frame] autorelease];
    [label setEditable:NO];
    [label setBordered:NO];
    [label setDrawsBackground:NO];
    [label setSelectable:NO];
    [label setBezeled:NO];
    [label setFocusRingType:NSFocusRingTypeNone];
    [label setAlignment:NSTextAlignmentRight];
    [label setFont:[NSFont boldSystemFontOfSize:SMPackageLabelFontSize]];
    [label setTextColor:[NSColor controlTextColor]];
    [label setEnabled:NO];
    [label setLineBreakMode:NSLineBreakByClipping];
    [label setStringValue:(title ?: @"")];
    [label setTranslatesAutoresizingMaskIntoConstraints:YES];
    [label setAutoresizingMask:NSViewNotSizable];
    return label;
}

- (NSTextField *)newPackageScalarValueFieldWithFrame:(NSRect)frame
{
    NSTextField *field = [[[SMPackageReadOnlyField alloc] initWithFrame:frame] autorelease];
    [field setEditable:NO];
    [field setSelectable:YES];
    [field setBezeled:YES];
    [field setDrawsBackground:YES];
    [field setAlignment:NSTextAlignmentLeft];
    [field setWantsLayer:YES];
    [field setFocusRingType:NSFocusRingTypeNone]; // The outline covers the entire field, including its editor.
    [field setFont:[NSFont systemFontOfSize:12.5]];
    [field setTextColor:[NSColor controlTextColor]];
    [field setBackgroundColor:[NSColor textBackgroundColor]];
    [field setTranslatesAutoresizingMaskIntoConstraints:YES];
    [field setAutoresizingMask:NSViewNotSizable];
    return field;
}

- (SMPackagePosterArtView *)newPackagePosterArtViewWithFrame:(NSRect)frame
{
    SMPackagePosterArtView *posterView = [[[SMPackagePosterArtView alloc] initWithFrame:frame] autorelease];
    [posterView setImageScaling:NSImageScaleProportionallyDown];
    [posterView setImageAlignment:NSImageAlignLeft];
    [posterView setEditable:NO];
    [posterView setTranslatesAutoresizingMaskIntoConstraints:YES];
    [posterView setAutoresizingMask:NSViewNotSizable];
    [posterView setWantsLayer:YES];
    [posterView setFocusRingType:NSFocusRingTypeNone];
    SMPackageSetFocusOutline(posterView, NO, [NSColor separatorColor]);
    return posterView;
}

#pragma mark - Validation

- (void)applyCanonicalValidationFindings:(NSArray *)findings
{
    NSArray *canonicalFindings = SlateInspectorRailCanonicalFindingsArray(findings);
    [_canonicalValidationFindings release];
    _canonicalValidationFindings = [canonicalFindings copy];

    NSString *toolTip = SlateInspectorRailFindingsSummaryToolTip(_canonicalValidationFindings,
                                                                   SMPackageReadinessFindingsToolTipTitle);
    [_typeField setToolTip:toolTip];
    [_name setToolTip:toolTip];
    [_vendorid setToolTip:toolTip];
    [_mediaType setToolTip:toolTip];
    [_releaseDate setToolTip:toolTip];
    [_rating setToolTip:toolTip];
    [_ratingSystem setToolTip:toolTip];
    NSString *copyHintToolTip = SlateInspectorRailCopyHintTooltip(toolTip);
    for (NSDictionary *panel in [self synopsisPanels]) {
        NSTextView *textView = [panel objectForKey:SMPackageMetadataPanelKeyTextView];
        if ([textView isKindOfClass:[NSTextView class]]) {
            [textView setToolTip:copyHintToolTip];
        }
    }
    for (NSDictionary *panel in [self metadataCollectionPanels]) {
        NSTextView *textView = [panel objectForKey:SMPackageMetadataPanelKeyTextView];
        if ([textView isKindOfClass:[NSTextView class]]) {
            [textView setToolTip:copyHintToolTip];
        }
    }
    [_posterArtView setToolTip:toolTip];
    [self updateReadinessPanelPresentation];
}

- (NSArray *)canonicalValidationFindings
{
    return (_canonicalValidationFindings ?: [NSArray array]);
}

#pragma mark - Asset Stack Alignment

- (NSTextField *)packageStaticLabelWithExactTitle:(NSString *)title
{
    if (![title isKindOfClass:[NSString class]] || [title length] == 0 || [self view] == nil) {
        return nil;
    }

    for (NSView *subview in [[self view] subviews]) {
        if (![subview isKindOfClass:[NSTextField class]]) {
            continue;
        }
        NSTextField *label = (NSTextField *)subview;
        BOOL looksLikeStaticLabel = (![label isEditable]
                                     && ![label isBordered]
                                     && ![label drawsBackground]);
        if (!looksLikeStaticLabel) {
            continue;
        }
        if ([[label stringValue] isEqualToString:title]) {
            return label;
        }
    }

    return nil;
}

- (void)layoutPosterArtAboveBottomY:(CGFloat)bottomY
{
    NSTextField *posterArtLabel = [self packageStaticLabelWithExactTitle:@"Poster Art:"];
    NSRect labelFrame = [posterArtLabel frame];
    CGFloat availableHeight = NSMinY([_rating frame]) - SMPackagePosterArtRatingGap - NSHeight(labelFrame)
        - SMPackagePosterArtLabelGap - bottomY;
    CGFloat side = MIN(SMPackagePosterArtViewHeight, MAX(1.0, floor(availableHeight)));
    CGFloat centerX = NSMidX([_rating frame]);
    [_posterArtView setFrame:NSMakeRect(centerX - side * 0.5, bottomY, side, side)];
    labelFrame.origin.x = centerX - NSWidth(labelFrame) * 0.5;
    labelFrame.origin.y = bottomY + side + SMPackagePosterArtLabelGap;
    [posterArtLabel setFrame:labelFrame];
}

- (void)positionPackageScalarLabelWithTitle:(NSString *)title baselineY:(CGFloat)baselineY verticalOffset:(CGFloat)verticalOffset
{
    NSTextField *label = [self packageStaticLabelWithExactTitle:title];
    if (label == nil) {
        return;
    }

    NSRect frame = [label frame];
    frame.origin.y = floor(baselineY + verticalOffset);
    [label setFrame:frame];
}

- (void)positionPackageScalarValueField:(NSTextField *)field baselineY:(CGFloat)baselineY verticalOffset:(CGFloat)verticalOffset
{
    if (field == nil) {
        return;
    }

    NSRect frame = [field frame];
    frame.origin.y = floor(baselineY + verticalOffset);
    [field setFrame:frame];
}

- (void)positionPackageScalarLabelWithTitle:(NSString *)title baselineX:(CGFloat)baselineX horizontalOffset:(CGFloat)horizontalOffset
{
    NSTextField *label = [self packageStaticLabelWithExactTitle:title];
    if (label == nil) {
        return;
    }

    NSRect frame = [label frame];
    frame.origin.x = floor(baselineX + horizontalOffset);
    [label setFrame:frame];
}

- (void)positionPackageScalarValueField:(NSTextField *)field baselineX:(CGFloat)baselineX horizontalOffset:(CGFloat)horizontalOffset
{
    if (field == nil) {
        return;
    }

    NSRect frame = [field frame];
    frame.origin.x = floor(baselineX + horizontalOffset);
    [field setFrame:frame];
}

- (void)applyAssetStackHorizontalOffset:(CGFloat)horizontalOffset
{
    [self positionPackageScalarLabelWithTitle:@"Type:" baselineX:SMPackageScalarLabelX horizontalOffset:horizontalOffset];
    [self positionPackageScalarValueField:_typeField baselineX:SMPackageScalarValueX horizontalOffset:horizontalOffset];

    [self positionPackageScalarLabelWithTitle:@"Name:" baselineX:SMPackageScalarLabelX horizontalOffset:horizontalOffset];
    [self positionPackageScalarValueField:_name baselineX:SMPackageScalarValueX horizontalOffset:horizontalOffset];

    [self positionPackageScalarLabelWithTitle:@"Vendor ID:" baselineX:SMPackageScalarLabelX horizontalOffset:horizontalOffset];
    [self positionPackageScalarValueField:_vendorid baselineX:SMPackageScalarValueX horizontalOffset:horizontalOffset];

    [self positionPackageScalarLabelWithTitle:@"Media Type:" baselineX:SMPackageScalarLabelX horizontalOffset:horizontalOffset];
    [self positionPackageScalarValueField:_mediaType baselineX:SMPackageScalarValueX horizontalOffset:horizontalOffset];

    [self positionPackageScalarLabelWithTitle:@"Release Date:" baselineX:SMPackageScalarLabelX horizontalOffset:horizontalOffset];
    [self positionPackageScalarValueField:_releaseDate baselineX:SMPackageScalarValueX horizontalOffset:horizontalOffset];

    [self positionPackageScalarLabelWithTitle:@"Rating System:" baselineX:SMPackageScalarLabelX horizontalOffset:horizontalOffset];
    [self positionPackageScalarValueField:_ratingSystem baselineX:SMPackageScalarValueX horizontalOffset:horizontalOffset];

    [self positionPackageScalarLabelWithTitle:@"Rating:" baselineX:SMPackageScalarLabelX horizontalOffset:horizontalOffset];
    [self positionPackageScalarValueField:_rating baselineX:SMPackageScalarValueX horizontalOffset:horizontalOffset];
}

- (void)applyAssetStackVerticalOffset:(CGFloat)verticalOffset rowSpacingScale:(CGFloat)rowSpacingScale
{
    const struct {
        NSString *title;
        NSTextField *field;
        CGFloat labelY;
        CGFloat fieldY;
    } rows[] = {
        { @"Type:", _typeField, SMPackageTypeLabelY, SMPackageTypeValueY },
        { @"Name:", _name, SMPackageNameLabelY, SMPackageNameValueY },
        { @"Vendor ID:", _vendorid, SMPackageVendorLabelY, SMPackageVendorValueY },
        { @"Media Type:", _mediaType, SMPackageMediaTypeLabelY, SMPackageMediaTypeValueY },
        { @"Release Date:", _releaseDate, SMPackageReleaseDateLabelY, SMPackageReleaseDateValueY },
        { @"Rating System:", _ratingSystem, SMPackageRatingSystemLabelY, SMPackageRatingSystemValueY },
        { @"Rating:", _rating, SMPackageRatingLabelY, SMPackageRatingValueY }
    };
    for (NSUInteger index = 0; index < sizeof(rows) / sizeof(rows[0]); index++) {
        CGFloat rowOffset = verticalOffset + (SMPackageTypeValueY - rows[index].fieldY) * (1.0 - rowSpacingScale);
        [self positionPackageScalarLabelWithTitle:rows[index].title baselineY:rows[index].labelY verticalOffset:rowOffset];
        [self positionPackageScalarValueField:rows[index].field baselineY:rows[index].fieldY verticalOffset:rowOffset];
    }
}

#pragma mark - Synopsis Rail

- (NSArray *)synopsisPanels
{
    return (_synopsisPanels ?: [NSArray array]);
}

- (NSDictionary *)synopsisPanelForTarget:(NSString *)target
{
    if (!SMPackStringHasContent(target)) {
        return nil;
    }

    for (NSDictionary *panel in [self synopsisPanels]) {
        NSString *panelTarget = [panel objectForKey:SMPackageMetadataPanelKeyTarget];
        if ([panelTarget isEqualToString:target]) {
            return panel;
        }
    }

    return nil;
}

- (NSTextView *)synopsisTextViewForTarget:(NSString *)target
{
    NSDictionary *panel = [self synopsisPanelForTarget:target];
    NSTextView *textView = [panel objectForKey:SMPackageMetadataPanelKeyTextView];
    return [textView isKindOfClass:[NSTextView class]] ? textView : nil;
}

- (NSScrollView *)synopsisScrollViewForTarget:(NSString *)target
{
    NSDictionary *panel = [self synopsisPanelForTarget:target];
    NSScrollView *scrollView = [panel objectForKey:SMPackageMetadataPanelKeyScrollView];
    return [scrollView isKindOfClass:[NSScrollView class]] ? scrollView : nil;
}

- (NSTextField *)synopsisLabelForTarget:(NSString *)target
{
    NSDictionary *panel = [self synopsisPanelForTarget:target];
    NSTextField *label = [panel objectForKey:SMPackageSynopsisPanelKeyLabel];
    return [label isKindOfClass:[NSTextField class]] ? label : nil;
}

- (void)removeSynopsisPanelsFromHierarchy
{
    for (NSDictionary *panel in [self synopsisPanels]) {
        NSTextField *label = [panel objectForKey:SMPackageSynopsisPanelKeyLabel];
        if ([label isKindOfClass:[NSTextField class]]) {
            [label removeFromSuperview];
        }

        NSScrollView *scrollView = [panel objectForKey:SMPackageMetadataPanelKeyScrollView];
        if (![scrollView isKindOfClass:[NSScrollView class]]) {
            continue;
        }
        [scrollView setDocumentView:nil];
        [scrollView removeFromSuperview];
    }

    [_synopsisPanels release];
    _synopsisPanels = nil;
}

- (NSTextField *)newSynopsisLabelWithTitle:(NSString *)title frame:(NSRect)frame
{
    NSTextField *label = [[[NSTextField alloc] initWithFrame:frame] autorelease];
    [label setEditable:NO];
    [label setBordered:NO];
    [label setDrawsBackground:NO];
    [label setSelectable:NO];
    [label setBezeled:NO];
    [label setFocusRingType:NSFocusRingTypeNone];
    [label setAlignment:NSTextAlignmentLeft];
    [label setFont:[NSFont boldSystemFontOfSize:SMPackageLabelFontSize]];
    [label setTextColor:[NSColor controlTextColor]];
    [label setStringValue:(title ?: @"")];
    [label setTranslatesAutoresizingMaskIntoConstraints:YES];
    [label setAutoresizingMask:NSViewNotSizable];
    return label;
}

- (void)configurePackageTextPanelScrollView:(NSScrollView *)scrollView
{
    if (scrollView == nil) {
        return;
    }

    [scrollView setBorderType:NSLineBorder];
    [scrollView setWantsLayer:YES];
    [scrollView setHorizontalLineScroll:SMPackageSynopsisScrollStep];
    [scrollView setHorizontalPageScroll:SMPackageSynopsisScrollStep];
    [scrollView setVerticalLineScroll:SMPackageSynopsisScrollStep];
    [scrollView setVerticalPageScroll:SMPackageSynopsisScrollStep];
    [scrollView setHasHorizontalScroller:NO];
    [scrollView setHasVerticalScroller:YES];
    [scrollView setTranslatesAutoresizingMaskIntoConstraints:YES];
    [scrollView setAutoresizingMask:NSViewNotSizable];
    [scrollView setDrawsBackground:YES];
    [scrollView setBackgroundColor:[NSColor textBackgroundColor]];
}

- (NSDictionary *)newSynopsisPanelWithSpec:(NSDictionary *)spec
{
    NSString *target = [spec objectForKey:SMPackageMetadataPanelKeyTarget];
    NSString *snapshotKey = [spec objectForKey:SMPackageMetadataPanelKeySnapshot];
    NSString *labelTitle = [spec objectForKey:SMPackageSynopsisPanelKeyLabel];
    NSRect labelFrame = NSRectFromString([spec objectForKey:SMPackageSynopsisPanelKeyLabelFrame]);
    NSRect scrollFrame = NSRectFromString([spec objectForKey:SMPackageSynopsisPanelKeyScrollFrame]);
    if (!SMPackStringHasContent(target) || !SMPackStringHasContent(snapshotKey)) {
        return nil;
    }

    NSTextField *label = [self newSynopsisLabelWithTitle:labelTitle frame:labelFrame];
    [[self view] addSubview:label];

    NSScrollView *scrollView = [[[NSScrollView alloc] initWithFrame:scrollFrame] autorelease];
    [self configurePackageTextPanelScrollView:scrollView];

    NSTextView *textView = [self newMetadataCollectionTextView];
    [scrollView setDocumentView:textView];
    [[self view] addSubview:scrollView];

    return [NSDictionary dictionaryWithObjectsAndKeys:
            target, SMPackageMetadataPanelKeyTarget,
            snapshotKey, SMPackageMetadataPanelKeySnapshot,
            textView, SMPackageMetadataPanelKeyTextView,
            scrollView, SMPackageMetadataPanelKeyScrollView,
            label, SMPackageSynopsisPanelKeyLabel,
            nil];
}

- (void)ensureCodeOwnedSynopsisViews
{
    NSView *containerView = [self view];
    if (containerView == nil) {
        return;
    }

    NSArray *specs = SMPackageSynopsisPanelSpecs();
    NSArray *existingPanels = [self synopsisPanels];
    BOOL alreadyAttached = YES;
    if ([existingPanels count] != [specs count]) {
        alreadyAttached = NO;
    }

    for (NSDictionary *panel in existingPanels) {
        NSTextField *label = [panel objectForKey:SMPackageSynopsisPanelKeyLabel];
        NSTextView *textView = [panel objectForKey:SMPackageMetadataPanelKeyTextView];
        NSScrollView *scrollView = [panel objectForKey:SMPackageMetadataPanelKeyScrollView];
        if (![label isKindOfClass:[NSTextField class]]
            || ![textView isKindOfClass:[NSTextView class]]
            || ![scrollView isKindOfClass:[NSScrollView class]]) {
            alreadyAttached = NO;
            break;
        }

        if ([label superview] != containerView
            || [textView enclosingScrollView] != scrollView
            || [scrollView superview] != containerView) {
            alreadyAttached = NO;
            break;
        }
    }

    if (alreadyAttached) {
        return;
    }

    [self removeSynopsisPanelsFromHierarchy];
    _synopsisPanels = [[NSMutableArray alloc] initWithCapacity:[specs count]];

    for (NSDictionary *spec in specs) {
        NSDictionary *panel = [self newSynopsisPanelWithSpec:spec];
        if (panel != nil) {
            [_synopsisPanels addObject:panel];
        }
    }
}

#pragma mark - Metadata Rail

- (NSArray *)metadataCollectionPanels
{
    return (_metadataCollectionPanels ?: [NSArray array]);
}

- (NSDictionary *)metadataCollectionPanelForTarget:(NSString *)target
{
    if (!SMPackStringHasContent(target)) {
        return nil;
    }

    for (NSDictionary *panel in [self metadataCollectionPanels]) {
        NSString *panelTarget = [panel objectForKey:SMPackageMetadataPanelKeyTarget];
        if ([panelTarget isEqualToString:target]) {
            return panel;
        }
    }

    return nil;
}

- (NSTextView *)metadataTextViewForTarget:(NSString *)target
{
    NSDictionary *panel = [self metadataCollectionPanelForTarget:target];
    NSTextView *textView = [panel objectForKey:SMPackageMetadataPanelKeyTextView];
    return [textView isKindOfClass:[NSTextView class]] ? textView : nil;
}

- (NSArray *)metadataCollectionScrollViews
{
    NSMutableArray *scrollViews = [NSMutableArray array];
    for (NSDictionary *panel in [self metadataCollectionPanels]) {
        NSScrollView *scrollView = [panel objectForKey:SMPackageMetadataPanelKeyScrollView];
        if ([scrollView isKindOfClass:[NSScrollView class]]) {
            [scrollViews addObject:scrollView];
        }
    }

    return scrollViews;
}

- (NSArray *)metadataCollectionLabels
{
    NSMutableArray *labels = [NSMutableArray array];
    for (NSDictionary *panel in [self metadataCollectionPanels]) {
        NSTextField *label = [panel objectForKey:SMPackageMetadataPanelKeyLabel];
        if ([label isKindOfClass:[NSTextField class]]) {
            [labels addObject:label];
        }
    }

    return labels;
}

- (void)removeMetadataCollectionPanelsFromHierarchy
{
    for (NSDictionary *panel in [self metadataCollectionPanels]) {
        NSTextField *label = [panel objectForKey:SMPackageMetadataPanelKeyLabel];
        if ([label isKindOfClass:[NSTextField class]]) {
            [label removeFromSuperview];
        }

        NSScrollView *scrollView = [panel objectForKey:SMPackageMetadataPanelKeyScrollView];
        if (![scrollView isKindOfClass:[NSScrollView class]]) {
            continue;
        }
        [scrollView setDocumentView:nil];
        [scrollView removeFromSuperview];
    }

    [_metadataCollectionPanels release];
    _metadataCollectionPanels = nil;
}

- (NSTextView *)newMetadataCollectionTextView
{
    NSTextView *textView = [[[SMPackageReadOnlyTextView alloc] initWithFrame:NSZeroRect] autorelease];
    [textView setEditable:NO];
    [textView setSelectable:YES];
    [textView setFocusRingType:NSFocusRingTypeNone];
    [textView setImportsGraphics:NO];
    [textView setRichText:NO];
    [textView setVerticallyResizable:YES];
    [textView setHorizontallyResizable:NO];
    [textView setAutoresizingMask:(NSViewWidthSizable | NSViewHeightSizable)];
    [textView setString:@""];
    [textView setDelegate:(id<NSTextViewDelegate>)self];
    [textView setTextColor:[NSColor textColor]];
    [textView setDrawsBackground:YES];
    [textView setBackgroundColor:[NSColor textBackgroundColor]];

    NSTextContainer *textContainer = [textView textContainer];
    if (textContainer != nil) {
        [textContainer setContainerSize:NSMakeSize(CGFLOAT_MAX, CGFLOAT_MAX)];
        [textContainer setWidthTracksTextView:YES];
    }

    [textView setFont:[NSFont systemFontOfSize:12.5]];
    [textView setTextContainerInset:NSMakeSize(6.0, 6.0)];
    return textView;
}

- (NSTextField *)newMetadataCollectionLabelWithTitle:(NSString *)title
{
    NSTextField *label = [[[NSTextField alloc] initWithFrame:NSZeroRect] autorelease];
    [label setEditable:NO];
    [label setBordered:NO];
    [label setDrawsBackground:NO];
    [label setSelectable:NO];
    [label setBezeled:NO];
    [label setFocusRingType:NSFocusRingTypeNone];
    [label setAlignment:NSTextAlignmentLeft];
    [label setFont:[NSFont boldSystemFontOfSize:SMPackageLabelFontSize]];
    [label setTextColor:SlateInspectorRailSectionHeaderColor()];
    [label setStringValue:(SMPackStringHasContent(title) ? title : @"")];
    [label setTranslatesAutoresizingMaskIntoConstraints:YES];
    [label setAutoresizingMask:NSViewNotSizable];
    return label;
}

- (NSDictionary *)newMetadataCollectionPanelWithSpec:(NSDictionary *)spec
{
    NSString *target = [spec objectForKey:SMPackageMetadataPanelKeyTarget];
    NSString *snapshotKey = [spec objectForKey:SMPackageMetadataPanelKeySnapshot];
    NSString *labelTitle = [spec objectForKey:SMPackageMetadataPanelKeyLabelText];
    if (!SMPackStringHasContent(target) || !SMPackStringHasContent(snapshotKey)) {
        return nil;
    }

    NSTextField *label = [self newMetadataCollectionLabelWithTitle:labelTitle];
    [[self view] addSubview:label];

    NSScrollView *scrollView = [[[NSScrollView alloc] initWithFrame:NSZeroRect] autorelease];
    [self configurePackageTextPanelScrollView:scrollView];

    NSTextView *textView = [self newMetadataCollectionTextView];
    [scrollView setDocumentView:textView];
    [[self view] addSubview:scrollView];

    return [NSDictionary dictionaryWithObjectsAndKeys:
            target, SMPackageMetadataPanelKeyTarget,
            snapshotKey, SMPackageMetadataPanelKeySnapshot,
            textView, SMPackageMetadataPanelKeyTextView,
            scrollView, SMPackageMetadataPanelKeyScrollView,
            label, SMPackageMetadataPanelKeyLabel,
            nil];
}

- (void)ensureCodeOwnedMetadataCollectionViews
{
    NSView *containerView = [self view];
    if (containerView == nil) {
        return;
    }

    NSArray *specs = SMPackageMetadataPanelSpecs();
    NSArray *existingPanels = [self metadataCollectionPanels];
    BOOL alreadyAttached = YES;
    if ([existingPanels count] != [specs count]) {
        alreadyAttached = NO;
    }

    for (NSDictionary *panel in existingPanels) {
        NSTextField *label = [panel objectForKey:SMPackageMetadataPanelKeyLabel];
        NSTextView *textView = [panel objectForKey:SMPackageMetadataPanelKeyTextView];
        NSScrollView *scrollView = [panel objectForKey:SMPackageMetadataPanelKeyScrollView];
        if (![label isKindOfClass:[NSTextField class]]
            || ![textView isKindOfClass:[NSTextView class]]
            || ![scrollView isKindOfClass:[NSScrollView class]]) {
            alreadyAttached = NO;
            break;
        }

        if ([label superview] != containerView
            || [textView enclosingScrollView] != scrollView
            || [scrollView superview] != containerView) {
            alreadyAttached = NO;
            break;
        }
    }

    if (alreadyAttached) {
        return;
    }

    [self removeMetadataCollectionPanelsFromHierarchy];
    _metadataCollectionPanels = [[NSMutableArray alloc] initWithCapacity:[specs count]];

    for (NSDictionary *spec in specs) {
        NSDictionary *panel = [self newMetadataCollectionPanelWithSpec:spec];
        if (panel != nil) {
            [_metadataCollectionPanels addObject:panel];
        }
    }
}

#pragma mark - Readiness Rail

- (void)ensurePackageSectionedFlowViews
{
    if (_metadataGroupBox == nil) {
        _metadataGroupBox = [[NSBox alloc] initWithFrame:NSZeroRect];
        [_metadataGroupBox setBoxType:NSBoxCustom];
        [_metadataGroupBox setBorderType:NSLineBorder];
        [_metadataGroupBox setBorderColor:[[NSColor secondaryLabelColor] colorWithAlphaComponent:0.33]];
        [_metadataGroupBox setFillColor:[[NSColor textBackgroundColor] colorWithAlphaComponent:0.35]];
        [_metadataGroupBox setCornerRadius:6.0];
        [_metadataGroupBox setTitlePosition:NSNoTitle];
        [_metadataGroupBox setTranslatesAutoresizingMaskIntoConstraints:YES];
        [_metadataGroupBox setAutoresizingMask:NSViewNotSizable];
        [[self view] addSubview:_metadataGroupBox positioned:NSWindowBelow relativeTo:nil];
    }

    if (_metadataSectionLabel == nil) {
        _metadataSectionLabel = [SlateInspectorRailCreateLabel(SMPackageSectionTitleMetadata,
                                                               [NSFont boldSystemFontOfSize:SMPackageLabelFontSize],
                                                               SlateInspectorRailSectionHeaderColor(),
                                                               NSTextAlignmentLeft,
                                                               NO) retain];
        [[self view] addSubview:_metadataSectionLabel];
    }

    if (_readinessPresenter == nil) {
        _readinessPresenter = [[UtilReadinessRailPresenter alloc] initWithFindingsToolTipTitle:SMPackageReadinessFindingsToolTipTitle
                                                                  pinDefaultsKey:SMPackageInspectorRailPinnedDefaultsKey
                                                                           owner:self];
    }
    [_readinessPresenter ensureViewsInSuperview:[self view]];
    [_readinessPresenter restoreSubviewOrderWithOverlays:@[]];
}

#pragma mark - Jump Targets

- (NSView *)viewForPackageReadinessTarget:(NSString *)target
{
    if (!SMPackStringHasContent(target)) {
        return nil;
    }

    if ([target isEqualToString:SlatePackageSnapshotTargetType]) {
        return _typeField;
    } else if ([target isEqualToString:SlatePackageSnapshotTargetName]) {
        return _name;
    } else if ([target isEqualToString:SlatePackageSnapshotTargetVendor]) {
        return _vendorid;
    } else if ([target isEqualToString:SlatePackageSnapshotTargetMediaType]) {
        return _mediaType;
    } else if ([target isEqualToString:SlatePackageSnapshotTargetReleaseDate]) {
        return _releaseDate;
    } else if ([target isEqualToString:SlatePackageSnapshotTargetRating]) {
        return _rating;
    } else if ([target isEqualToString:SlatePackageSnapshotTargetRatingSystem]) {
        return _ratingSystem;
    } else if ([target isEqualToString:SlatePackageSnapshotTargetSynopsisShort] ||
               [target isEqualToString:SlatePackageSnapshotTargetSynopsisLong]) {
        return [self synopsisTextViewForTarget:target];
    } else if ([target isEqualToString:SlatePackageSnapshotTargetPoster]) {
        return _posterArtView;
    }

    return [self metadataTextViewForTarget:target];
}

- (BOOL)textView:(NSTextView *)textView clickedOnLink:(id)link atIndex:(NSUInteger)charIndex
{
    #pragma unused(charIndex)
    if (![_readinessPresenter ownsTextView:textView]) {
        return NO;
    }

    NSString *target = SlateInspectorRailJumpTargetFromLink(link, NULL);
    if (!SMPackStringHasContent(target)) {
        return NO;
    }

    NSView *destination = [self viewForPackageReadinessTarget:target];
    if (SlateInspectorRailFocusView(destination)) {
        NSView *visibleTarget = [destination enclosingScrollView] ?: destination;
        [visibleTarget scrollRectToVisible:[visibleTarget bounds]];
    }
    return YES;
}

- (void)updateReadinessPanelPresentation
{
    [self ensurePackageSectionedFlowViews];
    BOOL showReadinessPass = _hasPackageContext && [[self canonicalValidationFindings] count] == 0;
    NSString *emptyStatus = showReadinessPass ? SMPackageReadinessPassedStatus
        : (_hasPackageContext ? SMPackageReadinessStatusNoFindings : SMPackageReadinessStatusNoPackageLoaded);
    NSString *emptyMessage = showReadinessPass ? SMPackageReadinessPassedMessage
        : (_hasPackageContext ? SMPackageReadinessEmptyMessageNoFindings : @"");
    [_readinessPresenter presentFindings:[self canonicalValidationFindings]
                                 paneKey:SlateReviewPaneKeyPackage
                             emptyStatus:emptyStatus
                            emptyMessage:emptyMessage
                      jumpLinkForFinding:^NSString *(NSDictionary *finding) {
        NSString *target = SMPackageReadinessJumpTargetForFinding(finding);
        return [self viewForPackageReadinessTarget:target] != nil
            ? SlateInspectorRailJumpLink(target, NSNotFound) : nil;
    }];
}

-(BOOL)textView:(NSTextView *)aTextView doCommandBySelector:(SEL)aSelector
{
    if (aSelector == @selector(insertTab:))
    {
        [[aTextView window] selectNextKeyView:nil];
        
        return (YES);
    }

    return (NO);
}

#pragma mark - Package Presentation

- (void)presentPackageSnapshot:(NSDictionary *)packageSnapshot
{
    if (![packageSnapshot isKindOfClass:[NSDictionary class]]) {
        [self clearPackagePresentation];
        return;
    }

    _hasPackageContext = YES;

    NSDictionary *assetStack = SMPackageDictionaryValue([packageSnapshot objectForKey:SlatePackageSnapshotKeyAssetStack]);
    NSDictionary *synopsis = SMPackageDictionaryValue([packageSnapshot objectForKey:SlatePackageSnapshotKeySynopsis]);
    NSDictionary *metadataCollections = SMPackageDictionaryValue([packageSnapshot objectForKey:SlatePackageSnapshotKeyMetadataCollections]);
    NSDictionary *posterArt = SMPackageDictionaryValue([packageSnapshot objectForKey:SlatePackageSnapshotKeyPosterArt]);

    [_typeField setStringValue:SlatePackageSnapshotStringForKey(assetStack, SlatePackageSnapshotAssetKeyType)];
    [_name setStringValue:SlatePackageSnapshotStringForKey(assetStack, SlatePackageSnapshotAssetKeyName)];
    [_vendorid setStringValue:SlatePackageSnapshotStringForKey(assetStack, SlatePackageSnapshotAssetKeyVendorID)];
    [_mediaType setStringValue:SlatePackageSnapshotStringForKey(assetStack, SlatePackageSnapshotAssetKeyMediaType)];
    [_releaseDate setStringValue:SlatePackageSnapshotStringForKey(assetStack, SlatePackageSnapshotAssetKeyReleaseDate)];
    [_ratingSystem setStringValue:SlatePackageSnapshotStringForKey(assetStack, SlatePackageSnapshotAssetKeyRatingSystem)];
    [_rating setStringValue:SlatePackageSnapshotStringForKey(assetStack, SlatePackageSnapshotAssetKeyRating)];

    [[self synopsisTextViewForTarget:SlatePackageSnapshotTargetSynopsisShort] setString:SlatePackageSnapshotStringForKey(synopsis, SlatePackageSnapshotSynopsisKeyShort)];
    [[self synopsisTextViewForTarget:SlatePackageSnapshotTargetSynopsisLong] setString:SlatePackageSnapshotStringForKey(synopsis, SlatePackageSnapshotSynopsisKeyLong)];

    for (NSDictionary *panel in [self metadataCollectionPanels]) {
        NSString *target = [panel objectForKey:SMPackageMetadataPanelKeyTarget];
        NSTextView *textView = [panel objectForKey:SMPackageMetadataPanelKeyTextView];
        if (!SMPackStringHasContent(target) || ![textView isKindOfClass:[NSTextView class]]) {
            continue;
        }

        NSDictionary *collection = SMPackageDictionaryValue([metadataCollections objectForKey:target]);
        [textView setString:SlatePackageSnapshotStringForKey(collection, SlatePackageSnapshotCollectionKeyDisplayText)];
    }
     
    NSString *resolvedPosterPath = SlatePackageSnapshotStringForKey(posterArt, SlatePackageSnapshotPosterKeyResolvedPath);
    NSImage *posterImage = (SMPackStringHasContent(resolvedPosterPath) && [[NSFileManager defaultManager] fileExistsAtPath:resolvedPosterPath])
        ? [[[NSImage alloc] initWithContentsOfFile:resolvedPosterPath] autorelease]
        : nil;

    [_posterArtView setImage:posterImage];
    [self updateReadinessPanelPresentation];
}

- (void)clearPackagePresentation
{
    _hasPackageContext = NO;

    [_typeField setStringValue:@""];
    [[self synopsisTextViewForTarget:SlatePackageSnapshotTargetSynopsisShort] setString:@""];
    [[self synopsisTextViewForTarget:SlatePackageSnapshotTargetSynopsisLong] setString:@""];
    [_name setStringValue:@""];
    [_releaseDate setStringValue:@""];
    [_vendorid setStringValue:@""];
    [_mediaType setStringValue:@""];
    [_ratingSystem setStringValue:@""];
    [_rating setStringValue:@""];

    for (NSDictionary *panel in [self metadataCollectionPanels]) {
        NSTextView *textView = [panel objectForKey:SMPackageMetadataPanelKeyTextView];
        if ([textView isKindOfClass:[NSTextView class]]) {
            [textView setString:@""];
        }
    }
    [_posterArtView setImage:nil];
    [self updateReadinessPanelPresentation];
}

- (NSScrollView *)scrollViewForPackageTextView:(NSTextView *)textView
{
    return [textView enclosingScrollView];
}

#pragma mark - Layout

- (void)applyPackagePanelsForRailMode:(SMPackageRailMode)railMode
{
    [self ensurePackageSectionedFlowViews];

    NSScrollView *shortSynopsisScroll = [self synopsisScrollViewForTarget:SlatePackageSnapshotTargetSynopsisShort];
    NSScrollView *longSynopsisScroll = [self synopsisScrollViewForTarget:SlatePackageSnapshotTargetSynopsisLong];
    NSTextField *shortSynopsisLabel = [self synopsisLabelForTarget:SlatePackageSnapshotTargetSynopsisShort];
    NSTextField *longSynopsisLabel = [self synopsisLabelForTarget:SlatePackageSnapshotTargetSynopsisLong];
    NSArray *metadataPanels = [self metadataCollectionScrollViews];
    NSArray *metadataLabels = [self metadataCollectionLabels];
    NSUInteger metadataPanelCount = [metadataPanels count];
    if (metadataPanelCount != [SMPackageMetadataPanelSpecs() count] ||
        [metadataLabels count] != metadataPanelCount ||
        shortSynopsisScroll == nil || longSynopsisScroll == nil ||
        shortSynopsisLabel == nil || longSynopsisLabel == nil ||
        _metadataSectionLabel == nil) {
        [_metadataGroupBox setHidden:YES];
        [_readinessPresenter hideRail];
        return;
    }

    NSRect viewBounds = [[self view] bounds];
    NSRect defaultRootFrame = SMPackageDefaultRootFrame();
    NSRect layoutBounds = SlateWorkspaceCenteredContentEnvelope(viewBounds,
                                                                NSWidth(defaultRootFrame),
                                                                NSHeight(defaultRootFrame),
                                                                SlateWorkspaceHorizontalExpansionAllowance(),
                                                                SlateWorkspaceVerticalExpansionAllowance());
    CGFloat outerMargin = SMPackageResponsiveOuterMargin();
    CGFloat gap = SMPackageResponsiveColumnGap();
    CGFloat metadataInteriorInset = gap;
    CGFloat middleRailGap = gap + SMPackageMiddleRailExtraGap;
    CGFloat workspaceWidthForLayout = NSWidth(layoutBounds);
    CGFloat fixedRailWidth = SlateInspectorRailFixedWidth();
    CGFloat readinessRightInset = SlateInspectorRailRightInset();
    CGFloat readinessBottomInset = SlateInspectorRailEffectiveBottomInsetForHostView([self view]);
    CGFloat rightRailX = NSMaxX(layoutBounds) - readinessRightInset - fixedRailWidth;
    CGFloat contentRailLeftX = NSMinX(layoutBounds) + outerMargin;
    CGFloat contentRailRightXWithReadiness = rightRailX - middleRailGap;
    BOOL compactRailMode = (railMode == SMPackageRailModeCompact);
    CGFloat minimumContentRailWidth = compactRailMode
        ? SMPackageCompactPinnedContentRailMinimumWidth
        : SMPackageContentRailMinimumWidth;
    BOOL readinessAllowedByMode = !compactRailMode || [_readinessPresenter isPinned];
    BOOL readinessAllowedByWidth = [_readinessPresenter isPinned] || (workspaceWidthForLayout >= SlateInspectorRailPackageMinimumHostWidth());
    BOOL showReadinessRail = (readinessAllowedByMode
                              && readinessAllowedByWidth
                              && ((contentRailRightXWithReadiness - contentRailLeftX) >= minimumContentRailWidth));
    CGFloat contentRailRightX = showReadinessRail ? contentRailRightXWithReadiness : (NSMaxX(layoutBounds) - outerMargin);

    NSRect shortSynopsisFrame = [shortSynopsisScroll frame];
    NSRect longSynopsisFrame = [longSynopsisScroll frame];
    NSRect shortSynopsisLabelFrame = [shortSynopsisLabel frame];
    NSRect longSynopsisLabelFrame = [longSynopsisLabel frame];
    NSDictionary *shortSynopsisSpec = SMPackageSynopsisSpecForTarget(SlatePackageSnapshotTargetSynopsisShort);
    NSDictionary *longSynopsisSpec = SMPackageSynopsisSpecForTarget(SlatePackageSnapshotTargetSynopsisLong);
    NSRect shortSynopsisDefaultScrollFrame = (shortSynopsisSpec != nil)
        ? NSRectFromString([shortSynopsisSpec objectForKey:SMPackageSynopsisPanelKeyScrollFrame])
        : shortSynopsisFrame;
    NSRect longSynopsisDefaultScrollFrame = (longSynopsisSpec != nil)
        ? NSRectFromString([longSynopsisSpec objectForKey:SMPackageSynopsisPanelKeyScrollFrame])
        : longSynopsisFrame;
    NSRect shortSynopsisDefaultLabelFrame = (shortSynopsisSpec != nil)
        ? NSRectFromString([shortSynopsisSpec objectForKey:SMPackageSynopsisPanelKeyLabelFrame])
        : shortSynopsisLabelFrame;
    NSRect longSynopsisDefaultLabelFrame = (longSynopsisSpec != nil)
        ? NSRectFromString([longSynopsisSpec objectForKey:SMPackageSynopsisPanelKeyLabelFrame])
        : longSynopsisLabelFrame;

    CGFloat layoutHorizontalOffset = NSMinX(layoutBounds) - NSMinX(defaultRootFrame);
    [self applyAssetStackHorizontalOffset:layoutHorizontalOffset];

    CGFloat synopsisXOffset = SMPackageSynopsisStackXOffset();
    CGFloat defaultSynopsisMinX = layoutHorizontalOffset + MIN(NSMinX(shortSynopsisDefaultScrollFrame), NSMinX(longSynopsisDefaultScrollFrame)) + synopsisXOffset;
    CGFloat assetStackRightEdge = MAX(NSMaxX([_typeField frame]),
                                      MAX(NSMaxX([_name frame]),
                                          MAX(NSMaxX([_vendorid frame]),
                                              MAX(NSMaxX([_mediaType frame]),
                                                  MAX(NSMaxX([_releaseDate frame]),
                                                      MAX(NSMaxX([_ratingSystem frame]), NSMaxX([_rating frame])))))));
    CGFloat constrainedSynopsisMinX = MAX(defaultSynopsisMinX, assetStackRightEdge + gap);
    CGFloat synopsisXDelta = constrainedSynopsisMinX - defaultSynopsisMinX;

    shortSynopsisFrame.origin.x = layoutHorizontalOffset + NSMinX(shortSynopsisDefaultScrollFrame) + synopsisXOffset + synopsisXDelta;
    longSynopsisFrame.origin.x = layoutHorizontalOffset + NSMinX(longSynopsisDefaultScrollFrame) + synopsisXOffset + synopsisXDelta;
    shortSynopsisLabelFrame.origin.x = layoutHorizontalOffset + NSMinX(shortSynopsisDefaultLabelFrame) + synopsisXOffset + synopsisXDelta;
    longSynopsisLabelFrame.origin.x = layoutHorizontalOffset + NSMinX(longSynopsisDefaultLabelFrame) + synopsisXOffset + synopsisXDelta;

    CGFloat metadataPanelLabelHeight = SMPackageMetadataPanelLabelHeight;
    CGFloat metadataPanelLabelGap = SMPackageMetadataPanelLabelGap;
    CGFloat shortSynopsisLabelYOffset = NSMinY(shortSynopsisDefaultLabelFrame) - NSMaxY(shortSynopsisDefaultScrollFrame);
    CGFloat longSynopsisLabelYOffset = NSMinY(longSynopsisDefaultLabelFrame) - NSMaxY(longSynopsisDefaultScrollFrame);
    CGFloat defaultSynopsisBottomY = MIN(NSMinY(shortSynopsisDefaultScrollFrame), NSMinY(longSynopsisDefaultScrollFrame));
    CGFloat titleHeight = SlateInspectorRailSectionHeaderHeight();
    CGFloat defaultTopInset = NSHeight(defaultRootFrame) - SlateInspectorRailDesignTopY();
    CGFloat contentTopY = NSMaxY(layoutBounds) - defaultTopInset;
    CGFloat contentBottomY = NSMinY(layoutBounds) + defaultSynopsisBottomY;
    if (contentTopY <= contentBottomY) {
        contentBottomY = contentTopY - 1.0;
    }
    CGFloat compressionRange = NSHeight(defaultRootFrame) - SlateWorkspaceMinimumContentHeight();
    CGFloat compression = MIN(1.0, MAX(0.0, (NSHeight(defaultRootFrame) - NSHeight(layoutBounds)) / compressionRange));
    CGFloat assetStackVerticalOffset = NSMaxY(layoutBounds) - NSMaxY(defaultRootFrame) - SMPackageAssetStackDownshift
        + compression * SMPackageCompactAssetStackLift;
    CGFloat rowSpacingScale = 1.0 - compression * (1.0 - SMPackageCompactScalarSpacingScale);
    [self applyAssetStackVerticalOffset:assetStackVerticalOffset rowSpacingScale:rowSpacingScale];

    CGFloat sharedContentTopY = contentTopY;

    CGFloat metadataTopY = sharedContentTopY;
    CGFloat metadataBottomY = contentBottomY;
    CGFloat readinessBottomY = NSMinY(layoutBounds) + readinessBottomInset;
    BOOL suppressMetadataRailForPinnedReadiness = ([_readinessPresenter isPinned]
                                                   && showReadinessRail
                                                   && workspaceWidthForLayout < SlateInspectorRailPackageMinimumHostWidth());
    BOOL showMetadataRail = (!suppressMetadataRailForPinnedReadiness && sharedContentTopY > readinessBottomY);
    CGFloat metadataMatrixVerticalInset = SMPackageMetadataMatrixVerticalInset;
    CGFloat metadataTopInsetFromHeader = MAX(0.0, gap - SlateInspectorRailSectionHeaderYOffset());
    CGFloat metadataMatrixTopY = (metadataTopY + metadataTopInsetFromHeader) - 32.0;
    CGFloat metadataMatrixBottomFloorY = readinessBottomY + metadataInteriorInset;
    CGFloat metadataMatrixBottomY = MAX(metadataBottomY + metadataMatrixVerticalInset, metadataMatrixBottomFloorY);
    if (metadataMatrixTopY <= metadataMatrixBottomY) {
        metadataMatrixTopY = metadataTopY;
        metadataMatrixBottomY = metadataBottomY;
    }
    // Keep metadata matrix anchored at the top and shrink upward from the bottom
    // as vertical space compresses; do not force a minimum band height.
    CGFloat metadataBandHeight = MAX(1.0, metadataMatrixTopY - metadataMatrixBottomY);
    CGFloat synopsisDefaultRightEdge = layoutHorizontalOffset + MAX(NSMaxX(shortSynopsisDefaultScrollFrame),
                                           NSMaxX(longSynopsisDefaultScrollFrame)) + synopsisXOffset + synopsisXDelta;
    CGFloat metadataStartX = synopsisDefaultRightEdge + middleRailGap;
    CGFloat metadataWidth = MAX(SMPackageMetadataMinimumWidth, contentRailRightX - metadataStartX);
    CGFloat metadataMatrixX = metadataStartX + SMPackageMetadataMatrixXOffset();
    // Keep the outer metadata group geometry stable while enforcing a
    // symmetric inner inset (left/right) for matrix content.
    metadataMatrixX += metadataInteriorInset;
    metadataWidth = MAX(SMPackageMetadataColumnMinimumWidth,
                        metadataWidth - (metadataInteriorInset * 2.0));
    CGFloat metadataGroupInsetX = metadataInteriorInset;

    // Keep the metadata matrix in a 2-column layout until it is truly constrained.
    NSUInteger metadataColumnCount = 2;
    CGFloat metadataColumnWidth = floor((metadataWidth - (gap * (metadataColumnCount - 1))) / metadataColumnCount);
    if (metadataColumnWidth < SMPackageMetadataSingleColumnThreshold) {
        metadataColumnCount = 1;
        metadataColumnWidth = metadataWidth;
    }
    metadataColumnWidth = MAX(SMPackageMetadataColumnMinimumWidth, metadataColumnWidth);

    NSUInteger metadataRowCount = (metadataPanelCount + metadataColumnCount - 1) / metadataColumnCount;
    CGFloat effectiveMetadataGap = 0.0;
    if (metadataRowCount > 1) {
        CGFloat minimumMetadataRowHeight = metadataPanelLabelHeight + metadataPanelLabelGap + SMPackageMetadataMinimumScrollHeight;
        CGFloat maxGapBudget = MAX(0.0, metadataBandHeight - minimumMetadataRowHeight * metadataRowCount);
        effectiveMetadataGap = MIN(gap, maxGapBudget / (metadataRowCount - 1));
    }
    CGFloat metadataRowHeight = ((metadataBandHeight - (effectiveMetadataGap * (metadataRowCount - 1))) / metadataRowCount);
    metadataRowHeight = MAX(1.0, metadataRowHeight);

    for (NSUInteger index = 0; index < metadataPanelCount; index++) {
        NSUInteger columnIndex = index % metadataColumnCount;
        NSUInteger rowIndex = index / metadataColumnCount;
        CGFloat frameX = metadataMatrixX + ((metadataColumnWidth + gap) * columnIndex);
        CGFloat frameY = metadataMatrixTopY - ((rowIndex + 1) * metadataRowHeight) - (rowIndex * effectiveMetadataGap);
        CGFloat panelScrollHeight = MAX(1.0, metadataRowHeight - metadataPanelLabelHeight - metadataPanelLabelGap);
        NSRect panelFrame = NSMakeRect(frameX, frameY, metadataColumnWidth, panelScrollHeight);
        NSRect panelLabelFrame = NSMakeRect(frameX,
                                            NSMaxY(panelFrame) + metadataPanelLabelGap,
                                            metadataColumnWidth,
                                            metadataPanelLabelHeight);
        NSView *panelView = [metadataPanels objectAtIndex:index];
        NSView *panelLabel = [metadataLabels objectAtIndex:index];
        [panelView setHidden:!showMetadataRail];
        [panelView setFrame:panelFrame];
        [panelLabel setHidden:!showMetadataRail];
        [panelLabel setFrame:panelLabelFrame];
    }

    if (!showReadinessRail) {
        [_readinessPresenter hideRail];
    } else {
        [_readinessPresenter layoutRailAtX:rightRailX
                                     topY:contentTopY
                                  bottomY:readinessBottomY];
    }

    CGFloat metadataHeaderInsetX = SMPackageMetadataGroupHeaderInsetX;
    CGFloat metadataHeaderTopInset = SMPackageMetadataGroupHeaderTopInset;
    CGFloat metadataGroupTopY = sharedContentTopY;
    CGFloat metadataGroupBottomY = readinessBottomY;
    if (metadataGroupTopY > metadataGroupBottomY) {
        NSRect metadataGroupFrame = NSMakeRect(metadataMatrixX - metadataGroupInsetX,
                                               metadataGroupBottomY,
                                               metadataWidth + (metadataGroupInsetX * 2.0),
                                               metadataGroupTopY - metadataGroupBottomY);
        [_metadataGroupBox setFrame:metadataGroupFrame];
        [_metadataGroupBox setHidden:!showMetadataRail];
        [_metadataSectionLabel setHidden:!showMetadataRail];
        [_metadataSectionLabel setFrame:NSMakeRect(NSMinX(metadataGroupFrame) + metadataHeaderInsetX,
                                                   NSMaxY(metadataGroupFrame) - titleHeight - metadataHeaderTopInset,
                                                   MAX(1.0, NSWidth(metadataGroupFrame) - metadataHeaderInsetX - 8.0),
                                                   titleHeight)];
    } else {
        [_metadataGroupBox setHidden:YES];
        [_metadataSectionLabel setHidden:YES];
        [_metadataSectionLabel setFrame:NSMakeRect(metadataMatrixX,
                                                   metadataTopY + SlateInspectorRailSectionHeaderYOffset(),
                                                   metadataWidth,
                                                   titleHeight)];
    }

    CGFloat synopsisTopY = floor(sharedContentTopY);
    CGFloat synopsisBottomY = floor(readinessBottomY);
    CGFloat shortLabelHeight = NSHeight(shortSynopsisLabelFrame);
    CGFloat longLabelHeight = NSHeight(longSynopsisLabelFrame);
    CGFloat shortLabelToScrollGap = MAX(0.0, shortSynopsisLabelYOffset);
    CGFloat longLabelToScrollGap = MAX(0.0, longSynopsisLabelYOffset);
    CGFloat shortScrollToLongLabelGap = MAX(0.0, NSMinY(shortSynopsisDefaultScrollFrame) - NSMaxY(longSynopsisDefaultLabelFrame));
    CGFloat synopsisChromeHeight = shortLabelHeight + shortLabelToScrollGap + shortScrollToLongLabelGap
        + longLabelHeight + longLabelToScrollGap;
    CGFloat availableSynopsisTextHeight = MAX(2.0, synopsisTopY - synopsisBottomY - synopsisChromeHeight);
    CGFloat defaultShortSynopsisHeight = MAX(1.0, NSHeight(shortSynopsisDefaultScrollFrame));
    CGFloat defaultLongSynopsisHeight = MAX(1.0, NSHeight(longSynopsisDefaultScrollFrame));
    CGFloat shortSynopsisRatio = defaultShortSynopsisHeight / (defaultShortSynopsisHeight + defaultLongSynopsisHeight);
    CGFloat synopsisWidth = MAX(SMPackageSynopsisMinimumWidth, NSWidth(shortSynopsisDefaultScrollFrame));

    shortSynopsisLabelFrame.origin.y = synopsisTopY - shortLabelHeight;
    shortSynopsisFrame.size.width = synopsisWidth;
    shortSynopsisFrame.size.height = MAX(1.0, floor(availableSynopsisTextHeight * shortSynopsisRatio));
    shortSynopsisFrame.origin.y = NSMinY(shortSynopsisLabelFrame) - shortLabelToScrollGap - NSHeight(shortSynopsisFrame);
    longSynopsisLabelFrame.origin.y = NSMinY(shortSynopsisFrame) - shortScrollToLongLabelGap - longLabelHeight;
    longSynopsisFrame.origin.y = synopsisBottomY;
    longSynopsisFrame.size.width = synopsisWidth;
    longSynopsisFrame.size.height = MAX(1.0, NSMinY(longSynopsisLabelFrame) - longLabelToScrollGap - synopsisBottomY);

    [shortSynopsisScroll setFrame:shortSynopsisFrame];
    [longSynopsisScroll setFrame:longSynopsisFrame];
    [shortSynopsisLabel setFrame:shortSynopsisLabelFrame];
    [longSynopsisLabel setFrame:longSynopsisLabelFrame];
    [self layoutPosterArtAboveBottomY:synopsisBottomY];
}

- (void)applyWorkspaceLayoutForWidth:(CGFloat)workspaceWidth
{
    SMPackageRailMode railMode = SMPackageRailModeForWidth(workspaceWidth);
    [self applyPackagePanelsForRailMode:railMode];
}

#pragma mark - Mode Switch and Probe

- (void)captureModeSwitchScrollSnapshotForTextView:(NSTextView *)textView
                                              key:(NSString *)key
                                             into:(NSMutableDictionary *)snapshot
{
    if (!SMPackStringHasContent(key) || textView == nil || snapshot == nil) {
        return;
    }

    NSDictionary *scrollSnapshot = SMPackageScrollSnapshotForScrollView([self scrollViewForPackageTextView:textView]);
    if (scrollSnapshot != nil) {
        [snapshot setObject:scrollSnapshot forKey:key];
    }
}

- (void)captureModeSwitchScrollSnapshotForScrollView:(NSScrollView *)scrollView
                                                key:(NSString *)key
                                               into:(NSMutableDictionary *)snapshot
{
    if (!SMPackStringHasContent(key) || scrollView == nil || snapshot == nil) {
        return;
    }

    NSDictionary *scrollSnapshot = SMPackageScrollSnapshotForScrollView(scrollView);
    if (scrollSnapshot != nil) {
        [snapshot setObject:scrollSnapshot forKey:key];
    }
}

- (void)restoreModeSwitchScrollSnapshotForTextView:(NSTextView *)textView
                                              key:(NSString *)key
                                       fromSnapshot:(NSDictionary *)snapshot
{
    if (!SMPackStringHasContent(key) || textView == nil || ![snapshot isKindOfClass:[NSDictionary class]]) {
        return;
    }

    NSDictionary *scrollSnapshot = [snapshot objectForKey:key];
    SMPackageRestoreScrollSnapshotForScrollView([self scrollViewForPackageTextView:textView], scrollSnapshot);
}

- (void)restoreModeSwitchScrollSnapshotForScrollView:(NSScrollView *)scrollView
                                                key:(NSString *)key
                                        fromSnapshot:(NSDictionary *)snapshot
{
    if (!SMPackStringHasContent(key) || scrollView == nil || ![snapshot isKindOfClass:[NSDictionary class]]) {
        return;
    }

    NSDictionary *scrollSnapshot = [snapshot objectForKey:key];
    SMPackageRestoreScrollSnapshotForScrollView(scrollView, scrollSnapshot);
}

- (NSDictionary *)modeSwitchContextSnapshot
{
    NSMutableDictionary *snapshot = [NSMutableDictionary dictionary];
    for (NSDictionary *panel in [self synopsisPanels]) {
        NSString *snapshotKey = [panel objectForKey:SMPackageMetadataPanelKeySnapshot];
        NSTextView *textView = [panel objectForKey:SMPackageMetadataPanelKeyTextView];
        [self captureModeSwitchScrollSnapshotForTextView:textView key:snapshotKey into:snapshot];
    }
    for (NSDictionary *panel in [self metadataCollectionPanels]) {
        NSString *snapshotKey = [panel objectForKey:SMPackageMetadataPanelKeySnapshot];
        NSTextView *textView = [panel objectForKey:SMPackageMetadataPanelKeyTextView];
        [self captureModeSwitchScrollSnapshotForTextView:textView key:snapshotKey into:snapshot];
    }
    [self captureModeSwitchScrollSnapshotForScrollView:[_readinessPresenter scrollView] key:@"readinessScroll" into:snapshot];

    return snapshot;
}

- (NSDictionary *)layoutProbeSnapshot
{
    NSView *rootView = [self view];
    NSRect rootBounds = (rootView != nil) ? [rootView bounds] : NSZeroRect;
    NSRect metadataGroupFrame = (_metadataGroupBox != nil) ? [_metadataGroupBox frame] : NSZeroRect;
    NSScrollView *readinessScrollView = [_readinessPresenter scrollView];
    NSTextField *readinessSectionLabel = [_readinessPresenter sectionLabel];
    NSButton *inspectorPinButton = [_readinessPresenter pinButton];
    NSRect readinessFrame = (readinessScrollView != nil) ? [readinessScrollView frame] : NSZeroRect;
    NSRect readinessLabelFrame = (readinessSectionLabel != nil) ? [readinessSectionLabel frame] : NSZeroRect;
    NSRect pinFrame = (inspectorPinButton != nil) ? [inspectorPinButton frame] : NSZeroRect;
    NSScrollView *shortSynopsisScroll = [self synopsisScrollViewForTarget:SlatePackageSnapshotTargetSynopsisShort];
    NSRect shortSynopsisFrame = (shortSynopsisScroll != nil) ? [shortSynopsisScroll frame] : NSZeroRect;
    CGFloat rootMaxX = NSMaxX(rootBounds);

    BOOL metadataVisible = (_metadataGroupBox != nil && ![_metadataGroupBox isHidden] && NSWidth(metadataGroupFrame) > 0.0);
    BOOL readinessVisible = (readinessScrollView != nil && ![readinessScrollView isHidden] && NSWidth(readinessFrame) > 0.0);
    BOOL pinVisible = (inspectorPinButton != nil && ![inspectorPinButton isHidden]);

    NSMutableDictionary *layoutProbe = [NSMutableDictionary dictionary];
    [layoutProbe setObject:SMPackageProbeRect(rootBounds) forKey:@"rootBounds"];
    [layoutProbe setObject:[NSNumber numberWithDouble:NSWidth(rootBounds)] forKey:@"workspaceWidth"];
    [layoutProbe setObject:SMPackageProbeRailModeCode(NSWidth(rootBounds)) forKey:@"workspaceWidthClass"];
    [layoutProbe setObject:SMPackageProbeRailModeName(NSWidth(rootBounds)) forKey:@"workspaceRailMode"];
    [layoutProbe setObject:[NSNumber numberWithBool:metadataVisible] forKey:@"showMetadataRail"];
    [layoutProbe setObject:[NSNumber numberWithBool:readinessVisible] forKey:@"showReadinessRail"];
    [layoutProbe setObject:[NSNumber numberWithBool:pinVisible] forKey:@"pinVisible"];
    [layoutProbe setObject:[NSNumber numberWithBool:[_readinessPresenter isPinned]] forKey:@"pinState"];
    [layoutProbe setObject:SMPackageProbeRect(shortSynopsisFrame) forKey:@"synopsisFrame"];
    [layoutProbe setObject:SMPackageProbeRect(metadataGroupFrame) forKey:@"metadataGroupFrame"];
    [layoutProbe setObject:SMPackageProbeRect(readinessFrame) forKey:@"readinessFrame"];
    [layoutProbe setObject:SMPackageProbeRect(readinessLabelFrame) forKey:@"readinessLabelFrame"];
    [layoutProbe setObject:SMPackageProbeRect(pinFrame) forKey:@"pinFrame"];

    if (metadataVisible && NSWidth(shortSynopsisFrame) > 0.0) {
        [layoutProbe setObject:[NSNumber numberWithDouble:(NSMinX(metadataGroupFrame) - NSMaxX(shortSynopsisFrame))]
                        forKey:@"gapSynopsisToMetadata"];
        [layoutProbe setObject:[NSNumber numberWithDouble:(rootMaxX - NSMaxX(metadataGroupFrame))]
                        forKey:@"rightInsetMetadata"];
    }
    if (metadataVisible) {
        NSArray *metadataPanels = [self metadataCollectionPanels];
        BOOL hasMetadataPanelFrame = NO;
        CGFloat metadataPanelsMinX = 0.0;
        CGFloat metadataPanelsMaxX = 0.0;
        CGFloat metadataPanelsMinY = 0.0;
        NSMutableArray *columnOrigins = [NSMutableArray array];
        for (NSDictionary *panel in metadataPanels) {
            NSScrollView *scrollView = [panel objectForKey:SMPackageMetadataPanelKeyScrollView];
            if (![scrollView isKindOfClass:[NSScrollView class]] || [scrollView isHidden]) {
                continue;
            }
            NSRect panelFrame = [scrollView frame];
            if (!hasMetadataPanelFrame) {
                hasMetadataPanelFrame = YES;
                metadataPanelsMinX = NSMinX(panelFrame);
                metadataPanelsMaxX = NSMaxX(panelFrame);
                metadataPanelsMinY = NSMinY(panelFrame);
            } else {
                metadataPanelsMinX = MIN(metadataPanelsMinX, NSMinX(panelFrame));
                metadataPanelsMaxX = MAX(metadataPanelsMaxX, NSMaxX(panelFrame));
                metadataPanelsMinY = MIN(metadataPanelsMinY, NSMinY(panelFrame));
            }

            NSNumber *originX = [NSNumber numberWithDouble:NSMinX(panelFrame)];
            if (![columnOrigins containsObject:originX]) {
                [columnOrigins addObject:originX];
            }
        }

        if (hasMetadataPanelFrame) {
            [layoutProbe setObject:[NSNumber numberWithDouble:(metadataPanelsMinX - NSMinX(metadataGroupFrame))]
                            forKey:@"metadataInnerInsetLeft"];
            [layoutProbe setObject:[NSNumber numberWithDouble:(NSMaxX(metadataGroupFrame) - metadataPanelsMaxX)]
                            forKey:@"metadataInnerInsetRight"];
            [layoutProbe setObject:[NSNumber numberWithDouble:(metadataPanelsMinY - NSMinY(metadataGroupFrame))]
                            forKey:@"metadataInnerInsetBottom"];

            if ([columnOrigins count] > 1) {
                NSArray *sortedOrigins = [columnOrigins sortedArrayUsingSelector:@selector(compare:)];
                CGFloat leftOrigin = [[sortedOrigins objectAtIndex:0] doubleValue];
                CGFloat rightOrigin = [[sortedOrigins objectAtIndex:1] doubleValue];
                CGFloat leftColumnRight = 0.0;
                CGFloat rightColumnLeft = 0.0;
                BOOL hasLeftColumn = NO;
                BOOL hasRightColumn = NO;
                for (NSDictionary *panel in metadataPanels) {
                    NSScrollView *scrollView = [panel objectForKey:SMPackageMetadataPanelKeyScrollView];
                    if (![scrollView isKindOfClass:[NSScrollView class]] || [scrollView isHidden]) {
                        continue;
                    }
                    NSRect panelFrame = [scrollView frame];
                    CGFloat panelOrigin = NSMinX(panelFrame);
                    if (fabs(panelOrigin - leftOrigin) < 0.5) {
                        leftColumnRight = hasLeftColumn ? MAX(leftColumnRight, NSMaxX(panelFrame)) : NSMaxX(panelFrame);
                        hasLeftColumn = YES;
                    } else if (fabs(panelOrigin - rightOrigin) < 0.5) {
                        rightColumnLeft = hasRightColumn ? MIN(rightColumnLeft, NSMinX(panelFrame)) : NSMinX(panelFrame);
                        hasRightColumn = YES;
                    }
                }
                if (hasLeftColumn && hasRightColumn) {
                    [layoutProbe setObject:[NSNumber numberWithDouble:(rightColumnLeft - leftColumnRight)]
                                    forKey:@"metadataColumnGap"];
                }
            }
        }
    }
    if (metadataVisible && readinessVisible) {
        [layoutProbe setObject:[NSNumber numberWithDouble:(NSMinX(readinessFrame) - NSMaxX(metadataGroupFrame))]
                        forKey:@"gapMetadataToReadiness"];
    }
    if (readinessVisible) {
        [layoutProbe setObject:[NSNumber numberWithDouble:(rootMaxX - NSMaxX(readinessFrame))]
                        forKey:@"rightInsetReadiness"];
    }
    if (pinVisible && readinessSectionLabel != nil) {
        [layoutProbe setObject:[NSNumber numberWithDouble:(NSMinY(pinFrame) - NSMinY(readinessLabelFrame))]
                        forKey:@"pinLabelDeltaY"];
    }

    NSTextField *localeLabel = nil;
    NSArray *metadataLabels = [self metadataCollectionLabels];
    if ([metadataLabels count] > 0 && [[metadataLabels objectAtIndex:0] isKindOfClass:[NSTextField class]]) {
        localeLabel = [metadataLabels objectAtIndex:0];
    }
    if (_metadataSectionLabel != nil && localeLabel != nil) {
        CGFloat metadataLabelTextTopY = SlateInspectorRailLabelTextTopY(_metadataSectionLabel);
        CGFloat localeLabelTextTopY = SlateInspectorRailLabelTextTopY(localeLabel);
        [layoutProbe setObject:[NSNumber numberWithDouble:metadataLabelTextTopY]
                        forKey:@"metadataLabelTextTopY"];
        [layoutProbe setObject:[NSNumber numberWithDouble:localeLabelTextTopY]
                        forKey:@"localeLabelTextTopY"];
        [layoutProbe setObject:[NSNumber numberWithDouble:(metadataLabelTextTopY - localeLabelTextTopY)]
                        forKey:@"metadataLocaleTopDeltaY"];
    }

    return layoutProbe;
}

- (void)restoreModeSwitchContextSnapshot:(NSDictionary *)snapshot
{
    if (![snapshot isKindOfClass:[NSDictionary class]]) {
        return;
    }

    for (NSDictionary *panel in [self synopsisPanels]) {
        NSString *snapshotKey = [panel objectForKey:SMPackageMetadataPanelKeySnapshot];
        NSTextView *textView = [panel objectForKey:SMPackageMetadataPanelKeyTextView];
        [self restoreModeSwitchScrollSnapshotForTextView:textView key:snapshotKey fromSnapshot:snapshot];
    }
    for (NSDictionary *panel in [self metadataCollectionPanels]) {
        NSString *snapshotKey = [panel objectForKey:SMPackageMetadataPanelKeySnapshot];
        NSTextView *textView = [panel objectForKey:SMPackageMetadataPanelKeyTextView];
        [self restoreModeSwitchScrollSnapshotForTextView:textView key:snapshotKey fromSnapshot:snapshot];
    }
    [self restoreModeSwitchScrollSnapshotForScrollView:[_readinessPresenter scrollView] key:@"readinessScroll" fromSnapshot:snapshot];
}

- (NSView *)preferredModeFirstResponderView
{
    return [self synopsisTextViewForTarget:SlatePackageSnapshotTargetSynopsisShort];
}

#pragma mark - Teardown

- (void)dealloc
{
    [_synopsisPanels release];
    [_metadataGroupBox release];
    [_metadataSectionLabel release];
    [_readinessPresenter release];
    [_metadataCollectionPanels release];
    [_canonicalValidationFindings release];
    [super dealloc];
}

@end
