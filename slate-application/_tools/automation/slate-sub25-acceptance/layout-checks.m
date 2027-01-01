static void testWrap(void)
{
    openReference();
    NSUInteger ttml = importFixture(@"valid/ttml/regions-playback.ttml");
    seek(8.5);
    __block CGFloat widePicture = 0;
    for (NSUInteger stage = 0; stage < 3; stage++) {
        setFrame(stage == 1 ? minimumFrame : normalFrame);
        mainTask(^{
            NSRect video = picture();
            if (stage == 0) widePicture = NSWidth(video);
            if (stage == 1) check(NSWidth(video) < widePicture && NSMinX(video) > 1, @"minimum width narrows and letterboxes the picture");
            if (stage == 2) check(fabs(NSWidth(video) - widePicture) < .05, @"widening restores the picture scale");
            countEntries(5);
            SMSubtitleRenderEntry *middle = region(ttml, @"middleRight");
            checkEntry(middle, @"This sentence should wrap inside the middle-right region as the player gets narrower. Keep the last word visible.",
                       box(.54, .335, .39, .32));
            SMSubtitleRenderEntry *control = region(ttml, @"upperLeft");
            checkEntry(control, @"CONTROL: Line one.\nLine two & still here.", box(.07,.09,.40,.20));
            SMSubtitleRenderEntry *small = region(ttml, @"overflowSmall");
            SMSubtitleRenderEntry *neighbor = region(ttml, @"overflowNeighbor");
            check(nearRect(label(small).superview.frame, box(.04,.34,.18,.08))
                  && nearRect(label(neighbor).superview.frame, box(.24,.34,.28,.36))
                  && !NSIntersectsRect(small.clipRect, neighbor.clipRect), @"long cue and neighbor have disjoint authored clips");
            NSRect first = wordInk(middle, @"This");
            NSRect last = wordInk(middle, @"visible.");
            check(!NSIsEmptyRect(first) && !NSIsEmptyRect(last)
                  && fabs(NSMidY(first)-NSMidY(last)) > NSHeight(first), @"full final word paints on a later wrapped line");
            NSRect neighborInk = wordInk(neighbor, @"cue.");
            NSRect controlInk = wordInk(control, @"Line two");
            check(!NSIsEmptyRect(neighborInk) && !NSIsEmptyRect(controlInk),
                  [NSString stringWithFormat:@"neighbor's last word and CONTROL second line paint at %@ (ink %@ and %@)",
                                             NSStringFromRect(video), NSStringFromRect(neighborInk), NSStringFromRect(controlInk)]);
            check(!NSIsEmptyRect(wordInk(small, @"This")) && NSIsEmptyRect(wordInk(small, @"expires.")),
                  @"small-region first line paints and its overflow sentinel is clipped");
            printf("8.5 s window %.0f x %.0f; picture %s; final word ink %s\n",
                   NSWidth(window.frame), NSHeight(window.frame), NSStringFromRect(video).UTF8String, NSStringFromRect(last).UTF8String);
        });
    }
    seek(16);
    mainTask(^{
        countEntries(2);
        checkEntry(region(ttml, @"lowerLeft"), @"LOWER A · first in this region.\nLOWER B · second in this region.",
                   box(.07,.71,.86,.24));
    });
    seek(17.1);
    mainTask(^{ check([label(region(ttml, @"lowerLeft")).stringValue hasPrefix:@"LOWER A"], @"LOWER B clears independently"); });
    seek(18.5);
    mainTask(^{ check([label(region(ttml, @"lowerLeft")).stringValue hasPrefix:@"LOWER C"], @"replacement starts at 18.5"); });
    seek(20.5);
    mainTask(^{ countEntries(0); check(host().isHidden, @"all positioned regions clear"); });
    seek(2.75);
    mainTask(^{ countEntries(4); });
    logCheckpoint(@"8.5 s wrap and clipping through narrow and enlarged window; same-region order, replacement and clear");
}

