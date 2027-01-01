//
//  TimelineRenderer.m
//  Slate
//
//  Copyright (c) 2026 Jerry Hale. All rights reserved.

#import "TimelineRenderer.h"
#import <QuartzCore/QuartzCore.h>

static NSDictionary *TimelineLayerDisabledActions(void)
{
    static NSDictionary *actions = nil;
    if (actions == nil) {
        actions = [[NSDictionary alloc] initWithObjectsAndKeys:
                   [NSNull null], @"bounds",
                   [NSNull null], @"frame",
                   [NSNull null], @"position",
                   [NSNull null], @"contents",
                   [NSNull null], @"hidden",
                   [NSNull null], @"cornerRadius",
                   [NSNull null], @"borderWidth",
                   [NSNull null], @"borderColor",
                   [NSNull null], @"backgroundColor",
                   nil];
    }
    return actions;
}

static CGPathRef TimelineCreatePlayheadCapPath(NSSize capSize)
{
    CGFloat width = capSize.width;
    CGFloat height = capSize.height;
    if (width <= 0.0 || height <= 0.0) {
        return NULL;
    }

    const CGFloat preferredTipHeight = 5.0;
    const CGFloat tipWidth = 7.0;
    const CGFloat maxCornerRadius = 3.0;
    CGFloat tipHeight = MIN(preferredTipHeight, MAX(height - 2.0, 1.0));
    CGFloat tipHalfWidth = MIN(tipWidth / 2.0, MAX((width / 2.0) - 1.0, 1.0));
    CGFloat topSectionHeight = MAX(height - tipHeight, 1.0);
    CGFloat cornerRadius = MIN(maxCornerRadius, MIN(topSectionHeight / 2.0, width / 2.0));

    CGFloat left = 0.0;
    CGFloat right = width;
    CGFloat bottom = 0.0;
    CGFloat top = height;
    CGFloat centerX = width / 2.0;

    CGMutablePathRef path = CGPathCreateMutable();
    CGPathMoveToPoint(path, NULL, centerX, bottom);
    CGPathAddLineToPoint(path, NULL, centerX + tipHalfWidth, tipHeight);
    CGPathAddLineToPoint(path, NULL, right, tipHeight);
    CGPathAddLineToPoint(path, NULL, right, top - cornerRadius);
    CGPathAddQuadCurveToPoint(path, NULL, right, top, right - cornerRadius, top);
    CGPathAddLineToPoint(path, NULL, left + cornerRadius, top);
    CGPathAddQuadCurveToPoint(path, NULL, left, top, left, top - cornerRadius);
    CGPathAddLineToPoint(path, NULL, left, tipHeight);
    CGPathAddLineToPoint(path, NULL, centerX - tipHalfWidth, tipHeight);
    CGPathCloseSubpath(path);
    return path;
}

#if SMTimelineDebug
static void ConfigureDBUGBandLayer(CALayer *layer, NSRect rect)
{
    if (layer == nil) return;

    BOOL shouldHide = NSIsEmptyRect(rect);
    [layer setHidden:shouldHide];
   
    if (shouldHide) return;

    [layer setFrame:NSRectToCGRect(rect)];
}
#endif

@interface TimelineRenderer ()
{
    CALayer *_hostLayer;
    CALayer *_backgroundLayer;
    CAGradientLayer *_trackLayer;
    CALayer *_rulerLayer;
    CALayer *_rulerDividerLayer;
    CAShapeLayer *_rulerMajorTickLayer;
    CAShapeLayer *_rulerMinorTickLayer;
    CAShapeLayer *_rulerStripeLayer;
    CAShapeLayer *_gridMajorLineLayer;
    NSMutableArray *_rulerLabelLayers;
    CALayer *_regionBandLayer;
    CALayer *_playheadLayer;
    CALayer *_playheadStemLayer;
    CAShapeLayer *_playheadCapLayer;

#if SMTimelineDebug
     CALayer *_dbugloRulerBandLayer;
    CALayer *_dbugloRulerTickLayer;
    CALayer *_dbugloRegionBandLayer;
#endif
}
@end

@implementation TimelineRenderer

