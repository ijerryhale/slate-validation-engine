//
//  SMTimecodeSupport.h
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

#import "Movie/SMMovie.h"

OSStatus SMCopyTimeCodeAtSMTime(SMMedia *media, SMTime atTime, long *frameNum, TimeCodeRecord *timeCodeRecord);
OSStatus SMCopyTimeCodeAtTime(SMMedia *media, long long atTime, long *frameNum, TimeCodeRecord *timeCodeRecord);

extern NSString * const SMTimecodeOverlayPlaceholder;
void SMConfigureTimecodeOverlayCell(NSTextFieldCell *cell, BOOL usesTimelineTimecode);
NSRect SMTimecodeOverlayFrame(NSRect bounds);

// Resolves original QuickTime timecode through the timecode track's edits.
@interface SMSourceTimecode : NSObject
- (instancetype)initWithTrack:(AVAssetTrack *)track;
// A gap is successful with a nil label. NO indicates unreadable timecode.
- (BOOL)readAtTime:(CMTime)time label:(NSString **)label error:(NSError **)error;
@end
