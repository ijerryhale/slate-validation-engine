//
//  ChapterViewController.h
//  Slate
//
//  Created by Jerry Hale on 5/6/26.
//  Copyright (c) 2026 Jerry Hale. All rights reserved.
//
//  Proprietary and confidential.
//  This file is part of Slate and is not open source software.
//
//  No license is granted to copy, modify, distribute, sublicense, or use this
//  source code except under a written agreement with the copyright holder.
//  Unauthorized use, disclosure, reproduction, or distribution is prohibited.
//

@class PlayerView;
@class UtilReadinessRailPresenter;

@class WorkspaceWindowController;

@interface ChapterViewController : NSViewController <NSTableViewDataSource, NSTableViewDelegate, NSTextViewDelegate>
{
    // Live movie surface.
    PlayerView                  *_playerView;
    NSTableView                 *_tableView;

    // Readiness findings for this review.
    NSArray                     *_canonicalValidationFindings;

    // Inspector controls and code-owned rails.
    NSButton                    *_jumpToImgTC;
    NSPopUpButton               *_cropModePopup;
    NSTextField                 *_inspectorSectionLabel;
    UtilReadinessRailPresenter  *_readinessPresenter;
    NSBox                       *_inspectorGroupBox;
    NSTextField                 *_tableEmptyStateLabel;

    BOOL                        _hasPackageContext;
    BOOL                        _isObservingHasMovie;
    BOOL                        _suppressChapterSelectionJump;
}

#pragma mark - View Surface
@property (nonatomic, assign) WorkspaceWindowController *workspaceController;
@property (nonatomic, assign) PlayerView   *playerView;

#pragma mark - Validation
-(BOOL)hasInvalidImageFlags;
-(NSInteger)firstInvalidImageRowIndex;
-(void)applyCanonicalValidationFindings:(NSArray *)findings;
-(NSArray *)canonicalValidationFindings;
-(NSArray *)validationObservedChapterRows;

#pragma mark - Package Input
-(void)applyChapterSnapshot:(NSDictionary *)chapterSnapshot;
-(NSArray *)chapterInspectorDetailRows;

#pragma mark - Chapter Commands
-(IBAction)grabChapterImage:(id)sender;

#pragma mark - Layout and Probe
-(void)applyWorkspaceLayoutForWidth:(CGFloat)workspaceWidth;
- (NSDictionary *)modeSwitchContextSnapshot;
- (NSDictionary *)layoutProbeSnapshot;
- (void)restoreModeSwitchContextSnapshot:(NSDictionary *)snapshot;
- (NSView *)preferredModeFirstResponderView;
- (void)syncQuadrantBackgroundToPlayerView;

@end