- (void)dealloc
{
    [_backgroundLayer removeFromSuperlayer];
    [_trackLayer removeFromSuperlayer];
    [_rulerLayer removeFromSuperlayer];
    [_rulerDividerLayer removeFromSuperlayer];
    [_rulerMajorTickLayer removeFromSuperlayer];
    [_rulerMinorTickLayer removeFromSuperlayer];
    [_rulerStripeLayer removeFromSuperlayer];
    [_gridMajorLineLayer removeFromSuperlayer];
    [_regionBandLayer removeFromSuperlayer];
    [_playheadStemLayer removeFromSuperlayer];
    [_playheadCapLayer removeFromSuperlayer];
    [_playheadLayer removeFromSuperlayer];

#if SMTimelineDebug
     [_dbugloRulerBandLayer removeFromSuperlayer];
    [_dbugloRulerTickLayer removeFromSuperlayer];
    [_dbugloRegionBandLayer removeFromSuperlayer];
#endif

    [_backgroundLayer release];
    [_trackLayer release];
    [_rulerLayer release];
    [_rulerDividerLayer release];
    [_rulerMajorTickLayer release];
    [_rulerMinorTickLayer release];
    [_rulerStripeLayer release];
    [_gridMajorLineLayer release];
    [_rulerLabelLayers release];
    [_regionBandLayer release];
    [_playheadStemLayer release];
    [_playheadCapLayer release];
    [_playheadLayer release];

#if SMTimelineDebug
    [_dbugloRulerBandLayer release];
    [_dbugloRulerTickLayer release];
    [_dbugloRegionBandLayer release];
#endif

    [super dealloc];
}

- (void)attachToHostLayer:(CALayer *)hostLayer { _hostLayer = hostLayer; }
- (void)ensureLayerAttached:(CALayer *)layer
{
    if (layer == nil || _hostLayer == nil) return;

    if (layer.superlayer != _hostLayer) {
        [layer removeFromSuperlayer];
        [_hostLayer addSublayer:layer];
    }
}

