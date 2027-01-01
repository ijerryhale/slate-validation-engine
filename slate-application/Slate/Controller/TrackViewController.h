//
//  TrackViewController.h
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

@class UtilReadinessRailPresenter;
@class WorkspaceWindowController;

@interface TrackViewController : NSViewController <NSTableViewDelegate, NSTextViewDelegate>
{
    // Ordered track rows for the current in-memory session.
    NSMutableArray              *_sessionTrackItems;
    NSArray                     *_canonicalValidationFindings;

    NSTableView             *_tracks;

    // Dynamic inspector rail.
    NSScrollView            *_trackInspectorDetailsScrollView;
    NSTextView              *_trackInspectorDetailsTextView;
    NSView                  *_trackInspectorSurface;
    NSSlider                *_gainSlider;
    NSTextField             *_gainLabel;
    NSTextField             *_gainMinLabel;
    NSTextField             *_gainMidLabel;
    NSTextField             *_gainMaxLabel;
    
    // Code-owned headers, groups, and readiness rail.
    NSTextField             *_advancedSectionLabel;
    NSBox                   *_advancedGroupBox;
    UtilReadinessRailPresenter *_readinessPresenter;
    NSButton                *_trackInspectorCopyButton;
}

#pragma mark - View Surface
@property (nonatomic, assign) WorkspaceWindowController *workspaceController;
@property (assign) NSTableView              *tracks;

#pragma mark - Validation
-(void)applyCanonicalValidationFindings:(NSArray *)findings;
-(NSArray *)canonicalValidationFindings;
-(NSArray *)validationObservedTrackRows;

#pragma mark - Track Readiness Queries
-(BOOL)hasPrimaryVideoTrack;
-(BOOL)hasPrimaryAudioTrack;
-(NSInteger)firstAudioTrackRowWithUnknownLanguage;
-(NSUInteger)unknownLanguageAudioTrackCount;
-(NSInteger)firstAudioTrackRowWithUnresolvedChannelLayout;
-(NSUInteger)unresolvedChannelLayoutAudioTrackCount;
-(NSInteger)firstAudioTrackRowWithGenericChannelAssignments;
-(NSUInteger)genericChannelAssignmentAudioTrackCount;
-(NSInteger)firstReferenceAudioTrackRowWithUnresolvedSource;
-(NSUInteger)unresolvedSourceReferenceAudioTrackCount;
-(NSInteger)firstReferenceTrackRowWithUnknownLanguage;
-(NSUInteger)unknownLanguageReferenceTrackCount;
-(NSString *)referenceTrackTypeLabelForRow:(NSInteger)row;
-(NSInteger)firstTextTrackRowWithUnknownLanguage;
-(NSInteger)firstTextTrackRowWithUnresolvedRole;
-(NSString *)textTrackRoleLabelForRow:(NSInteger)row;
-(NSUInteger)unknownLanguageTextTrackCount;
-(NSUInteger)unresolvedRoleTextTrackCount;

#pragma mark - Layout and Probe
-(void)refreshTrackData;
-(void)refreshSessionTrackRows;
- (void)refreshInspectorGainControls;
-(void)applyWorkspaceLayoutForWidth:(CGFloat)workspaceWidth;
- (NSArray *)trackMovieInspectorDetailRows;
- (NSDictionary *)modeSwitchContextSnapshot;
- (NSDictionary *)layoutProbeSnapshot;
- (void)restoreModeSwitchContextSnapshot:(NSDictionary *)snapshot;
- (NSView *)preferredModeFirstResponderView;

#pragma mark - Playback and Session References
-(void)setMovieGain:(float)value;
-(IBAction)inspectorGainSliderChanged:(NSSlider *)sender;
-(void)createReferenceTrack:(NSArray *)items;
- (BOOL)canReloadSelectedReferenceTrack;
- (void)reloadSelectedReferenceTrack;
-(BOOL)canDeleteSelectedTrack;
-(IBAction)deleteSelectedTrack:(id)sender;

@end
