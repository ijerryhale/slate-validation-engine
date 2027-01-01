//
//  SMMoviePlaybackSupport.h
//  Slate
//
//  Created by Jerry Hale on 3/27/26.
//  Copyright (c) 2026 Jerry Hale. All rights reserved.
//
//  Proprietary and confidential.
//  This file is part of Slate and is not open source software.
//
//  No license is granted to copy, modify, distribute, sublicense, or use this
//  source code except under a written agreement with the copyright holder.
//  Unauthorized use, disclosure, reproduction, or distribution is prohibited.
//

#import <Foundation/Foundation.h>
#import <CoreMedia/CoreMedia.h>

@class AVAssetTrack;

// The specific media and source-to-movie mapping used by the player item.
@interface SMPlaybackReferenceAudio : NSObject
@property (nonatomic, readonly) AVAssetTrack *track;
@property (nonatomic, readonly) CMTimeMapping timeMapping;
@property (nonatomic, readonly) NSURL *sourceURL;
@end

extern NSString * const SMPlaybackTrackGainAttributeKey;
extern NSString * const SMPlaybackMutedAttributeKey;
extern NSString * const SMPlaybackReferenceAudioTracksKey;
extern NSString * const SMPlaybackBaseTrackIDMapKey;
extern NSString * const SMPlaybackTrackIDAttributeKey;
extern NSString * const SMPlaybackSourceURLAttributeKey;
extern NSString * const SMPlaybackSessionReferenceOrdinalAttributeKey;

NSInteger SMNextPlaybackSessionReferenceOrdinal(NSArray *sessionReferenceTracks);