- (void)ensurePassiveLayersIfNeeded
{
    if (_hostLayer == nil) return;

    if (_backgroundLayer == nil)
    {
        _backgroundLayer = [[CALayer alloc] init];
        _backgroundLayer.opacity = 1.0f;
        _backgroundLayer.hidden = NO;
        _backgroundLayer.zPosition = -0.1f;
        _backgroundLayer.actions = TimelineLayerDisabledActions();
    }
    
    [self ensureLayerAttached:_backgroundLayer];

    if (_trackLayer == nil)
    {
        _trackLayer = [[CAGradientLayer alloc] init];
        _trackLayer.opacity = 1.0f;
        _trackLayer.zPosition = 0.0f;
        _trackLayer.actions = TimelineLayerDisabledActions();
        _trackLayer.cornerRadius = 0.0;
        _trackLayer.borderWidth = 1.0;
        _trackLayer.startPoint = CGPointMake(0.5, 1.0);
        _trackLayer.endPoint = CGPointMake(0.5, 0.0);
    }
    
    [self ensureLayerAttached:_trackLayer];

    if (_rulerLayer == nil)
    {
        _rulerLayer = [[CALayer alloc] init];
        _rulerLayer.opacity = 1.0f;
        _rulerLayer.zPosition = 0.5f;
        _rulerLayer.actions = TimelineLayerDisabledActions();
    }
    
    [self ensureLayerAttached:_rulerLayer];

    if (_rulerDividerLayer == nil)
    {
        _rulerDividerLayer = [[CALayer alloc] init];
        _rulerDividerLayer.opacity = 1.0f;
        _rulerDividerLayer.zPosition = 0.75f;
        _rulerDividerLayer.actions = TimelineLayerDisabledActions();
    }
    
    [self ensureLayerAttached:_rulerDividerLayer];

    if (_rulerMajorTickLayer == nil)
    {
        _rulerMajorTickLayer = [[CAShapeLayer alloc] init];
        _rulerMajorTickLayer.zPosition = 0.8f;
        _rulerMajorTickLayer.actions = TimelineLayerDisabledActions();
        _rulerMajorTickLayer.fillColor = nil;
        _rulerMajorTickLayer.lineWidth = 1.1;
    }
    
    [self ensureLayerAttached:_rulerMajorTickLayer];

    if (_rulerMinorTickLayer == nil)
    {
        _rulerMinorTickLayer = [[CAShapeLayer alloc] init];
        _rulerMinorTickLayer.zPosition = 0.79f;
        _rulerMinorTickLayer.actions = TimelineLayerDisabledActions();
        _rulerMinorTickLayer.fillColor = nil;
        _rulerMinorTickLayer.lineWidth = 1.0;
    }
    
    [self ensureLayerAttached:_rulerMinorTickLayer];

    if (_rulerStripeLayer == nil)
    {
        _rulerStripeLayer = [[CAShapeLayer alloc] init];
        _rulerStripeLayer.zPosition = 0.795f;
        _rulerStripeLayer.actions = TimelineLayerDisabledActions();
        _rulerStripeLayer.fillColor = nil;
        _rulerStripeLayer.lineWidth = 1.0;
    }
    
    [self ensureLayerAttached:_rulerStripeLayer];

    if (_gridMajorLineLayer == nil)
    {
        _gridMajorLineLayer = [[CAShapeLayer alloc] init];
        _gridMajorLineLayer.zPosition = 0.35f;
        _gridMajorLineLayer.actions = TimelineLayerDisabledActions();
        _gridMajorLineLayer.fillColor = nil;
        _gridMajorLineLayer.lineWidth = 1.0;
    }

    [self ensureLayerAttached:_gridMajorLineLayer];

    if (_rulerLabelLayers == nil)
        _rulerLabelLayers = [[NSMutableArray alloc] init];

    while ([_rulerLabelLayers count] < TimelineRulerMaximumMajorTickCount())
    {
        CATextLayer *majorTickLabel = [[CATextLayer alloc] init];
        majorTickLabel.zPosition = 0.85f;
        majorTickLabel.actions = TimelineLayerDisabledActions();
        majorTickLabel.alignmentMode = kCAAlignmentLeft;
        majorTickLabel.fontSize = 14.0f;
        majorTickLabel.foregroundColor = [[NSColor colorWithCalibratedWhite:0.96 alpha:0.96] CGColor];
        majorTickLabel.shadowOpacity = 0.35f;
        majorTickLabel.shadowRadius = 1.0f;
        majorTickLabel.shadowOffset = CGSizeMake(0.0, -1.0);
        majorTickLabel.contentsScale = [[NSScreen mainScreen] backingScaleFactor];
        [_rulerLabelLayers addObject:majorTickLabel];
        [self ensureLayerAttached:majorTickLabel];
        [majorTickLabel release];
    }

    if (_regionBandLayer == nil)
    {
        _regionBandLayer = [[CALayer alloc] init];
        _regionBandLayer.opacity = 1.0f;
        _regionBandLayer.zPosition = 1.0f;
        _regionBandLayer.actions = TimelineLayerDisabledActions();
        _regionBandLayer.cornerRadius = 0.0;
        _regionBandLayer.backgroundColor = [[NSColor colorWithCalibratedRed:0 green:0.40 blue:0.95 alpha:0.40] CGColor];
    }
    
    [self ensureLayerAttached:_regionBandLayer];

#if SMTimelineDebug
     if (_dbugloRulerBandLayer == nil) {
        _dbugloRulerBandLayer = [[CALayer alloc] init];
        _dbugloRulerBandLayer.actions = TimelineLayerDisabledActions();
        _dbugloRulerBandLayer.zPosition = 6.3f;
        _dbugloRulerBandLayer.backgroundColor = nil;
        _dbugloRulerBandLayer.borderWidth = 2.0;
        _dbugloRulerBandLayer.borderColor = [[NSColor redColor] CGColor];
    }
    [self ensureLayerAttached:_dbugloRulerBandLayer];

    if (_dbugloRulerTickLayer == nil) {
        _dbugloRulerTickLayer = [[CALayer alloc] init];
        _dbugloRulerTickLayer.actions = TimelineLayerDisabledActions();
        _dbugloRulerTickLayer.zPosition = 6.4f;
        _dbugloRulerTickLayer.backgroundColor = nil;
        _dbugloRulerTickLayer.borderWidth = 2.0;
        _dbugloRulerTickLayer.borderColor = [[NSColor yellowColor] CGColor];
    }
    [self ensureLayerAttached:_dbugloRulerTickLayer];

    if (_dbugloRegionBandLayer == nil) {
        _dbugloRegionBandLayer = [[CALayer alloc] init];
        _dbugloRegionBandLayer.actions = TimelineLayerDisabledActions();
        _dbugloRegionBandLayer.zPosition = 6.6f;
        _dbugloRegionBandLayer.backgroundColor = nil;
        _dbugloRegionBandLayer.borderWidth = 2.0;
        _dbugloRegionBandLayer.borderColor = [[NSColor blueColor] CGColor];
    }
    [self ensureLayerAttached:_dbugloRegionBandLayer];
#endif
}