static void checkWritingRectangles(NSUInteger wide, NSUInteger narrow, BOOL later)
{
    NSArray *names = @[@"ltr", @"rtl", @"leftward", @"rightward"];
    countEntries(8);
    for (NSUInteger i = 0; i < names.count; i++) {
        BOOL right = (i % 2 != 0), columns = (i >= 2);
        NSString *wideText = later ? (columns ? @"F一\nF一\nF一" : @"F東京 ABC")
                                   : (columns ? @"F東京\nL大阪" : @"F東京 אבג\nL大阪 123");
        NSString *overflowText = later ? @"一二三四五六七八九十" : @"A東\nB京\nC山";
        checkEntry(region(wide, names[i]), wideText, box(right ? .56 : .06, columns ? .52 : .08, .38, columns ? .40 : .32));
        checkEntry(region(narrow, names[i]), overflowText,
                   box((right ? 880.0 : 240.0)/1280.0, (columns ? 370.0 : 100.0)/720.0,
                       (columns ? 80.0 : 144.0)/1280.0, (columns ? 144.0 : 80.0)/720.0));
    }
}
static void checkWritingInk(NSUInteger wide, NSUInteger narrow, BOOL later)
{
    for (NSString *mode in @[@"ltr", @"rtl", @"leftward", @"rightward"]) {
        BOOL vertical = [mode hasSuffix:@"ward"];
        BOOL rightward = [mode isEqual:@"rightward"];
        SMSubtitleRenderEntry *large = region(wide, mode), *small = region(narrow, mode);
        if (!later) {
            NSRect first = wordInk(large, @"F");
            if (vertical) {
                NSRect next = wordInk(large, @"L");
                check(!NSIsEmptyRect(first) && !NSIsEmptyRect(next)
                      && (rightward ? NSMidX(first) < NSMidX(next) : NSMidX(first) > NSMidX(next)),
                      [NSString stringWithFormat:@"%@ column advance", mode]);
            } else {
                NSRect hebrew = wordInk(large, @"א");
                CGFloat middle = snapshot(label(large).superview).pixelsWide/2.0;
                check(!NSIsEmptyRect(first) && !NSIsEmptyRect(hebrew)
                      && ([mode isEqual:@"rtl"] ? (NSMidX(first) > middle && NSMidX(first) > NSMidX(hebrew))
                                                : NSMidX(first) < middle), @"LTR and RTL start alignment and Hebrew placement");
            }
        } else if (vertical) {
            NSRect sidewaysF = rangeInk(large, NSMakeRange(0,1));
            NSRect uprightF = rangeInk(large, NSMakeRange(3,1));
            NSRect normalStroke = rangeInk(large, NSMakeRange(1,1));
            NSRect sidewaysStroke = rangeInk(large, NSMakeRange(7,1));
            check(NSWidth(sidewaysF) > NSHeight(sidewaysF) && NSHeight(uprightF) > NSWidth(uprightF)
                  && NSWidth(normalStroke) > NSHeight(normalStroke) && NSHeight(sidewaysStroke) > NSWidth(sidewaysStroke),
                  [NSString stringWithFormat:@"%@ sideways and upright glyph orientation", mode]);
            check(rightward ? (NSMidX(sidewaysF) < NSMidX(uprightF) && NSMidX(uprightF) < NSMidX(sidewaysStroke))
                            : (NSMidX(sidewaysF) > NSMidX(uprightF) && NSMidX(uprightF) > NSMidX(sidewaysStroke)),
                  @"three writing-mode columns advance in the authored direction");
        } else {
            NSRect a = wordInk(large, @"A"), b = wordInk(large, @"B"), c = wordInk(large, @"C");
            NSRect first = wordInk(large, @"F");
            CGFloat middle = snapshot(label(large).superview).pixelsWide/2.0;
            check(!NSIsEmptyRect(a) && !NSIsEmptyRect(b) && !NSIsEmptyRect(c)
                  && NSMidX(c) < NSMidX(b) && NSMidX(b) < NSMidX(a)
                  && ([mode isEqual:@"ltr"] ? NSMidX(first) > middle : NSMidX(first) < middle),
                  @"bidi override paints CBA and horizontal end alignment mirrors");
        }
        NSArray *marks = later ? @[@"一二三四", @"五六七八", @"九十"] : @[@"A東", @"B京", @"C山"];
        NSRect first = wordInk(small, marks[0]), second = wordInk(small, marks[1]), third = wordInk(small, marks[2]);
        check(!NSIsEmptyRect(first) && !NSIsEmptyRect(second) && NSIsEmptyRect(third)
              && (vertical ? (rightward ? NSMidX(first) < NSMidX(second) : NSMidX(first) > NSMidX(second))
                           : NSMidY(first) != NSMidY(second)),
              [NSString stringWithFormat:@"%@ first two groups draw in their own lanes and %@ is clipped at %d seconds",
                                       mode, marks[2], later ? 15 : 5]);
    }
}
static void testWritingModes(void)
{
    openReference();
    NSUInteger wide = importFixture(@"valid/ttml/writing-modes-playback.ttml");
    NSUInteger narrow = importFixture(@"valid/ttml/writing-modes-overflow.ttml");
    for (NSNumber *time in @[@5,@15]) {
        seek(time.doubleValue);
        for (NSUInteger stage = 0; stage < 3; stage++) {
            setFrame(stage == 1 ? minimumFrame : normalFrame);
            mainTask(^{
                checkWritingRectangles(wide, narrow, time.integerValue == 15);
                checkWritingInk(wide, narrow, time.integerValue == 15);
            });
        }
    }
    toggle(wide);
    mainTask(^{
        countEntries(4);
        for (NSString *name in @[@"ltr",@"rtl",@"leftward",@"rightward"])
            check(region(wide,name) == nil && region(narrow,name) != nil, @"toggle leaves four same-named regions on other track");
    });
    toggle(wide);
    mainTask(^{ countEntries(8); });
    seek(20);
    mainTask(^{ countEntries(0); check(host().isHidden, @"writing-mode views clear at 20"); });
    toggle(narrow);
    seek(74.1);
    mainTask(^{
        countEntries(1);
        checkEntry(region(wide,@"ltr"), @"END", box(.06,.08,.38,.32));
        check(!NSIsEmptyRect(wordInk(region(wide,@"ltr"),@"END")), @"END near movie out paints");
    });
    seek(75.176);
    mainTask(^{ countEntries(0); check(host().isHidden, @"END clears at movie out"); });
    logCheckpoint(@"8 track-scoped clips at 5 and 15 s, writing directions/bidi/orientation, sentinel clipping, toggle isolation, and clearing at 20 s and the movie out");
}

