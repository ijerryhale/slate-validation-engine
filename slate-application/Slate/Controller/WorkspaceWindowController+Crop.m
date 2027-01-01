//
//  WorkspaceWindowController+Crop.m
//  Slate
//
//  Copyright (c) 2026 Jerry Hale. All rights reserved.

#import "WorkspaceWindowController+Crop.h"
#import "WorkspaceWindowController+Status.h"

#import "DictionaryKeys.h"
#import "PlayerView.h"
#import "Runtime/SlatePackageContextContract.h"

static NSString * const SMCropUsesSourcePixelsDefaultsKey = @"SMCropUsesSourcePixels";

typedef NS_ENUM(NSInteger, SMCropMode) {
    SMCropModeOff,
    SMCropModePoints,
    SMCropModePixels,
};

static CGRect SMOverlayRectFromSourceMargins(SMCropMargins margins, CGRect displayedMovieRect, CGSize naturalSize)
{
    if (CGRectIsEmpty(displayedMovieRect) || naturalSize.width <= 0.0 || naturalSize.height <= 0.0) {
        return displayedMovieRect;
    }

    SMCropMargins clampedMargins = SMCropMarginsClamp(margins, naturalSize);
    CGFloat scaleX = CGRectGetWidth(displayedMovieRect) / naturalSize.width;
    CGFloat scaleY = CGRectGetHeight(displayedMovieRect) / naturalSize.height;

    return CGRectMake(CGRectGetMinX(displayedMovieRect) + (clampedMargins.left * scaleX),
                      CGRectGetMinY(displayedMovieRect) + (clampedMargins.top * scaleY),
                      MAX(0.0, CGRectGetWidth(displayedMovieRect) - ((clampedMargins.left + clampedMargins.right) * scaleX)),
                      MAX(0.0, CGRectGetHeight(displayedMovieRect) - ((clampedMargins.top + clampedMargins.bottom) * scaleY)));
}

@implementation WorkspaceWindowController (Crop)

- (void)configureCropModeControl
{
    _cropUsesSourcePixels = [[NSUserDefaults standardUserDefaults] boolForKey:SMCropUsesSourcePixelsDefaultsKey];
    [_cropModeControl setAccessibilityLabel:@"Crop mode"];
    [_cropModeControl setImageScaling:NSImageScaleProportionallyDown forSegment:SMCropModeOff];
    [_cropModeControl setToolTip:@"Turn crop overlay off" forSegment:SMCropModeOff];
    [_cropModeControl setToolTip:@"Crop in on-screen points" forSegment:SMCropModePoints];
    [_cropModeControl setToolTip:@"Crop in source pixels" forSegment:SMCropModePixels];
}

- (IBAction)selectCropMode:(NSSegmentedControl *)sender
{
    NSInteger mode = sender.selectedSegment;
    if (!_playerView.movie || mode < SMCropModeOff || mode > SMCropModePixels) {
        [self refreshCropValues:nil];
        return;
    }

    NSResponder *firstResponder = self.window.firstResponder;
    if ([firstResponder isKindOfClass:[NSText class]] && [(NSText *)firstResponder isFieldEditor]
        && ![self.window makeFirstResponder:nil]) {
        [self refreshCropValues:nil];
        return;
    }

    if (mode == SMCropModeOff) {
        [_playerView deleteCropRect];
    } else {
        _cropUsesSourcePixels = mode == SMCropModePixels;
        [[NSUserDefaults standardUserDefaults] setBool:_cropUsesSourcePixels forKey:SMCropUsesSourcePixelsDefaultsKey];
        [_playerView createCropRect];
    }
    [self refreshCropValues:nil];
}

- (SMCropMargins)currentOverlayCropMargins
{
    if (_playerView.cropLayer) {
        return SMCropMarginsSnapToEven([_playerView sourceCropMarginsFromOverlay], NSSizeToCGSize([[_movie attributeForKey:SMMovieNaturalSizeAttribute] sizeValue]));
    }

    return SMCropMarginsZero();
}