- (void)ensureActiveLayersIfNeeded
{
    if (_hostLayer == nil) return;

    if (_playheadLayer == nil) {
        _playheadLayer = [[CALayer alloc] init];
        _playheadLayer.zPosition = 2.0f;
        _playheadLayer.actions = TimelineLayerDisabledActions();
        _playheadLayer.backgroundColor = nil;
        _playheadLayer.borderWidth = 0.0;
        _playheadLayer.borderColor = nil;
    }
    [self ensureLayerAttached:_playheadLayer];

    if (_playheadStemLayer == nil) {
        _playheadStemLayer = [[CALayer alloc] init];
        _playheadStemLayer.actions = TimelineLayerDisabledActions();
        _playheadStemLayer.zPosition = 3.1f;
    }
    [self ensureLayerAttached:_playheadStemLayer];

    if (_playheadCapLayer == nil) {
        _playheadCapLayer = [[CAShapeLayer alloc] init];
        _playheadCapLayer.actions = TimelineLayerDisabledActions();
        _playheadCapLayer.zPosition = 3.0f;
        _playheadCapLayer.fillColor = [[NSColor grayColor] CGColor];
        _playheadCapLayer.opacity = 1.0f;
        _playheadCapLayer.lineWidth = 1.0;
        _playheadCapLayer.strokeColor = [[NSColor colorWithCalibratedWhite:0.0 alpha:0.35] CGColor];
        _playheadCapLayer.lineJoin = kCALineJoinRound;
    }
    [self ensureLayerAttached:_playheadCapLayer];
}

