//
//  SlateAudioLayoutContract.h
//  Slate
//
//  Copyright (c) 2026 Jerry Hale. All rights reserved.
//
//  Proprietary and confidential.
//  This file is part of Slate and is not open source software.
//
//  No license is granted to copy, modify, distribute, sublicense, or use this
//  source code except under a written agreement with the copyright holder.
//  Unauthorized use, disclosure, reproduction, or distribution is prohibited.
//

// Read-only audio layout queries used by the public Slate app adapter.

#import <AVFoundation/AVFoundation.h>
#import <AudioToolbox/AudioToolbox.h>

@class SMTrack;

NSString *SMAudioChannelSummaryFromTrack(AVAssetTrack *track);

// Returns a caller-owned AudioChannelLayout buffer when successful.
OSStatus SMCopyTrackAudioLayout(SMTrack *track,
                                UInt32 *outLayoutSize,
                                AudioChannelLayout **outLayout);