- (void)showCropOverlayWithSourceMargins:(SMCropMargins)margins
{
    [_playerView createCropRect];
    CGRect overlayRect = SMOverlayRectFromSourceMargins(margins,
                                                        NSRectToCGRect(_playerView.movieBounds),
                                                        NSSizeToCGSize([[_movie attributeForKey:SMMovieNaturalSizeAttribute] sizeValue]));
    [_playerView setCropRect:overlayRect];
    [self refreshCropValues:nil];
}

- (void)restoreCropOverlayFromPackageContextIfPossible:(NSDictionary *)packageContext
{
    NSDictionary *primaryAVAsset = [packageContext objectForKey:SlatePackageContextKeyPrimaryAsset];
    if (![primaryAVAsset isKindOfClass:[NSDictionary class]]) {
        return;
    }

    SMCropMargins margins = SMCropMarginsMake([[primaryAVAsset objectForKey:SlatePackageContextPrimaryAssetKeyCropLeft] floatValue],
                                              [[primaryAVAsset objectForKey:SlatePackageContextPrimaryAssetKeyCropTop] floatValue],
                                              [[primaryAVAsset objectForKey:SlatePackageContextPrimaryAssetKeyCropRight] floatValue],
                                              [[primaryAVAsset objectForKey:SlatePackageContextPrimaryAssetKeyCropBottom] floatValue]);
    margins = SMCropMarginsClamp(margins, NSSizeToCGSize([[_movie attributeForKey:SMMovieNaturalSizeAttribute] sizeValue]));

    BOOL hasCrop = !SMCropMarginsEqualToMargins(margins, SMCropMarginsZero());
    if (!hasCrop) {
        if (_playerView.cropLayer) {
            [_playerView deleteCropRect];
        }
        [self refreshCropValues:nil];
        return;
    }

    [self showCropOverlayWithSourceMargins:margins];
}

- (void)refreshCropValuesAfterEditingField:(NSTextField *)finishedField
{
    CGSize naturalSize = NSSizeToCGSize([self naturalSize]);
    CGRect displayedMovieRect = NSRectToCGRect(_playerView.movieBounds);
    BOOL editable = _playerView.cropLayer && _playerView.movie
        && naturalSize.width > 0.0 && naturalSize.height > 0.0
        && !CGRectIsEmpty(displayedMovieRect);
    SMCropMargins margins = SMCropMarginsZero();
    CGSize cropSize = CGSizeZero;
    if (editable) {
        margins = [_playerView sourceCropMarginsFromOverlay];
        if (_cropUsesSourcePixels) {
            cropSize = SMCropRectFromMargins(margins, naturalSize).size;
        } else {
            CGRect displayedCropRect = SMOverlayRectFromSourceMargins(margins, displayedMovieRect, naturalSize);
            margins = SMCropMarginsFromOverlayRect(displayedCropRect, displayedMovieRect, displayedMovieRect.size);
            cropSize = displayedCropRect.size;
        }
    } else {
        _changedCropField = nil;
    }

    SMCropMode mode = SMCropModeOff;
    if (_playerView.cropLayer && _playerView.movie) {
        mode = _cropUsesSourcePixels ? SMCropModePixels : SMCropModePoints;
    }
    if (_cropModeControl.selectedSegment != mode) {
        _cropModeControl.selectedSegment = mode;
    }

    NSTextField *fields[] = { _rawCropLeft, _rawCropTop, _rawCropRght, _rawCropBtm, _cropWidth, _cropHeight };
    CGFloat values[] = { margins.left, margins.top, margins.right, margins.bottom, cropSize.width, cropSize.height };
    NSString *unitsToolTip = _cropUsesSourcePixels ? @"Measured in source pixels"
                                                   : @"Measured in points at the current video display size";
    NSResponder *firstResponder = [self.window firstResponder];
    BOOL returnFocusToCropControl = NO;

    for (NSUInteger index = 0; index < sizeof(fields) / sizeof(fields[0]); index++) {
        NSTextField *field = fields[index];
        if (field == nil) {
            continue;
        }

        if (field.enabled != editable) {
            if (!editable) {
                NSText *editor = [field currentEditor];
                if (firstResponder == field || (editor && firstResponder == editor)) {
                    returnFocusToCropControl = YES;
                }
                [field abortEditing];
            }
            field.enabled = editable;
        }

        if (editable && ![field.toolTip isEqualToString:unitsToolTip]) {
            field.toolTip = unitsToolTip;
        }
        if (field == finishedField || [field currentEditor] == nil) {
            NSString *displayValue = [NSString stringWithFormat:@"%.0f", values[index]];
            if (![field.stringValue isEqualToString:displayValue]) {
                field.stringValue = displayValue;
            }
        }
    }

    if (returnFocusToCropControl) {
        if (!_cropModeControl.enabled || ![self.window makeFirstResponder:_cropModeControl]) {
            [self.window makeFirstResponder:nil];
        }
    }
}