- (void)updatePassiveLayersForBounds:(NSRect)bounds
                              layout:(TimelineLayoutSnapshot)layout
                          usableMovie:(BOOL)usableMovie
{
    [self ensurePassiveLayersIfNeeded];

    if (_hostLayer == nil
        || _backgroundLayer == nil
        || _trackLayer == nil
        || _rulerLayer == nil
        || _rulerDividerLayer == nil
        || _rulerMajorTickLayer == nil
        || _rulerMinorTickLayer == nil
        || _rulerStripeLayer == nil
        || _gridMajorLineLayer == nil
        || _rulerLabelLayers == nil
        || _regionBandLayer == nil)
            return;

    NSRect rulerBandRect = layout.rulerBandRect;
    NSRect regionBandRect = layout.regionBandRect;
    NSRect trackRect = NSMakeRect(NSMinX(regionBandRect),
                                  NSMinY(regionBandRect),
                                  NSWidth(regionBandRect),
                                  NSMaxY(rulerBandRect) - NSMinY(regionBandRect));
    NSRect tickRect = TimelineRulerTickRect(rulerBandRect);
    NSRect labelSafeRect = TimelineRulerLabelSafeRect(rulerBandRect);
    NSRect stripeRect = NSInsetRect(labelSafeRect, -2.0, 0.0);
    NSRect selectionRect = TimelineRegionRectForLayout(layout);
    
    NSColor *disabledBackgroundColor = [NSColor colorWithCalibratedWhite:0.12 alpha:1.0];
    NSColor *backgroundColor = usableMovie
        ? [NSColor colorWithCalibratedWhite:0.14 alpha:1.0]
        : disabledBackgroundColor;
    NSColor *laneTopColor = usableMovie
        ? [NSColor colorWithCalibratedWhite:0.23 alpha:1.0]
        : disabledBackgroundColor;
    NSColor *laneBottomColor = usableMovie
        ? [NSColor colorWithCalibratedWhite:0.16 alpha:1.0]
        : disabledBackgroundColor;
    NSColor *trackBorderColor = usableMovie
        ? [NSColor colorWithCalibratedWhite:0.03 alpha:0.95]
        : [NSColor colorWithCalibratedWhite:0.03 alpha:0.72];
    NSColor *rulerColor = usableMovie
        ? [NSColor colorWithCalibratedWhite:0.21 alpha:1.0]
        : disabledBackgroundColor;
    NSColor *dividerColor = usableMovie
        ? [NSColor colorWithCalibratedWhite:0.0 alpha:0.58]
        : [NSColor colorWithCalibratedWhite:0.0 alpha:0.36];
 
    NSUInteger majorTickCount = TimelineRulerAdaptiveMajorTickCount(layout);
    NSUInteger minorTicksPerMajorInterval = TimelineRulerAdaptiveMinorTickCount(layout, majorTickCount);
    NSRect dividerRect = NSMakeRect(NSMinX(rulerBandRect),
                                    NSMinY(rulerBandRect),
                                    NSWidth(rulerBandRect),
                                    1.0);
    
    CGMutablePathRef majorTickPath = CGPathCreateMutable();
    CGMutablePathRef minorTickPath = CGPathCreateMutable();
    CGMutablePathRef stripePath = CGPathCreateMutable();
    CGMutablePathRef gridMajorPath = CGPathCreateMutable();

    CGFloat majorTickTop = NSMaxY(rulerBandRect) - 0.5;
    CGFloat majorTickBottom = NSMinY(rulerBandRect) + 0.5;
    CGFloat majorContinuationBottom = NSMinY(regionBandRect) + 0.5;
    BOOL drawMajorContinuation = (majorTickBottom > majorContinuationBottom);
    CGFloat minorTickBottom = NSMinY(tickRect) + 0.5;
    CGFloat minorTickRangeHeight = MAX((NSMaxY(tickRect) - 0.5) - minorTickBottom, 1.0);
    CGFloat minorTickHeight = MIN(minorTickRangeHeight - 1.0, MAX(6.0, floor(minorTickRangeHeight * 0.58)));
    CGFloat minorTickTop = minorTickBottom + minorTickHeight;

    for (NSUInteger tickIndex = 0; tickIndex < majorTickCount; tickIndex++)
    {
        NSTimeInterval tickTime = TimelineRulerMajorTickTime(layout, tickIndex, majorTickCount);
        CGFloat tickX = TimelineXPositionForTime(tickTime, layout);
        CGPathMoveToPoint(majorTickPath, NULL, tickX, majorTickTop);
        CGPathAddLineToPoint(majorTickPath, NULL, tickX, majorTickBottom);
      
        if (drawMajorContinuation)
        {
            CGPathMoveToPoint(gridMajorPath, NULL, tickX, majorTickBottom);
            CGPathAddLineToPoint(gridMajorPath, NULL, tickX, majorContinuationBottom);
        }

        if (tickIndex + 1 < majorTickCount)
        {
            NSTimeInterval nextTickTime = TimelineRulerMajorTickTime(layout, tickIndex + 1, majorTickCount);
            for (NSUInteger minorIndex = 1; minorIndex <= minorTicksPerMajorInterval; minorIndex++) {
                CGFloat fraction = (CGFloat)minorIndex / (CGFloat)(minorTicksPerMajorInterval + 1);
                NSTimeInterval minorTickTime = tickTime + ((nextTickTime - tickTime) * fraction);
                CGFloat minorTickX = TimelineXPositionForTime(minorTickTime, layout);
                CGPathMoveToPoint(minorTickPath, NULL, minorTickX, minorTickTop);
                CGPathAddLineToPoint(minorTickPath, NULL, minorTickX, minorTickBottom);
            }
        }
    }

    if (!NSIsEmptyRect(stripeRect))
    {
        CGFloat stripeSpacing = 11.0;
        CGFloat stripeRun = NSHeight(stripeRect);
        
        for (CGFloat stripeX = NSMinX(stripeRect) - stripeRun; stripeX <= NSMaxX(stripeRect) + stripeRun; stripeX += stripeSpacing)
        {
            CGPathMoveToPoint(stripePath, NULL, stripeX, NSMinY(stripeRect));
            CGPathAddLineToPoint(stripePath, NULL, stripeX + stripeRun, NSMaxY(stripeRect));
        }
    }

    [CATransaction begin];
    [CATransaction setDisableActions:YES];

    _backgroundLayer.frame = NSRectToCGRect(bounds);
    _backgroundLayer.backgroundColor = [backgroundColor CGColor];

    _trackLayer.frame = NSRectToCGRect(trackRect);
    _trackLayer.borderColor = [trackBorderColor CGColor];
    _trackLayer.colors = [NSArray arrayWithObjects:(id)[laneTopColor CGColor], (id)[laneBottomColor CGColor], nil];

    _rulerLayer.hidden = NSIsEmptyRect(rulerBandRect);
    _rulerLayer.frame = NSRectToCGRect(rulerBandRect);
    _rulerLayer.backgroundColor = [rulerColor CGColor];

    _rulerDividerLayer.hidden = NSIsEmptyRect(rulerBandRect);
    _rulerDividerLayer.frame = NSRectToCGRect(dividerRect);
    _rulerDividerLayer.backgroundColor = [dividerColor CGColor];

    _rulerMajorTickLayer.hidden = NSIsEmptyRect(rulerBandRect);
    _rulerMajorTickLayer.frame = NSRectToCGRect(bounds);
    _rulerMajorTickLayer.path = majorTickPath;
    _rulerMajorTickLayer.strokeColor = [[NSColor colorWithCalibratedWhite:0.86 alpha:(usableMovie ? 0.82 : 0.50)] CGColor];

    _rulerMinorTickLayer.hidden = NSIsEmptyRect(rulerBandRect);
    _rulerMinorTickLayer.frame = NSRectToCGRect(bounds);
    _rulerMinorTickLayer.path = minorTickPath;
    _rulerMinorTickLayer.strokeColor = [[NSColor colorWithCalibratedWhite:0.84 alpha:(usableMovie ? 0.36 : 0.20)]  CGColor];

    _rulerStripeLayer.hidden = NSIsEmptyRect(stripeRect);
    _rulerStripeLayer.frame = NSRectToCGRect(bounds);
    _rulerStripeLayer.path = stripePath;
    _rulerStripeLayer.strokeColor = [[NSColor colorWithCalibratedWhite:0.10 alpha:(usableMovie ? 0.36 : 0.20)]  CGColor];

    _gridMajorLineLayer.hidden = (NSIsEmptyRect(trackRect) || !drawMajorContinuation);
    _gridMajorLineLayer.frame = NSRectToCGRect(bounds);
    _gridMajorLineLayer.path = gridMajorPath;
    _gridMajorLineLayer.strokeColor = [[NSColor colorWithCalibratedWhite:0.58 alpha:(usableMovie ? 0.44 : 0.24)] CGColor];

    const CGFloat labelWidth = 66.0;
    const CGFloat labelHeight = 14.0;
    for (NSUInteger tickIndex = 0;tickIndex < [_rulerLabelLayers count];tickIndex++)
    {
        CATextLayer *majorTickLabel = [_rulerLabelLayers objectAtIndex:tickIndex];
        [self ensureLayerAttached:majorTickLabel];
        BOOL shouldHideLabel = (!usableMovie
                                || tickIndex + 1 >= majorTickCount
                                || NSIsEmptyRect(rulerBandRect));
        [majorTickLabel setHidden:shouldHideLabel];
       
        if (shouldHideLabel)
            continue;

        NSTimeInterval tickTime = TimelineRulerMajorTickTime(layout, tickIndex, majorTickCount);
        CGFloat tickX = TimelineXPositionForTime(tickTime, layout);
        CGFloat labelX = tickX + 6.0;
        CGFloat maxLabelX = NSMaxX(labelSafeRect) - labelWidth;
        labelX = MIN(labelX, maxLabelX);
        labelX = MAX(labelX, NSMinX(labelSafeRect));
        NSRect labelRect = NSMakeRect(labelX,
                                      NSMidY(labelSafeRect) - (labelHeight / 2.0),
                                      labelWidth,
                                      labelHeight);
        [majorTickLabel setFrame:NSRectToCGRect(labelRect)];

        NSInteger hours = (NSInteger)(tickTime / 3600.0);
        NSInteger minutes = (NSInteger)((tickTime / 60.0)) % 60;
        NSInteger seconds = (NSInteger)tickTime % 60;

        [majorTickLabel setString:[NSString stringWithFormat:@"%02ld:%02ld:%02ld",
                                    (long)hours, (long)minutes, (long)seconds]];
    }

    _regionBandLayer.hidden = (!usableMovie || NSWidth(selectionRect) <= 0.0);
    _regionBandLayer.frame = NSRectToCGRect(selectionRect);

#if SMTimelineDebug
    ConfigureDBUGBandLayer(_dbugloRulerBandLayer, rulerBandRect);
    ConfigureDBUGBandLayer(_dbugloRulerTickLayer, tickRect);
    ConfigureDBUGBandLayer(_dbugloRegionBandLayer, regionBandRect);
#endif

    [CATransaction commit];

    CGPathRelease(majorTickPath);
    CGPathRelease(minorTickPath);
    CGPathRelease(stripePath);
    CGPathRelease(gridMajorPath);
}

