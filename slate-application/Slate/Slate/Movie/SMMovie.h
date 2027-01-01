//
//  SMMovie.h
//  Slate
//
//  Created by Jerry Hale on 3/20/26.
//  Copyright (c) 2026 Jerry Hale. All rights reserved.
//
//  Proprietary and confidential.
//  This file is part of Slate and is not open source software.
//
//  No license is granted to copy, modify, distribute, sublicense, or use this
//  source code except under a written agreement with the copyright holder.
//  Unauthorized use, disclosure, reproduction, or distribution is prohibited.
//

#import <Cocoa/Cocoa.h>
#import <AVFoundation/AVFoundation.h>

typedef struct SMTime {
    long long timeValue;
    long timeScale;
    long flags;
    long long timeEpoch;
} SMTime;

typedef struct SMTimeRange {
    SMTime time;
    SMTime duration;
} SMTimeRange;

typedef void *Movie;
typedef void *Track;
typedef void *Media;
typedef void *UserData;

typedef struct TimeCodeTime {
    short hours;
    short minutes;
    short seconds;
    short frames;
} TimeCodeTime;

typedef struct TimeCodeDef {
    long flags;
} TimeCodeDef;

typedef struct TimeCodeRecord {
    TimeCodeTime t;
} TimeCodeRecord;

typedef int SMPropertyClass;
typedef int SMPropertyID;
typedef void (*SMMoviePropertyListenerUPP)(Movie movie, SMPropertyClass propertyClass, SMPropertyID propertyID, id observer);

typedef NS_ENUM(NSInteger, SMMovieOperationPhase) {
    SMMovieOperationBeginPhase = 0,
    SMMovieOperationUpdatePercentPhase = 1,
    SMMovieOperationEndPhase = 2
};

extern const SMTime SMZeroTime;

extern NSString * const SMMovieNaturalSizeAttribute;
extern NSString * const SMMovieDisplayNameAttribute;
extern NSString * const SMMovieLoadStateAttribute;
extern NSString * const SMMovieFileNameAttribute;
extern NSString * const SMMovieOpenAsyncOKAttribute;
extern NSString * const SMMovieDontInteractWithUserAttribute;
extern NSString * const SMTrackMediaTypeAttribute;
extern NSString * const SMTrackIDAttribute;
extern NSString * const SMTrackDisplayNameAttribute;
extern NSString * const SMTrackFormatSummaryAttribute;
extern NSString * const SMTrackLanguageAttribute;

extern NSString * const SMMediaDurationAttribute;
extern NSString * const SMMediaSampleCountAttribute;
extern NSString * const SMMediaCharacteristicHasVideoFrameRate;

extern NSString * const SMMediaTypeVideo;
extern NSString * const SMMediaTypeSound;
extern NSString * const SMMediaTypeText;
extern NSString * const SMMediaTypeSubtitle;
extern NSString * const SMMediaTypeClosedCaption;
extern NSString * const SMMediaTypeTimeCode;

extern NSString * const SMMovieDidEndNotification;
extern NSInteger const SMMovieLoadStateComplete;
extern NSString * const SMMovieApertureModeClean;
extern NSString * const SMMovieApertureModeProduction;
extern NSString * const SMMovieApertureModeEncodedPixels;
SMTime SMMakeTime(long long timeValue, long timeScale);
SMTime SMMakeTimeWithTimeInterval(NSTimeInterval timeInterval);
SMTime SMMakeTimeScaled(SMTime time, long newScale);
SMTime SMTimeDecrement(SMTime lhs, SMTime rhs);
SMTimeRange SMMakeTimeRange(SMTime time, SMTime duration);
NSComparisonResult SMTimeCompare(SMTime lhs, SMTime rhs);
BOOL SMGetTimeInterval(SMTime time, NSTimeInterval *timeInterval);

@interface NSValue (SMTimeValue)
+ (NSValue *)valueWithSMTime:(SMTime)time;
- (SMTime)SMTimeValue;
@end

@interface SMMedia : NSObject
{
    AVAssetTrack *_assetTrack;
    NSMutableDictionary *_attributes;
    long _movieTimeScale;
}

- (instancetype)initWithAssetTrack:(AVAssetTrack *)assetTrack;
- (instancetype)initWithAssetTrack:(AVAssetTrack *)assetTrack movieTimeScale:(long)movieTimeScale;
- (instancetype)initWithAttributes:(NSDictionary *)attributes;
- (id)attributeForKey:(NSString *)key;
- (BOOL)hasCharacteristic:(NSString *)characteristic;
- (SMTime)mediaTime:(SMTime)time;
- (OSType)sampleFormatAtIndex:(long)sampleIndex;
@end

@class SMMovie;

@interface SMTrack : NSObject
{
    SMMovie *_movie;
    AVAssetTrack *_assetTrack;
    NSMutableDictionary *_attributes;
}