- (void)refreshCropValues:(NSNotification *)notif
{
    #pragma unused (notif)
    [self refreshCropValuesAfterEditingField:nil];
}

- (void)applyCropValueFromField:(NSTextField *)field
{
    NSScanner *scanner = [NSScanner scannerWithString:field.stringValue];
    long long value;
    if (![scanner scanLongLong:&value] || !scanner.isAtEnd) {
        return;
    }

    CGSize naturalSize = NSSizeToCGSize([self naturalSize]);
    CGRect displayedMovieRect = NSRectToCGRect(_playerView.movieBounds);
    if (CGRectIsEmpty(displayedMovieRect) || naturalSize.width <= 0.0 || naturalSize.height <= 0.0) {
        return;
    }

    CGFloat pixels = value;
    if (!_cropUsesSourcePixels) {
        BOOL horizontal = field == _rawCropLeft || field == _rawCropRght || field == _cropWidth;
        pixels *= horizontal ? naturalSize.width / CGRectGetWidth(displayedMovieRect)
                             : naturalSize.height / CGRectGetHeight(displayedMovieRect);
    }
    CGSize minimumSize = [_playerView minimumSourceCropSize];
    SMCropMargins margins = [_playerView sourceCropMarginsFromOverlay];
    if (field == _rawCropLeft) {
        margins.left = SMCropClamp(pixels, 0.0, MAX(0.0, naturalSize.width - margins.right - minimumSize.width));
    } else if (field == _rawCropTop) {
        margins.top = SMCropClamp(pixels, 0.0, MAX(0.0, naturalSize.height - margins.bottom - minimumSize.height));
    } else if (field == _rawCropRght) {
        margins.right = SMCropClamp(pixels, 0.0, MAX(0.0, naturalSize.width - margins.left - minimumSize.width));
    } else if (field == _rawCropBtm) {
        margins.bottom = SMCropClamp(pixels, 0.0, MAX(0.0, naturalSize.height - margins.top - minimumSize.height));
    } else if (field == _cropWidth) {
        margins.right = MAX(0.0, naturalSize.width - margins.left - MAX(minimumSize.width, pixels));
    } else if (field == _cropHeight) {
        margins.bottom = MAX(0.0, naturalSize.height - margins.top - MAX(minimumSize.height, pixels));
    }

    [_playerView setCropRect:SMOverlayRectFromSourceMargins(margins, displayedMovieRect, naturalSize)];
}

- (void)controlTextDidChange:(NSNotification *)notification
{
    _changedCropField = [notification object];
}

- (void)controlTextDidEndEditing:(NSNotification *)notification
{
    NSTextField *field = [notification object];
    BOOL changed = field == _changedCropField;
    _changedCropField = nil;
    if (!field.enabled || !_playerView.cropLayer || !_playerView.movie) {
        return;
    }

    NSInteger movement = [notification.userInfo[NSTextMovementUserInfoKey] integerValue];
    if (changed && movement != NSTextMovementCancel) {
        [self applyCropValueFromField:field];
    }
    [self refreshCropValuesAfterEditingField:field];
}

@end