- (void)updatePlayheadLayersForLayout:(TimelineLayoutSnapshot)layout
                      playheadDragging:(BOOL)playheadDragging
                           usableMovie:(BOOL)usableMovie
{
    [self ensureActiveLayersIfNeeded];

    if (_playheadLayer == nil || _playheadStemLayer == nil || _playheadCapLayer == nil)
        return;

    NSRect capRect = TimelinePlayheadCapRect(layout);
    NSRect stemRect = TimelinePlayheadStemRect(layout);
    NSRect visualRect = NSUnionRect(capRect, stemRect);
    BOOL shouldHide = (!usableMovie || NSIsEmptyRect(visualRect));
    NSColor *stemColor = playheadDragging
        ? [NSColor colorWithCalibratedRed:0.98 green:0.05 blue:0.03 alpha:0.82]
        : [NSColor colorWithCalibratedRed:0.92 green:0.03 blue:0.02 alpha:0.68];

    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    [_playheadLayer setHidden:shouldHide];
    if (shouldHide) {
        [_playheadStemLayer setHidden:YES];
        [_playheadCapLayer setHidden:YES];
        [_playheadCapLayer setPath:nil];
        [CATransaction commit];
        return;
    }

    CGPathRef capPath = TimelineCreatePlayheadCapPath(capRect.size);
    [_playheadLayer setFrame:NSRectToCGRect(visualRect)];
    [_playheadStemLayer setHidden:NSIsEmptyRect(stemRect)];
    [_playheadStemLayer setFrame:NSRectToCGRect(stemRect)];
    [_playheadStemLayer setBackgroundColor:[stemColor CGColor]];
    [_playheadCapLayer setHidden:NSIsEmptyRect(capRect)];
    [_playheadCapLayer setFrame:NSRectToCGRect(capRect)];
    [_playheadCapLayer setPath:capPath];
    [CATransaction commit];
    if (capPath != NULL) {
        CGPathRelease(capPath);
    }
}

- (NSString *)playheadLayerDebugString
{
    NSString *playheadFrame = (_playheadLayer != nil) ? NSStringFromRect(NSRectFromCGRect(_playheadLayer.frame)) : @"(nil)";
    NSString *stemFrame = (_playheadStemLayer != nil) ? NSStringFromRect(NSRectFromCGRect(_playheadStemLayer.frame)) : @"(nil)";
    NSString *capFrame = (_playheadCapLayer != nil) ? NSStringFromRect(NSRectFromCGRect(_playheadCapLayer.frame)) : @"(nil)";
    return [NSString stringWithFormat:@"playheadHidden=%d playheadFrame=%@ stemHidden=%d stemFrame=%@ capHidden=%d capFrame=%@",
            (_playheadLayer != nil ? _playheadLayer.hidden : YES),
            playheadFrame,
            (_playheadStemLayer != nil ? _playheadStemLayer.hidden : YES),
            stemFrame,
            (_playheadCapLayer != nil ? _playheadCapLayer.hidden : YES),
            capFrame];
}

@end