- (instancetype)initWithAssetTrack:(AVAssetTrack *)assetTrack movie:(SMMovie *)movie;
- (instancetype)initSyntheticTrackWithMovie:(SMMovie *)movie attributes:(NSDictionary *)attributes mediaAttributes:(NSDictionary *)mediaAttributes;
- (AVAssetTrack *)assetTrack;
- (SMMedia *)media;
- (id)attributeForKey:(NSString *)key;
- (void)setAttribute:(id)value forKey:(NSString *)key;
- (NSSize)apertureModeDimensionsForMode:(NSString *)mode;
- (NSArray *)videoInspectorDetailPairs;
- (SMMovie *)movie;
- (SMTime)timeRange;
- (SMTime)startTime;
- (long)trackID;
// Stable within the owning movie's session. Returns zero for other tracks.
- (NSUInteger)subtitleSidecarID;
- (BOOL)isEnabled;
- (void)setEnabled:(BOOL)enabled;
- (BOOL)isMutedForPlayback;
- (void)setMutedForPlayback:(BOOL)muted;
- (float)audioGain;
- (void)setAudioGain:(float)audioGain;
- (NSTimeInterval)displayDurationSeconds;
// The track's TTML/iTT region and document layout, if available.
- (NSDictionary *)subtitleLayoutInventory;
// Returns active subtitle sidecar cue copies for the requested time. Cues use
// the shared line/begin/end contract and may retain richer text-run or TTML
// region metadata from their source payload.
- (NSArray *)subtitleDisplayItemsAtTime:(SMTime)time;
@end

@interface SMMovie : NSObject
{
    NSURL *_URL;
    AVMovie *_movie;
    AVPlayerItem *_playerItem;
    AVPlayer *_player;
    NSMutableDictionary *_movieAttributes;
    NSMutableDictionary *_trackAttributes;
    NSUInteger _lastSubtitleSidecarID;
}

+ (SMMovie *)movie;
+ (SMMovie *)movieWithFile:(NSString *)file error:(NSError **)error;
+ (SMMovie *)movieWithAttributes:(NSDictionary *)attributes error:(NSError **)error;
- (instancetype)initWithURL:(NSURL *)url error:(NSError **)error;
- (AVPlayer *)player;
- (AVPlayerItem *)playerItem;
- (NSURL *)URL;
- (id)attributeForKey:(NSString *)key;
- (NSArray *)tracks;
- (NSArray *)tracksOfMediaType:(NSString *)mediaType;
- (void)setCurrentTime:(SMTime)time;
- (void)setCurrentTime:(SMTime)time tolerance:(SMTime)tolerance;
- (SMTime)currentTime;
// Returns the playback position in the movie's timeScale, as used by setCurrentTimeValue:.
- (long long)currentTimeValue;
- (SMTime)duration;
- (long long)durationTimeValue;
- (TimeScale)timeScale;
- (void)setCurrentTimeValue:(long long)timeValue;
- (SMTime)startTime;
- (SMTimeRange)timeRange;
- (NSString *)timeCodeStringForTime:(SMTime)time;
- (NSString *)timeCodeStringForTimeValue:(long long)timeValue;
- (NSString *)currentTimeCodeString;

- (void)gotoBeginning;
- (void)stepBackward;
- (void)play;
- (void)stop;
- (void)stepForward;

- (float)rate;
- (void)setRate:(float)rate;

- (float)volume;
- (void)setVolume:(float)volume;

- (float)audioGain;
- (void)setAudioGain:(float)audioGain;

- (void)removeReferenceTrack:(SMTrack *)track;
- (NSData *)coverArt;
- (AVAssetImageGenerator *)frameImageGeneratorWithExactTiming:(BOOL)exactTiming;
- (NSImage *)currentFrameImage;
- (NSImage *)frameImageAtTimeValue:(long long)timeValue;
- (SMTrack *)trackByID:(long)tid;
@end

@class SMPlaybackReferenceAudio;

@interface SMMovie (PlaybackSupport)
- (void)addPlaybackReferenceAudioTrack:(SMTrack *)track;
- (NSArray *)addPlaybackReferenceAudioTracksFromURL:(NSURL *)url error:(NSError **)error;
- (BOOL)reloadPlaybackReferenceAudioTrack:(SMTrack *)track error:(NSError **)error;
// Playback-only audio references stay outside the source movie's embedded tracks.
- (NSArray *)playbackReferenceAudioTracks;
// Capture on the playback thread before dispatching the snippet export.
- (NSArray<SMPlaybackReferenceAudio *> *)referenceAudioForSnippetWithError:(NSError **)error;
@end

@interface SMMovie (SessionReferenceSupport)
// Returns all in-memory audio and subtitle references in their session import order.
- (NSArray *)sessionReferenceTracks;
@end