static NSColor *samplePicture(NSBitmapImageRep *rep, CGFloat u, CGFloat v)
{
    NSRect video = picture();
    NSRect bounds = host().bounds;
    CGFloat x = (NSMinX(video) + u*NSWidth(video)-NSMinX(bounds))/NSWidth(bounds);
    CGFloat screenTop = host().isFlipped ? NSMinY(video) : NSMaxY(bounds) - NSMaxY(video);
    CGFloat y = (screenTop + v*NSHeight(video))/NSHeight(bounds);
    return [[rep colorAtX:(NSInteger)(x*rep.pixelsWide) y:(NSInteger)(y*rep.pixelsHigh)]
            colorUsingColorSpace:NSColorSpace.sRGBColorSpace];
}
typedef NS_ENUM(NSUInteger, Paint) { Teal, Navy, Red, Silver, GreenBand, BluePatch };
static BOOL matchesPaint(NSColor *color, Paint paint)
{
    CGFloat r = color.redComponent, g = color.greenComponent, b = color.blueComponent;
    // AppKit's window snapshots are color-managed. Check opacity and color
    // relationships here. The parser smoke measures exact RGB in sRGB.
    BOOL matches = NO;
    switch (paint) {
        case Teal: matches = g > .47 && b > .47 && g > r+.18 && b > r+.18; break;
        case Navy: matches = b > g+.32 && b > r+.32 && r < .16; break;
        case Red: matches = r > g+.35 && r > b+.35; break;
        case Silver: matches = r > .65 && fabs(r-g) < .05 && fabs(g-b) < .05; break;
        case GreenBand: matches = g > r+.12 && b > r+.15 && g < .42 && b < .50; break;
        case BluePatch: matches = b > r+.24 && b > g+.32 && r > .25; break;
    }
    return color != nil && matches;
}
static void requireColor(NSColor *color, Paint paint, CGFloat alpha, NSString *message)
{
    check(color != nil && fabs(color.alphaComponent-alpha) < .04 && (alpha == 0 || matchesPaint(color, paint)),
          [NSString stringWithFormat:@"%@ got %@", message, color]);
}
static NSUInteger paintSamples(NSBitmapImageRep *rep, NSRect area, Paint paint)
{
    NSUInteger count = 0;
    for (NSInteger y = NSMinY(area); y < NSMaxY(area); y++)
        for (NSInteger x = NSMinX(area); x < NSMaxX(area); x++)
            if (matchesPaint(samplePicture(rep, x/320.0, y/180.0), paint)) count++;
    return count;
}
static void requireHighlightFragment(NSBitmapImageRep *rep, CGFloat x, CGFloat y)
{
    BOOL red = NO, yellow = NO;
    for (NSInteger dy=0; dy<18; dy++) {
        for (NSInteger dx=0; dx<33; dx++) {
            NSColor *c = samplePicture(rep, (x+dx)/320.0, (y+dy)/180.0);
            red |= c.redComponent > c.greenComponent + .22 && c.redComponent > c.blueComponent + .22;
            yellow |= c.redComponent > .75 && c.greenComponent > .70 && c.blueComponent < .45;
        }
    }
    check(red && yellow, @"red backing and yellow glyphs share a wrapped highlight fragment");
}
static void testBackgrounds(void)
{
    openReference();
    NSUInteger ttml = importFixture(@"valid/ttml/region-background-lifetime.ttml");
    for (NSNumber *time in @[@1,@5,@7,@9,@13,@15]) {
        seek(time.doubleValue);
        mainTask(^{
            NSInteger t = time.integerValue;
            BOOL active = (t >= 5 && t <= 7) || t == 13;
            BOOL silver = t == 5 || t == 7;
            countEntries(active ? (silver ? 2 : 1) : 0);
            check(!host().isHidden && composition().backgroundFills.count == (active ? 3 : 2),
                  [NSString stringWithFormat:@"fill lifetime at %@ seconds", time]);
            if (active) {
                NSString *text = t == 5 ? @"ONE\nTWO" : (t == 7 ? @"TWO" : @"BACK");
                check([label(region(ttml,@"active")).stringValue isEqual:text], @"active center paragraph text");
            }
            NSBitmapImageRep *rep = snapshot(host());
            requireColor(samplePicture(rep, 20.0/320, 34.0/180), Teal,1, @"always teal paint");
            requireColor(samplePicture(rep, 120.0/320, 34.0/180), Red,active ? .50 : 0, @"whenActive red fill paints once");
            requireColor(samplePicture(rep, 222.0/320, 105.0/180), Navy,1, @"always navy paint");
            requireColor(samplePicture(rep, 281.0/320, 34.0/180), silver ? Silver : Navy,1,@"silver paragraph clears to navy");
        });
    }
    toggle(ttml);
    mainTask(^{ countEntries(0); check(host().isHidden && composition().backgroundFills.count == 0, @"track toggle clears persistent paints"); });
    removeTrack(ttml);
    logCheckpoint(@"background lifetime at 1, 5, 7, 9, 13 and 15 s, alpha stable across overlap, and track clearing");

    NSUInteger colors = importFixture(@"valid/ttml/colors-wrapped-spans.ttml");
    for (NSNumber *time in @[@5,@15]) {
        seek(time.doubleValue);
        for (NSNumber *minimum in @[@NO,@YES]) {
            setFrame(minimum.boolValue ? minimumFrame : normalFrame);
            mainTask(^{
                countEntries(1);
                NSBitmapImageRep *rep = snapshot(host());
                if (time.integerValue == 5) {
                    check([label(region(colors,@"sample")).stringValue isEqual:@"AA HHHH MMMM HHHH Z"], @"color fixture text");
                    requireColor(samplePicture(rep, 10.0/320, 30.0/180), Navy,1, @"navy padding");
                    requireColor(samplePicture(rep, 32.0/320, 60.0/180), BluePatch,1, @"transparent nested run over blue patch");
                    requireColor(samplePicture(rep, 139.0/320, 58.0/180), GreenBand,1, @"paragraph band outside highlight");
                    requireHighlightFragment(rep, 56, 24);
                    requireHighlightFragment(rep, 80, 51);
                } else {
                    check([label(region(colors,@"columns")).stringValue isEqual:@"F東京\nL大阪"], @"vertical color fixture text");
                    NSUInteger before = paintSamples(rep, NSMakeRect(262,23,27,7), Teal);
                    NSUInteger first = paintSamples(rep, NSMakeRect(262,34,27,15), Teal);
                    NSUInteger second = paintSamples(rep, NSMakeRect(262,57,27,12), Teal);
                    NSUInteger adjacent = paintSamples(rep, NSMakeRect(240,32,20,16), GreenBand);
                    check(before == 0 && first >= 35 && second >= 35 && adjacent >= 60,
                          [NSString stringWithFormat:@"vertical paint starts after F, covers both ideographs and leaves next column (%lu, %lu, %lu, %lu)",
                           before, first, second, adjacent]);
                }
            });
        }
    }
    seek(20);
    mainTask(^{ countEntries(0); check(host().isHidden && composition().backgroundFills.count == 0, @"color fixture clears"); });
    logCheckpoint(@"wrapped and vertical run paint at 5 and 15 s, and clearing at 20 s");
}