@interface SMMovie (ExportSupport)
- (BOOL)exportEmbeddedSnippetToURL:(NSURL *)url timeRange:(CMTimeRange)range error:(NSError **)error;
- (BOOL)exportSnippetToURL:(NSURL *)url
                timeRange:(CMTimeRange)range
           referenceAudio:(NSArray<SMPlaybackReferenceAudio *> *)referenceAudio
                    error:(NSError **)error;
- (BOOL)exportSnippetToURL:(NSURL *)url
                timeRange:(CMTimeRange)range
           referenceAudio:(NSArray<SMPlaybackReferenceAudio *> *)referenceAudio
          subtitleSidecars:(NSArray<SMTrack *> *)subtitleSidecars
               pictureSize:(NSSize)pictureSize
                    error:(NSError **)error;
// A caller requesting cancellation must synchronize on progress when checking
// isCancellable and calling cancel. Publication makes the progress noncancellable.
- (BOOL)exportSnippetToURL:(NSURL *)url
                timeRange:(CMTimeRange)range
           referenceAudio:(NSArray<SMPlaybackReferenceAudio *> *)referenceAudio
         subtitleSidecars:(NSArray<SMTrack *> *)subtitleSidecars
              pictureSize:(NSSize)pictureSize
                 progress:(NSProgress *)progress
                    error:(NSError **)error;
- (NSTask *)trailerExportTaskToURL:(NSURL *)url fileType:(AVFileType)fileType timeRange:(SMTimeRange)range error:(NSError **)error;
- (AVAssetExportSession *)exportSessionToURL:(NSURL *)url fileType:(AVFileType)fileType timeRange:(SMTimeRange)range error:(NSError **)error;
@end

@interface SMMovie (SubtitleSupport)
// Subtitle sidecars are synthetic, session-only reference tracks; importing
// or removing them does not write subtitle data into the source movie.
- (NSArray *)subtitleSidecarTracks;
// Capture the enabled tracks and current visibility on the playback thread.
- (NSArray<SMTrack *> *)subtitleSidecarsForSnippetShowingSubtitles:(BOOL)subtitles closedCaptions:(BOOL)closedCaptions;
- (NSArray *)subtitleDiagnosticsForSidecarTrack:(SMTrack *)track;
- (SMTrack *)reloadSubtitleReferenceTrack:(SMTrack *)track error:(NSError **)error diagnostics:(NSArray **)diagnostics;
// Uses the standardized absolute source URL identity. Any imported channel
// from an SCC source counts as that source already being present.
- (BOOL)hasSubtitleSidecarTrackForSourceURL:(NSURL *)sourceURL;
// displayItems contains normalized subtitle cue dictionaries. sourceURL is
// used for session identity and duplicate-import detection.
- (SMTrack *)addSyntheticSidecarDisplayTextTrackWithItems:(NSArray *)displayItems langCode:(short)langCode mediaType:(NSString *)mediaType formatLabel:(NSString *)formatLabel sourceURL:(NSURL *)sourceURL;
- (SMTrack *)addSidecarITTSubtitleTrackFromURL:(NSURL *)url error:(NSError **)error diagnostics:(NSArray **)diagnostics;
- (SMTrack *)addSidecarSRTSubtitleTrackFromURL:(NSURL *)url error:(NSError **)error diagnostics:(NSArray **)diagnostics;
- (SMTrack *)addSidecarTTMLSubtitleTrackFromURL:(NSURL *)url error:(NSError **)error diagnostics:(NSArray **)diagnostics;
// Creates distinct session-only closed-caption tracks for the file's decoded
// CC1-CC4 channels. Channel labels remain in each track's descriptor and
// enabled state is independent; deleting one channel removes that source's
// channel group. Returns the initially enabled primary channel (CC1 when present).
- (SMTrack *)addSidecarSCCSubtitleTrackFromURL:(NSURL *)url error:(NSError **)error diagnostics:(NSArray **)diagnostics;
@end

@interface SMMovie (FullLoad)
+ (SMMovie *)movieWithFullyLoadedFile:(NSString *)file;
@end

extern NSString *SMMediaSampleException;

@interface SMMedia (Sample)
- (NSData *)sampleAtTime:(SMTime)time;
@end

extern NSString *SMMovieNoSuchFileException;
extern NSString *SMMovieInitException;
extern NSString *SMTrackInitException;

@interface SMMovie (ErrorException)
+ (SMMovie *)movieWithFile:(NSString *)file;
@end

@interface SMTrack (ErrorException)
@end

extern NSString *SMMediaSampleFormatException;

@interface SMMovie (TrackID)
- (SMTrack *)trackByID:(long)tid;
@end

@interface SMTrack (TrackID)
- (long)trackID;
@end

@interface SMMovie (CoverArt)
- (NSData *)coverArt;
@end
