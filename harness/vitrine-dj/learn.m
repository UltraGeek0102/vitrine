// What Vitrine DJ writes down (SGDJNotebook.m), learns from it (SGDJTaste.m), and reads in Spotify's own calls (SGDJSaveIn).
#import "Shared/AdBlock/Protobuf.h"
#import "Shared/VitrineDJ/SGDJMessages.h"
#import "Shared/SpotifyMetadata/SGExtendedMetadata.h"
#import "Shared/VitrineDJ/SGDJLearning.h"
#import "Shared/VitrineDJ/SGDJMemory.h"
#import "Shared/VitrineDJ/SGDJRequest.h"
#import "Shared/VitrineDJ/SGDJOrder.h"
#import "Shared/VitrineDJ/SGDJDraw.h"
#import "Core/SGPrefs.h"
#import "learn.h"
#import "Shared/VitrineDJ/SGDJMoment.h"
#import "Shared/VitrineDJ/SGDJSinging.h"

static int sFailed;
#define CHECK(ok, ...) do { BOOL ok_ = (ok); if (!ok_) sFailed++; printf("%s  ", ok_ ? "ok  " : "FAIL"); printf(__VA_ARGS__); printf("\n"); } while (0)

static const double kDay = 86400, kStart = 1800000000;
static NSString *artist(NSString *name) { return [@"spotify:artist:" stringByAppendingString:name]; }
static double (^const never)(void) = ^double { return 0.99; };
static double (^const always)(void) = ^double { return 0; };

static SGDJNote *note(SGDJNoteKind what, double at, NSString *by) {
    SGDJNote *note = [SGDJNote new];
    note.what = what;
    note.at = at;
    note.song = [NSString stringWithFormat:@"spotify:track:%@%.0f", by, at];
    note.artist = artist(by);
    note.artistName = by;
    note.length = 200;
    return note;
}
static SGDJNote *played(double at, NSString *by, double heard) {
    SGDJNote *one = note(SGDJNotePlayed, at, by);
    one.heard = heard;
    one.end = SGDJEndAt(heard, 200);
    one.kind = SGDJKindMix;
    one.source = @"spotify:playlist:p";
    one.sourceName = @"P";
    return one;
}
static NSTimeZone *sZone;
static SGDJTaste *tasteOf(NSArray<SGDJNote *> *notes) {
    SGDJTaste *taste = [[SGDJTaste alloc] initWithTold:nil forgot:nil];
    taste.zone = sZone;
    for (SGDJNote *one in notes) [taste take:one];
    return taste;
}
static double draw(NSArray<SGDJNote *> *notes, NSString *by) { return [tasteOf(notes) drawTo:artist(by) at:kStart]; }
static SGDJThought *thought(SGDJTaste *taste, NSString *subject, double at) {
    for (SGDJThought *one in [taste thoughtsAt:at]) if ([one.subject isEqualToString:subject]) return one;
    return nil;
}

static id answer(SGDJNotebook *history) {
    __block id got = nil;
    [history read:^id(NSArray<SGDJNote *> *notes) { return notes; } then:^(id notes) { got = notes; }];
    while (!got) [NSRunLoop.currentRunLoop runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
    return got;
}

static void history(void) {
    printf("The history:\n");
    SGDJNote *one = played(kStart, @"a", 71);
    one.artistName = @"A\tB\nC";
    one.place = 3; one.alone = 2; one.asked = YES; one.output = @"CarAudio"; one.context = @"spotify:playlist:c";
    SGDJNote *back = [SGDJNote noteOf:[one.line stringByTrimmingCharactersInSet:NSCharacterSet.newlineCharacterSet]];
    CHECK(back.what == 'p' && back.at == kStart && [back.song isEqual:one.song] && [back.artist isEqual:one.artist] && [back.artistName isEqual:@"A B C"] && [back.source isEqual:one.source] &&
          [back.sourceName isEqual:@"P"] && back.kind == SGDJKindMix && back.place == 3 && back.heard == 71 && back.length == 200 && back.end == SGDJEndSkipped && back.alone == 2 && back.asked &&
          [back.output isEqual:@"CarAudio"] && [back.context isEqual:one.context], "a line has all that was written, and a name cannot break it");
    CHECK([SGDJNote noteOf:[one.line stringByAppendingString:@"\tlater"]] && ![SGDJNote noteOf:@"p\t1\tspotify:track:a"] && ![SGDJNote noteOf:@""], "a newer version's line is read, half a line is not");

    NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:[NSUUID.UUID.UUIDString stringByAppendingPathComponent:@"Vitrine/DJ.tsv"]];
    SGDJNotebook *history = [[SGDJNotebook alloc] initWithPath:path];
    CHECK([answer(history) count] == 0, "no file reads as nothing");
    for (int i = 0; i < 3; i++) [history add:played(kStart + i, @"a", 200)];
    [SGDJNotebook flush];
    id out = nil;
    [[NSURL fileURLWithPath:path] getResourceValue:&out forKey:NSURLIsExcludedFromBackupKey error:nil];
    CHECK([answer(history) count] == 3 && [out boolValue], "notes are kept in a file that is not backed up");
    NSFileHandle *file = [NSFileHandle fileHandleForWritingAtPath:path];
    [file seekToEndOfFile];
    [file writeData:[NSData dataWithBytes:"p\t1800\xff" length:7]];
    [file closeFile];
    [history add:played(kStart + 4, @"a", 200)];
    CHECK([answer(history) count] == 4, "a line cut short takes no other with it");
    NSMutableString *many = [NSMutableString string];
    for (int i = 0; i < SGDJNotesMost + 50; i++) [many appendString:played(kStart + i, @"a", 200).line];
    [many writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:nil];
    answer(history);
    NSArray<SGDJNote *> *left = answer([[SGDJNotebook alloc] initWithPath:path]);
    out = nil;
    NSURL *url = [NSURL fileURLWithPath:path];
    [url getResourceValue:&out forKey:NSURLIsExcludedFromBackupKey error:nil];
    CHECK(left.count == SGDJNotesMost && left[0].at == kStart + 50 && [out boolValue], "a long file loses its oldest lines, and is still not backed up");
    for (int i = 0; i < 1200; i++) [many insertString:note(SGDJNoteHidden, kStart - 1 - i, @"h").line atIndex:0];
    [many writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:nil];
    answer(history);
    left = answer([[SGDJNotebook alloc] initWithPath:path]);
    CHECK(left.count == SGDJNotesMost + SGDJHiddenMost && left[0].at == kStart - SGDJHiddenMost && tasteOf(left).hidden.count == SGDJHiddenMost, "but not which songs are hidden, up to %d of them", SGDJHiddenMost);
    [history erase];
    CHECK([answer(history) count] == 0, "erased, nothing is left");
    [NSFileManager.defaultManager removeItemAtPath:path.stringByDeletingLastPathComponent.stringByDeletingLastPathComponent error:nil];

    // Whether a song came back, and whether the listener then played it, is in the order of its lines.
    SGDJNote *first = played(kStart, @"a", 200), *again = played(kStart + kDay, @"a", 200), *own = note(SGDJNoteOwn, kStart + 2 * kDay, @"a");
    again.song = own.song = first.song;
    NSString *order = @"";
    for (SGDJNote *line in @[first, again, own]) order = [order stringByAppendingFormat:@"%C", [SGDJNote noteOf:line.line].what];
    CHECK([order isEqual:@"ppo"] && [tasteOf(@[first]) hasPlayed:first.song] && ![tasteOf(@[own]) hasPlayed:first.song], "a song that came back and was then played by the listener can be told");
}

static void ends(void) {
    printf("What a skip says:\n");
    CHECK(SGDJEndAt(200, 200) == SGDJEndFinished && SGDJEndAt(186, 200) == SGDJEndFinished && SGDJEndAt(150, 200) == SGDJEndSkipped && SGDJEndAt(0, 0) == SGDJEndSkipped, "a song that ends in a crossfade was finished");
    NSMutableArray *(^six)(double) = ^(double heard) {
        NSMutableArray *notes = [NSMutableArray array];
        for (int i = 0; i < 6; i++) [notes addObject:played(kStart - 6000 + i * 1000, @"a", heard)];
        [notes addObject:played(kStart, @"b", 200)];   // what decides on quick skips before it
        return notes;
    };
    double quick = draw(six(5), @"a"), early = draw(six(50), @"a"), late = draw(six(150), @"a"), whole = draw(six(200), @"a");
    CHECK(early < quick && quick < late && late < 1 && whole > 1, "in the first seconds it means \"not now\", after half the song almost nothing (%.2f, %.2f, %.2f, finished %.2f)", quick, early, late, whole);
    CHECK(late > 0.75, "six songs left after half of each say little");

    NSArray<NSNumber *> *(^at)(double) = ^(double each) { return @[@0, @(each), @(2 * each), @(3 * each), @(4 * each)]; };
    CHECK(SGDJSearches([at(9) subarrayWithRange:NSMakeRange(0, 3)]) && !SGDJSearches([at(11) subarrayWithRange:NSMakeRange(0, 3)]) && SGDJSearches(at(7)) && !SGDJSearches(@[@0, @1]) && !SGDJSearches(@[]),
          "three quick skips in 20 s or five in 30 s are a search");
    NSMutableArray *run = [NSMutableArray array];
    for (int i = 0; i < 4; i++) [run addObject:played(kStart - 100 + i * 5, @"a", 4)];
    [run addObject:played(kStart, @"b", 200)];
    CHECK(draw(run, @"a") == 1, "skips of a search do not lower an artist");
    [run insertObject:played(kStart - 80, @"a", 60) atIndex:4];
    CHECK(draw(run, @"a") < 1, "one after it, later in the song, does");
    SGDJNote *searched = played(kStart, @"a", 5), *other = played(kStart, @"a", 60);
    searched.end = SGDJEndSearched;
    other.end = SGDJEndOther;
    CHECK(draw(@[searched, other], @"a") == 1, "nor does what was left while the DJ tried songs, or with Back");
}

static void habits(void) {
    printf("What is learned:\n");
    NSMutableArray<SGDJNote *> *notes = [NSMutableArray array];
    for (int i = 0; i < 7; i++) {
        [notes addObject:played(kStart - 20000 + i * 2000, @"bad", 60)];
        [notes addObject:played(kStart - 19000 + i * 2000, @"good", 200)];
    }
    SGDJTaste *taste = tasteOf(notes);
    CHECK([taste drawTo:artist(@"good") at:kStart] > 1.5 && [taste drawTo:artist(@"new") at:kStart] == 1, "an artist whose songs are finished is drawn more often");
    CHECK([taste leavesOut:artist(@"bad") at:kStart random:always] && ![taste leavesOut:artist(@"bad") at:kStart random:never] && [taste leavesOutAnyAt:kStart], "one whose songs are all skipped mostly stays out, and not always");
    CHECK(![taste leavesOut:artist(@"good") at:kStart random:always] && ![taste leavesOut:nil at:kStart random:always] && ![tasteOf(@[notes[0], notes[1]]) leavesOutAnyAt:kStart], "one skip leaves nobody out");
    CHECK([taste drawTo:artist(@"good") at:kStart + 180 * kDay] < [taste drawTo:artist(@"good") at:kStart] && ![taste leavesOutAnyAt:kStart + 400 * kDay], "what is old counts less");
    SGDJThought *bad = thought(taste, artist(@"bad"), kStart), *good = thought(taste, artist(@"good"), kStart);
    CHECK(bad && !bad.likes && bad.songs == 7 && bad.skipped == 7 && [bad.name isEqual:@"bad"] && good.likes && good.songs == 7 && !good.skipped, "the page has what it rests on");
    CHECK([[tasteOf([notes subarrayWithRange:NSMakeRange(0, 4)]) thoughtsAt:kStart] count] == 0, "after two songs the DJ says nothing of an artist");

    SGDJNote *like = note(SGDJNoteLiked, kStart, @"l"), *add = note(SGDJNoteAdded, kStart, @"l"), *unlike = note(SGDJNoteUnliked, kStart, @"l"), *hide = note(SGDJNoteHidden, kStart, @"l"), *unhide = note(SGDJNoteUnhidden, kStart, @"l");
    CHECK(draw(@[like], @"l") > 1.5 && draw(@[add], @"l") > 1.5 && draw(@[hide], @"l") < 1 && fabs(draw(@[like, unlike], @"l") - 1) < 0.01, "a like and a playlist add count much, and an unlike takes a like back");
    CHECK(thought(tasteOf(@[like]), artist(@"l"), kStart).saved == 1, "one like is enough for the page");
    SGDJTaste *tidied = tasteOf(@[unlike, unlike, hide, unlike]), *fan = tasteOf(@[like, like, like, like, like, like]);
    CHECK(![tidied leavesOutAnyAt:kStart] && [tidied drawTo:artist(@"l") at:kStart] < 0.6, "songs taken out of Liked Songs do not leave their artist out");
    fan.told = SGDJToldAlso(nil, artist(@"m"), @"m", SGDJWordMore, kStart);
    CHECK([fan drawTo:artist(@"m") at:kStart] > [fan drawTo:artist(@"l") at:kStart], "many likes do not go further than what the listener says");
    CHECK(!fan.neverPlaysAny, "more of an artist leaves none out");
    fan.told = SGDJToldAlso(nil, artist(@"m"), @"m", SGDJWordLess, kStart);
    CHECK(fan.neverPlaysAny, "less of one does");
    unhide.song = hide.song;
    CHECK([tasteOf(@[hide]).hidden containsObject:hide.song] && !tasteOf(@[hide, unhide]).hidden.count, "a hidden song is known, until it is shown again");

    SGDJNote *asked = played(kStart, @"r", 60), *askedWhole = played(kStart, @"r", 200), *own = note(SGDJNoteOwn, kStart, @"r"), *queued = note(SGDJNoteQueued, kStart, @"r");
    asked.asked = askedWhole.asked = YES;
    CHECK(draw(@[asked], @"r") == 1 && draw(@[askedWhole], @"r") > 1 && draw(@[own], @"r") > 1 && draw(@[queued], @"r") > 1, "a skip in a request blames nobody, and what was chosen and heard counts for its artist");
    CHECK(![[tasteOf(@[askedWhole]) weightsAt:kStart][@"spotify:playlist:p"] doubleValue], "and for nothing else");
    SGDJNote *alone = played(kStart, @"r", 200);
    alone.alone = 3;
    CHECK(draw(@[alone], @"r") == 1, "the fourth song in a row that nobody touched says nothing: the room can be empty");
}

// Finished songs in a row that nobody touched, by artists x0, x1 and so on, the last of them at `last`.
static NSMutableArray<SGDJNote *> *untouched(int songs, double last) {
    NSMutableArray<SGDJNote *> *notes = [NSMutableArray array];
    for (int i = 0; i < songs; i++) {
        SGDJNote *one = played(last - (songs - 1 - i) * 200, [NSString stringWithFormat:@"x%d", i], 200);
        one.alone = i;
        [notes addObject:one];
    }
    return notes;
}
// How many of the artists of -untouched were learned from.
static int taught(NSArray<SGDJNote *> *notes) {
    SGDJTaste *taste = tasteOf(notes);
    int count = 0;
    for (int i = 0; i < 400; i++) count += [taste drawTo:artist([NSString stringWithFormat:@"x%d", i]) at:kStart] > 1;
    return count;
}

static void rooms(void) {
    printf("Songs that nobody touches:\n");
    NSArray *(^then)(int, SGDJNote *) = ^(int songs, SGDJNote *last) { return [untouched(songs, kStart - 200) arrayByAddingObject:last]; };
    SGDJNote *skip = played(kStart, @"s", 60), *moved = played(kStart, @"x12", 200), *paused = played(kStart, @"x12", 200), *later = played(kStart + 2 * 3600, @"s", 60), *plays = played(kStart, @"x12", 200), *blocked = played(kStart, @"b", 0);
    moved.alone = plays.alone = blocked.alone = 12;
    moved.back = 20;
    blocked.end = SGDJEndOther;
    blocked.cut = SGDJCutRefused;
    CHECK(taught(untouched(12, kStart)) == 3, "of 12 in a row only the first three count at first");
    CHECK(taught(then(12, skip)) == 12 && taught(then(12, note(SGDJNoteLiked, kStart, @"s"))) == 12 && taught(then(12, moved)) == 13 && taught(then(12, paused)) == 13, "a skip, a like, a move in the song or a pause says that the listener was there, and all of them count");
    CHECK(taught(then(12, plays)) == 3 && taught(then(12, blocked)) == 3, "one more song does not, nor one of a blocked artist, which is skipped by itself");
    CHECK(taught([untouched(12, kStart - 200) arrayByAddingObject:later]) == 3, "nor a skip two hours later");
    CHECK(taught(then(25, skip)) == 3 + 18, "after more than an hour only what played in the last hour counts");
    CHECK(taught(then(70, skip)) == 3 && taught(then(300, skip)) == 3, "and after a much longer time nothing: the listener came back to an empty room");
    NSMutableArray *twice = untouched(70, kStart - 14000);
    [twice addObject:played(kStart - 13800, @"s", 60)];
    for (SGDJNote *one in untouched(12, kStart - 200)) { one.artist = artist([one.artistName stringByAppendingString:@"0000"]); [twice addObject:one]; }
    [twice addObject:skip];
    SGDJTaste *taste = tasteOf(twice);
    CHECK([taste drawTo:artist(@"x110000") at:kStart] > 1, "the next songs in a row are judged by themselves");
    NSArray<SGDJNote *> *waited = then(12, skip), *touched = then(12, skip);
    for (SGDJNote *one in touched) one.alone = 0;
    SGDJNote *next = played(kStart + 200, @"x11", 200);
    CHECK([tasteOf(waited) chanceOf:next] == [tasteOf(touched) chanceOf:next] && [tasteOf(waited) chanceOf:next] != [tasteOf([[waited subarrayWithRange:NSMakeRange(0, 3)] arrayByAddingObject:skip]) chanceOf:next], "they count as if each had been touched, and before the skip");
    SGDJNote *rests = played(kStart + 2 * 3600, @"x12", 200);
    rests.lasted = 2 * 3600;
    CHECK(taught(then(12, rests)) == 13, "a pause of two hours does not make them wait in vain");
}

static void hollow(void) {
    printf("Ends that say nothing:\n");
    SGDJNote *(^with)(NSString *, double, double, NSInteger) = ^(NSString *states, double ahead, double back, NSInteger again) {
        SGDJNote *one = played(kStart, @"e", 200);
        one.states = states;
        one.ahead = ahead;
        one.back = back;
        one.again = again;
        return one;
    };
    CHECK(draw(@[with(@"fn", 0, 0, 0)], @"e") == 1 && draw(@[with(@"f", 0, 0, 0)], @"e") > 1, "the end of a song that Spotify did not let the listener skip");
    CHECK(draw(@[with(@"", 150, 0, 0)], @"e") == 1 && draw(@[with(@"", 30, 0, 0)], @"e") > 1 && draw(@[with(@"", 150, 100, 0)], @"e") > 1 && draw(@[with(@"", 150, 0, 1)], @"e") > 1, "and one that they moved to, unless they heard half of the song or started it over");
    SGDJNote *find = with(@"n", 0, 0, 0), *asked = with(@"n", 0, 0, 0);
    find.kind = SGDJKindNew;
    asked.asked = YES;
    CHECK(!tasteOf(@[find]).finds.count && draw(@[asked], @"e") == 1, "such a song is no good find, and says nothing when it was asked for");
}

// A long file with much that was played without the DJ.
static void others(void) {
    printf("The listener's own songs in the history:\n");
    NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:[NSUUID.UUID.UUIDString stringByAppendingPathComponent:@"DJ.tsv"]];
    [NSFileManager.defaultManager createDirectoryAtPath:path.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:nil];
    NSArray<NSNumber *> *(^keeps)(int, int) = ^(int dj, int own) {   // how many of each are left, of `dj` songs of the DJ's and then `own` others
        NSMutableString *many = [NSMutableString string];
        for (int i = 0; i < dj; i++) [many appendString:played(kStart - 1000000 + i, @"a", 200).line];
        for (int i = 0; i < own; i++) [many appendString:note(i % 3 ? i % 2 ? SGDJNoteElse : SGDJNoteAutoplay : SGDJNoteOwn, kStart + i, @"b").line];
        [many writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:nil];
        SGDJNotebook *history = [[SGDJNotebook alloc] initWithPath:path];
        answer(history);
        NSArray<SGDJNote *> *left = answer(history);
        NSUInteger ours = 0;
        for (SGDJNote *one in left) ours += one.what == SGDJNotePlayed;
        return @[@(ours), @(left.count - ours), @(left.lastObject.at == kStart + own - 1)];
    };
    NSArray *much = keeps(6000, 19000), *half = keeps(16000, 6000), *few = keeps(3000, 16000);
    CHECK([much isEqual:(@[@6000, @14000, @YES])], "%ld of 6000 songs of the DJ's stay when 19000 others came after them", [much[0] integerValue]);
    CHECK([half isEqual:(@[@15000, @5000, @YES])], "of 16000 the newest stay, with %ld of the others", [half[1] integerValue]);
    CHECK([few isEqual:(@[@3000, @16000, @YES])], "and a file that is not too long keeps all");
    NSMutableString *mixed = [NSMutableString string];   // with old hidden songs too
    for (int i = 0; i < 95; i++) [mixed appendString:played(kStart - 2000 + i, @"a", 200).line];
    for (int i = 0; i < 5; i++) [mixed appendString:note(SGDJNoteHidden, kStart - 1000 + i, @"h").line];
    for (int i = 0; i < 20000; i++) [mixed appendString:i % 2 ? played(kStart + i, @"a", 200).line : note(SGDJNoteElse, kStart + i, @"b").line];
    [mixed writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:nil];
    SGDJNotebook *history = [[SGDJNotebook alloc] initWithPath:path];
    NSArray<SGDJNote *> *left = answer(history);
    NSUInteger ours = [left filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"what == %d", SGDJNotePlayed]].count;
    CHECK(left.count == SGDJNotesMost && ours == 10095 && tasteOf(left).hidden.count == 5, "none of the DJ's goes while there are many others, also with hidden songs among the oldest");
    [NSFileManager.defaultManager removeItemAtPath:path.stringByDeletingLastPathComponent error:nil];
}

static void kinds(void) {
    printf("Kinds and playlists:\n");
    CHECK([[[tasteOf(@[]) weightsAt:kStart] allValues] isEqual:(@[@1, @1, @1, @1, @1, @1, @1, @1])], "with nothing learned each kind keeps its turn");
    NSMutableArray<SGDJNote *> *notes = [NSMutableArray array];
    for (int i = 0; i < 60; i++) {
        SGDJNote *new = played(kStart - 60000 + i * 1000, [NSString stringWithFormat:@"n%d", i], 60), *known = played(kStart - 59500 + i * 1000, [NSString stringWithFormat:@"k%d", i], 200);
        new.kind = i % 2 ? SGDJKindNew : SGDJKindPopular;
        new.source = @"spotify:playlist:skipped";
        known.kind = SGDJKindFamiliar;
        known.source = @"spotify:playlist:liked";
        [notes addObject:new];
        [notes addObject:known];
    }
    NSDictionary<NSString *, NSNumber *> *weights = [tasteOf(notes) weightsAt:kStart];
    double new = weights[SGDJKindSubject(SGDJKindNew)].doubleValue, popular = weights[SGDJKindSubject(SGDJKindPopular)].doubleValue;
    CHECK(new >= 0.5 && popular >= 0.3 && popular < 0.6 && weights[SGDJKindSubject(SGDJKindFamiliar)].doubleValue == 1, "a kind that is always skipped still comes, new music at least half as often (%.2f, %.2f)", new, popular);
    CHECK(weights[@"spotify:playlist:liked"].doubleValue > 0.5 && weights[@"spotify:playlist:skipped"].doubleValue < -0.5, "a playlist that is heard comes more often than one that is skipped");

    NSArray *sources = @[[SGDJSource source:@"known" kind:SGDJKindFamiliar], [SGDJSource source:@"popular" kind:SGDJKindPopular], [SGDJSource source:@"new" kind:SGDJKindNew]];
    NSUInteger plain = 0, less = 0;
    uint32_t seed = 1;
    __block uint32_t *random = &seed;
    double (^chance)(void) = ^double { *random = *random * 1664525 + 1013904223; return (*random >> 8) / (double)(1 << 24); };
    for (NSUInteger set = 0; set < 600; set++) {
        plain += [SGDJNextSource(sources, set, nil, nil, chance).uri isEqual:@"popular"];
        less += [SGDJNextSource(sources, set, nil, @{SGDJKindSubject(SGDJKindPopular): @0.3}, chance).uri isEqual:@"popular"];
    }
    CHECK(less < plain * 0.6 && less > plain * 0.15, "a kind with a chance of 0.3 gives up most of its turns (%lu of %lu)", (unsigned long)less, (unsigned long)plain);
    CHECK([SGDJNextSource(@[sources[1]], 0, nil, @{SGDJKindSubject(SGDJKindPopular): @0.3}, never).uri isEqual:@"popular"], "unless there is no other");
}

static void told(void) {
    printf("What the listener says:\n");
    NSMutableArray<SGDJNote *> *notes = [NSMutableArray array];
    for (int i = 0; i < 7; i++) [notes addObject:played(kStart - 20000 + i * 2000, @"a", 60)];
    SGDJTaste *taste = tasteOf(notes);
    taste.told = SGDJToldAlso(nil, artist(@"a"), @"A", SGDJWordMore, kStart);
    CHECK([taste drawTo:artist(@"a") at:kStart] > 2 && ![taste leavesOut:artist(@"a") at:kStart random:always] && !thought(taste, artist(@"a"), kStart), "goes before what was learned, and is no thought of the DJ's");
    CHECK([taste drawTo:artist(@"a") at:kStart + 900 * kDay] > 2, "and does not grow old");
    taste.told = SGDJToldAlso(taste.told, artist(@"a"), @"A", SGDJWordWrong, kStart);
    CHECK([taste drawTo:artist(@"a") at:kStart] == 1 && ![taste leavesOutAnyAt:kStart], "a wrong thought counts for nothing");
    taste.told = SGDJToldAlso(taste.told, artist(@"b"), @"B", SGDJWordLess, kStart);
    CHECK([taste neverPlays:artist(@"b")] && [taste leavesOut:artist(@"b") at:kStart random:never] && [taste leavesOutAnyAt:kStart], "an artist to leave out always is, heard or not");
    taste.told = SGDJToldAlso(taste.told, artist(@"a"), nil, SGDJWordNone, kStart);
    CHECK([taste leavesOutAnyAt:kStart] && taste.told.count == 1 && [taste drawTo:artist(@"a") at:kStart] < 1, "taken back, what was learned counts again");
    [taste forget:artist(@"a") at:kStart];
    CHECK([taste drawTo:artist(@"a") at:kStart] == 1, "forgotten, an artist is as if new");
    SGDJTaste *later = [[SGDJTaste alloc] initWithTold:nil forgot:@{artist(@"a"): @(kStart)}];
    for (SGDJNote *one in notes) [later take:one];
    CHECK([later drawTo:artist(@"a") at:kStart] == 1, "after a relaunch too");
    [later take:played(kStart + 100, @"a", 60)];
    CHECK([later drawTo:artist(@"a") at:kStart + 100] < 1, "and is learned anew");
    CHECK([NSPropertyListSerialization propertyList:taste.told isValidForFormat:NSPropertyListBinaryFormat_v1_0], "it can be stored");
}

static NSData *message(NSArray<SGPBField *> *fields) { return SGPBSerialize(fields); }
static BOOL reads(NSString *service, NSString *method, NSArray<SGPBField *> *fields, SGDJNoteKind what, NSArray<NSString *> *songs, NSString *context) {
    SGDJSave *save = SGDJSaveIn(service, method, message(fields));
    return save && save.what == what && [save.songs isEqual:songs] && (save.context == context || [save.context isEqual:context]);
}

static void saves(void) {
    printf("Spotify's calls:\n");
    NSString *collection = @"spotify.collection_esperanto.proto.CollectionService", *playlists = @"spotify.playlist_esperanto.proto.PlaylistService";
    NSString *a = @"spotify:track:a", *b = @"spotify:track:b", *list = @"spotify:playlist:p", *album = @"spotify:album:x";
    CHECK(reads(collection, @"Add", @[SGPBString(1, a), SGPBString(1, album)], SGDJNoteLiked, @[a], nil), "a like, and not an album's");
    CHECK(reads(collection, @"Add", @[SGPBBytes(2, message(@[SGPBString(1, a)])), SGPBBytes(2, message(@[SGPBString(1, b)]))], SGDJNoteLiked, @[a, b], nil), "in its other form");
    CHECK(reads(collection, @"Remove", @[SGPBString(1, a)], SGDJNoteUnliked, @[a], nil), "an unlike");
    CHECK(reads(collection, @"Ban", @[SGPBString(1, list), SGPBString(2, a)], SGDJNoteHidden, @[a], nil) && reads(collection, @"Unban", @[SGPBString(1, list), SGPBString(2, a)], SGDJNoteUnhidden, @[a], nil) &&
          reads(collection, @"BanInPlayContext", @[SGPBString(1, list), SGPBString(2, a)], SGDJNoteHidden, @[a], nil) && reads(collection, @"UnbanGlobal", @[SGPBString(1, a)], SGDJNoteUnhidden, @[a], nil), "a song hidden and shown again");
    NSArray *(^change)(NSString *) = ^(NSString *operation) { return @[SGPBString(1, list), SGPBBytes(2, message(@[SGPBString(1, operation), SGPBString(7, a), SGPBString(7, b)]))]; };
    CHECK(reads(playlists, @"Modify", change(@"add"), SGDJNoteAdded, @[a, b], list) && reads(playlists, @"Modify", change(@"remove"), SGDJNoteRemoved, @[a, b], list), "songs put into a playlist and taken out");
    CHECK(!SGDJSaveIn(playlists, @"Modify", message(change(@"move"))) && !SGDJSaveIn(collection, @"Add", message(@[SGPBString(1, album)])) && !SGDJSaveIn(collection, @"Contains", message(@[SGPBString(1, a)])) &&
          !SGDJSaveIn(playlists, @"Get", message(change(@"add"))) && !SGDJSaveIn(@"x", @"Add", message(@[SGPBString(1, a)])) && !SGDJSaveIn(collection, @"Add", nil) && !SGDJSaveIn(collection, @"Add", [@"no message" dataUsingEncoding:NSUTF8StringEncoding]),
          "any other call says nothing");
}

static void unlike(void) {
    printf("Songs for a search:\n");
    NSMutableArray<SGDJSource *> *sources = [NSMutableArray array];
    for (int i = 0; i < 12; i++) [sources addObject:[SGDJSource source:[NSString stringWithFormat:@"mix%d", i] kind:SGDJKindMix]];
    for (NSNumber *kind in @[@(SGDJKindPopular), @(SGDJKindNew), @(SGDJKindFamiliar)]) [sources addObject:[SGDJSource source:SGDJKindSubject(kind.integerValue) kind:kind.integerValue]];
    NSArray<SGDJSource *> *some = SGDJUnalike(sources, @"mix3", 8, always);
    NSArray *kinds = [some valueForKey:@"kind"];
    CHECK(some.count == 8 && [NSSet setWithArray:[some valueForKey:@"uri"]].count == 8 && [NSSet setWithArray:[kinds subarrayWithRange:NSMakeRange(0, 4)]].count == 4 && [kinds[3] integerValue] == SGDJKindMix,
          "each from another source, the kinds in turn, and that of the skipped set last");
    CHECK(![[some valueForKey:@"uri"] containsObject:@"mix3"], "not from the skipped source");
    CHECK(SGDJUnalike(@[sources[0]], nil, 8, always).count == 1 && !SGDJUnalike(@[], nil, 8, always).count, "from as many as there are");
}

// What SGDJLearning.m has from the rest of the mod.
static NSString *sWho;
static NSDictionary *sStored;
static BOOL sLearns = YES;
NSString *SGDJAccount(void) { return sWho; }
BOOL SGEnabled(NSString *key) { return sLearns; }
NSDictionary *SGDJKept(void) { return sStored ?: @{}; }
void SGDJKeep(NSDictionary<NSString *, id> *changes) {
    NSMutableDictionary *kept = [SGDJKept() mutableCopy];
    [kept addEntriesFromDictionary:changes];
    [kept removeObjectsForKeys:[changes allKeysForObject:NSNull.null]];
    sStored = kept;
}
static void signs(NSString *who, BOOL waits) {
    sWho = who;
    SGDJLearningTurns();
    if (waits) while (!SGDJTasteNow()) [NSRunLoop.currentRunLoop runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
}
static double drawn(NSString *by) { return [SGDJTasteNow() drawTo:artist(by) at:kStart]; }

static void accounts(void) {
    printf("Two accounts on one phone:\n");
    NSString *folder = SGDJLearningFolder = [NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
    NSString *mix = @"spotify:playlist:p";
    sStored = @{@"recent": @[@"r"], @"taste": @{mix: @2}, @"taps": @[@{@"at": @1}]};
    SGDJLearningBegin(nil);
    SGDJLearn(note(SGDJNoteLiked, kStart, @"early"));
    SGDJTell(artist(@"early"), @"early", SGDJWordLess);
    SGDJForgetAll();
    [SGDJNotebook flush];
    CHECK(!SGDJTasteNow() && !SGDJTold().count && !SGDJOwn().count && sStored[@"taste"] && ![NSFileManager.defaultManager fileExistsAtPath:folder], "while no account is known, nothing is learned, kept or erased");

    signs(@"aaaa", YES);
    CHECK([SGDJOwn()[@"taste"][mix] isEqual:@2] && SGDJOwn()[@"taps"] && !sStored[@"taste"] && !sStored[@"taps"] && sStored[@"recent"], "the scores of older versions go to the first account");
    SGDJLearn(note(SGDJNoteLiked, kStart, @"a"));
    SGDJLearn(note(SGDJNoteHidden, kStart + 1, @"h"));
    SGDJTell(artist(@"x"), @"x", SGDJWordLess);
    double liked = drawn(@"a");
    CHECK(liked > 1.5 && SGDJTasteNow().hidden.count == 1 && SGDJTasteNow().neverPlaysAny, "the first one is learned from");

    signs(nil, NO);
    SGDJLearn(note(SGDJNoteLiked, kStart, @"none"));
    CHECK(!SGDJTasteNow() && !SGDJTold().count, "signed out, nothing of it is left at hand");
    signs(@"bbbb", YES);
    CHECK(drawn(@"a") == 1 && drawn(@"none") == 1 && !SGDJTasteNow().hidden.count && !SGDJTasteNow().neverPlaysAny && !SGDJTold().count && !SGDJOwn().count && ![[SGDJTasteNow() thoughtsAt:kStart] count], "the second starts with nothing of the first one's");
    SGDJLearn(note(SGDJNoteLiked, kStart, @"b"));
    SGDJTell(artist(@"y"), @"y", SGDJWordMore);
    SGDJForget(artist(@"a"));

    signs(@"aaaa", NO);
    SGDJLearn(note(SGDJNoteLiked, kStart + 2, @"c"));   // before the file was read
    signs(@"bbbb", NO);
    signs(@"aaaa", YES);
    CHECK(drawn(@"a") == liked && drawn(@"b") == 1 && drawn(@"c") == liked && [SGDJTold().allKeys isEqual:@[artist(@"x")]] && !SGDJOwn()[@"forgot"], "the first has all of its own back, also what came while its file was read");

    signs(@"bbbb", YES);
    SGDJForgetAll();
    CHECK(drawn(@"b") == 1 && !SGDJOwn().count, "one forgets everything");
    signs(@"aaaa", YES);
    CHECK(drawn(@"a") == liked && SGDJTold().count == 1 && SGDJOwn()[@"taste"], "and the other's stays");
    signs(@"bbbb", YES);
    CHECK(drawn(@"b") == 1 && drawn(@"y") == 1, "forgotten also when its file is read again");
    sLearns = NO;
    SGDJLearn(note(SGDJNoteLiked, kStart, @"b"));
    CHECK(drawn(@"b") == 1, "nothing is learned while the switch is off");
    [SGDJNotebook flush];
    [NSFileManager.defaultManager removeItemAtPath:folder error:nil];
}

// What songs sound like: calm ones by artists who were never played before.
static void sounds(void) {
    printf("\nWhat songs sound like:\n");
    NSArray *calm = @[@"sound:Indie", @"sound:calm", @"sound:sad", @"sound:slow"], *lively = @[@"sound:Pop", @"sound:energetic", @"sound:fast"];
    int __block count = 0;
    SGDJNote *(^one)(SGDJNoteKind, NSArray *, double) = ^(SGDJNoteKind what, NSArray *traits, double heard) {
        count++;
        NSString *by = [NSString stringWithFormat:@"n%d", count];
        SGDJNote *note_ = what == SGDJNotePlayed ? played(kStart + 300 * count, by, heard) : note(what, kStart + 300 * count, by);
        note_.traits = traits;
        return note_;
    };
    double now = kStart + kDay;
    SGDJNote *kept = one(SGDJNotePlayed, calm, 200), *back = [SGDJNote noteOf:[kept.line stringByTrimmingCharactersInSet:NSCharacterSet.newlineCharacterSet]];
    CHECK([back.traits isEqual:calm] && [back.song isEqual:kept.song], "a line keeps the traits");
    NSArray *parts = [kept.line componentsSeparatedByString:@"\t"];
    SGDJNote *old = [SGDJNote noteOf:[[parts subarrayWithRange:NSMakeRange(0, 16)] componentsJoinedByString:@"\t"]];
    CHECK(old && !old.traits, "one from before has none, and is read");

    NSMutableArray *notes = [NSMutableArray array];
    for (int i = 0; i < 12; i++) {
        [notes addObject:one(SGDJNotePlayed, calm, 200)];
        [notes addObject:one(SGDJNotePlayed, lively, 40)];
    }
    SGDJTaste *taste = tasteOf(notes);
    double up = [taste leanTo:calm late:YES at:now], down = [taste leanTo:lively late:YES at:now];
    CHECK([taste leansAt:now] && up > 0.6 && down < -0.6, "finished calm songs and skipped lively ones: calm %.2f, lively %.2f", up, down);
    CHECK([taste leanTo:@[] late:YES at:now] == 0 && [taste leanTo:nil late:YES at:now] == 0 && [taste leanTo:@[@"sound:Jazz"] late:YES at:now] == 0, "a song of which nothing is known is as likely as ever");
    CHECK(fabs([taste leanTo:calm late:YES at:now + 720 * kDay]) < 0.05, "it goes back with time: %.2f after two years", [taste leanTo:calm late:YES at:now + 720 * kDay]);
    CHECK(thought(taste, @"sound:calm", now).likes && !thought(taste, @"sound:energetic", now).likes && thought(taste, @"sound:energetic", now).songs == 12, "the page says both");
    NSUInteger said = 0;
    for (SGDJThought *of in [taste thoughtsAt:now]) said += SGDJIsTrait(of.subject);
    CHECK(said && said <= SGDJTraitsMost, "%lu traits on it", (unsigned long)said);
    CHECK(![[taste weightsAt:now].allKeys filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"SELF BEGINSWITH 'sound:'"]].count, "and none among the playlists");

    // One song with four traits must not count four times.
    SGDJTaste *split = tasteOf(@[one(SGDJNoteLiked, calm, 0)]), *whole = tasteOf(@[one(SGDJNoteLiked, @[@"sound:calm"], 0)]);
    double four = [split leanTo:calm late:YES at:now], single = [whole leanTo:@[@"sound:calm"] late:YES at:now];
    CHECK(four > 0 && four <= single + 1e-9, "a like is split: %.2f with four traits, %.2f with one", four, single);
    SGDJTaste *undone = tasteOf(@[one(SGDJNoteLiked, calm, 0), one(SGDJNoteUnliked, calm, 0)]);
    CHECK(fabs([undone leanTo:calm late:YES at:now]) < 0.03, "and an unlike takes it back");
    NSMutableArray *likes = [NSMutableArray array];
    for (int i = 0; i < 60; i++) [likes addObject:one(SGDJNoteLiked, calm, 0)];
    double fan = [tasteOf(likes) leanTo:@[@"sound:calm"] late:YES at:kStart + 300 * count];
    CHECK(fabs(fan - 1.4) < 0.02, "60 likes take a trait to 0.7 and no further: %.2f", fan);
    // The artist's score does not get less for it.
    SGDJNote *plain = one(SGDJNoteLiked, nil, 0), *full = one(SGDJNoteLiked, calm, 0);
    CHECK([tasteOf(@[plain]) drawTo:plain.artist at:plain.at] == [tasteOf(@[full]) drawTo:full.artist at:full.at], "a like says as much for the artist as before");

    taste.told = SGDJToldAlso(nil, @"sound:calm", nil, SGDJWordLess, now);
    CHECK([taste leanTo:@[@"sound:calm"] late:YES at:now] == -2.4 && !thought(taste, @"sound:calm", now), "what the listener says goes first");
    taste.told = SGDJToldAlso(nil, @"sound:calm", nil, SGDJWordWrong, now);
    CHECK([taste leanTo:@[@"sound:calm"] late:YES at:now] == 0, "no preference is none");
    taste.told = nil;
    [taste forget:@"sound:calm" at:now];
    CHECK([taste leanTo:@[@"sound:calm"] late:YES at:now] == 0, "and it can be forgotten");

    // The draw for a set, with the scores of one who likes calm songs and of one who likes both.
    NSMutableArray *songs = [NSMutableArray array];
    for (int i = 0; i < 14; i++) [songs addObject:[NSString stringWithFormat:@"%s%d", i % 2 ? "calm" : "lively", i]];
    NSMutableArray *both = [NSMutableArray array];
    for (int i = 0; i < 24; i++) [both addObject:one(SGDJNotePlayed, i % 2 ? calm : lively, i % 3 ? 200 : 40)];
    srand48(3);
    double (^share)(SGDJTaste *) = ^(SGDJTaste *of) {
        double sum = 0;
        for (int round = 0; round < 2000; round++) {
            NSArray *set = SGDJLeaned(songs, YES, 7, ^(NSString *song) { return [of leanTo:[song hasPrefix:@"calm"] ? calm : lively late:YES at:now]; }, ^{ return drand48(); });
            if (set.count != 7 || [NSSet setWithArray:set].count != 7 || ![set[0] isEqual:songs[0]]) return -1.0;
            for (NSString *song in set) sum += [song hasPrefix:@"calm"];
        }
        return sum / 14000;
    };
    double fond = share(tasteOf(notes)), mixed = share(tasteOf(both));
    CHECK(fond > 0.55 && fond < 0.85, "more calm songs come, and others still do: %.0f %%", 100 * fond);
    CHECK(mixed > 0.38 && mixed < 0.62, "and one who likes both gets both: %.0f %%", 100 * mixed);
    // One who skips nearly all, but calm songs less.
    NSMutableArray *few = [NSMutableArray array];
    for (int i = 0; i < 60; i++) [few addObject:one(SGDJNotePlayed, i % 2 ? calm : lively, i % 2 && i % 6 == 1 ? 200 : 40)];
    double picky = share(tasteOf(few));
    CHECK(picky > 0.52, "one who skips nearly all still gets what they skip less: %.0f %%", 100 * picky);
    CHECK([SGDJLeaned(@[@"a", @"b"], NO, 7, ^(NSString *song) { return 0.0; }, ^{ return 0.0; }) isEqual:(@[@"a", @"b"])], "too few songs all come");
}

// In New York on a day of January 2027, whose 16th is a Saturday.
static double on(NSInteger day, NSInteger hour) {
    NSDateComponents *date = [NSDateComponents new];
    date.year = 2027; date.month = 1; date.day = day; date.hour = hour; date.timeZone = sZone;
    return [[NSCalendar calendarWithIdentifier:NSCalendarIdentifierGregorian] dateFromComponents:date].timeIntervalSince1970;
}

static void moment(void) {
    printf("The moment:\n");
    sZone = [NSTimeZone timeZoneWithName:@"America/New_York"];
    CHECK(!SGDJIsLate(on(16, 21), sZone) && SGDJIsLate(on(16, 22), sZone) && SGDJIsLate(on(17, 0), sZone) && SGDJIsLate(on(17, 4), sZone) && !SGDJIsLate(on(17, 5), sZone) && !SGDJIsLate(on(17, 12), sZone), "late is from ten to five, where the listener is");
    CHECK(SGDJFitsMoment(@"Peaceful Morning Mix", on(16, 8), sZone, NO) == 1 && SGDJFitsMoment(@"Peaceful Morning Mix", on(16, 20), sZone, NO) == -1 && SGDJFitsMoment(@"Wake Up Mix", on(16, 23), sZone, NO) == -1, "a morning list is for the morning");
    CHECK(SGDJFitsMoment(@"Evening Mix", on(16, 19), sZone, NO) == 1 && SGDJFitsMoment(@"Late Night Mix", on(17, 1), sZone, NO) == 1 && SGDJFitsMoment(@"Late Night Mix", on(17, 9), sZone, NO) == -1 && SGDJFitsMoment(@"Sleep Mix", on(17, 14), sZone, NO) == -1, "so are those for the evening, the night and sleep");
    CHECK(SGDJFitsMoment(@"Saturday Mix", on(16, 14), sZone, NO) == 1 && SGDJFitsMoment(@"Saturday Mix", on(17, 2), sZone, NO) == 1 && SGDJFitsMoment(@"Saturday Mix", on(17, 14), sZone, NO) == -1 && SGDJFitsMoment(@"Saturday Night Mix", on(16, 14), sZone, NO) == -1, "a Saturday goes on until its night is over");
    CHECK(SGDJFitsMoment(@"Weekend Mix", on(15, 14), sZone, NO) == -1 && SGDJFitsMoment(@"Weekend Mix", on(15, 18), sZone, NO) == 1 && SGDJFitsMoment(@"Weekend Mix", on(18, 2), sZone, NO) == 1 && SGDJFitsMoment(@"Weekend Mix", on(18, 9), sZone, NO) == -1, "and the weekend from Friday evening to Sunday night");
    CHECK(SGDJFitsMoment(@"Road Trip Mix", on(16, 14), sZone, YES) == 1 && !SGDJFitsMoment(@"Road Trip Mix", on(16, 14), sZone, NO) && SGDJFitsMoment(@"Morning Commute Mix", on(16, 20), sZone, YES) == -1, "a road trip is for the car, and plays elsewhere too");
    CHECK(!SGDJFitsMoment(@"Cooking Mix", on(16, 3), sZone, YES) && !SGDJFitsMoment(@"Mornington Crescent", on(16, 20), sZone, NO) && !SGDJFitsMoment(@"Mix für den Morgen", on(16, 20), sZone, NO) && !SGDJFitsMoment(nil, on(16, 3), sZone, NO), "other names say nothing");

    NSArray *calm = @[@"sound:Pop", @"sound:calm"], *lively = @[@"sound:Pop", @"sound:energetic"];
    double day = on(16, 15), night = on(16, 23);
    double (^apart)(SGDJTaste *, double) = ^(SGDJTaste *taste, double at) { return [taste leanTo:calm late:YES at:at] - [taste leanTo:lively late:YES at:at]; };
    CHECK(!apart(tasteOf(@[]), day) && ![tasteOf(@[]) leansAt:day] && apart(tasteOf(@[]), night) > 0.4 && apart(tasteOf(@[]), night) < 1 && ![tasteOf(@[]) leanTo:calm late:NO at:night] && ![tasteOf(@[]) leanTo:@[@"sound:Pop"] late:YES at:night], "late, calm songs are a little likelier: %.2f", apart(tasteOf(@[]), night));
    // Plays of the last 20 days at `hour`: those with `kept` to their end, the others left after 60 s.
    SGDJTaste *(^after)(NSInteger, NSArray *) = ^(NSInteger hour, NSArray *kept) {
        NSMutableArray<SGDJNote *> *notes = [NSMutableArray array];
        for (int i = 0; i < 40; i++) {
            NSArray *of = i % 2 ? calm : lively;
            SGDJNote *one = played(on(16, hour) - (20 - i / 2) * kDay + i % 2 * 300, i % 2 ? @"c" : @"l", of == kept ? 200 : 60);
            one.traits = of;
            [notes addObject:one];
        }
        return tasteOf(notes);
    };
    SGDJTaste *owl = after(23, lively), *early = after(15, lively), *quiet = after(23, calm);
    CHECK(apart(owl, night) < -0.5, "one whose late plays are lively keeps them: %.2f", apart(owl, night));
    CHECK(apart(early, night) < 0 && apart(early, night) > apart(early, day), "one who likes lively songs by day still gets them late, a little less: %.2f and %.2f", apart(early, day), apart(early, night));
    CHECK(apart(quiet, night) > apart(tasteOf(@[]), night), "and one who wants it calm gets it calmer");
    SGDJTaste *forgotten = after(23, lively);
    [forgotten forget:@"sound:calm" at:night];
    [forgotten forget:@"sound:energetic" at:night];
    CHECK(fabs(apart(forgotten, night) - apart(tasteOf(@[]), night)) < 1e-9, "forgetting a trait forgets its late score");
    SGDJNote *before = played(on(16, 23) - kDay, @"l", 200);
    before.traits = lively;
    [forgotten take:before];
    CHECK(fabs([forgotten leanTo:@[@"sound:energetic"] late:YES at:night] - [tasteOf(@[]) leanTo:@[@"sound:energetic"] late:YES at:night]) < 1e-9, "and a play from before does not bring it back");
    owl.told = SGDJToldAlso(nil, @"sound:energetic", nil, SGDJWordWrong, night);
    CHECK([owl leanTo:@[@"sound:energetic"] late:YES at:night] == 0, "no preference is none at night too");
    owl.told = nil;
    BOOL shown = NO;
    for (NSString *subject in [owl weightsAt:night]) shown |= [subject hasPrefix:@"late:"];
    for (SGDJThought *thought in [owl thoughtsAt:night]) shown |= [thought.subject hasPrefix:@"late:"];
    CHECK(!shown, "the hour's own scores are on no page and weigh no list");
}

// A song of 200 s as Spotify describes it, 70 values a second: `parts` are @[from, to, value], and the rest has no voice.
static double singsAt(NSArray<NSArray *> *parts) {
    NSMutableData *values = [NSMutableData dataWithLength:14000];
    for (NSArray *part in parts) for (int i = [part[0] doubleValue] * 70; i < [part[1] doubleValue] * 70; i++) ((uint8_t *)values.mutableBytes)[i] = [part[2] intValue];
    float rate = 22050;
    SGPBField *samples = [SGPBField new];
    samples.number = 1; samples.wire = 5; samples.payload = [NSData dataWithBytes:&rate length:4];
    return SGDJLateSinging(SGPBParse(SGPBSerialize(@[samples, SGPBVarint(4, 315), SGPBBytes(5, values)])));
}
static void singing(void) {
    printf("Where a song sings:\n");
    CHECK(fabs(singsAt(@[@[@30, @90, @90]]) - 30) < 0.1, "after 30 s without a voice");
    CHECK(!singsAt(@[@[@12, @90, @90]]), "an intro under 15 s is short");
    CHECK(!singsAt(@[]) && !SGDJLateSinging(@[]), "nothing sung, or no data");
    CHECK(!singsAt(@[@[@70, @190, @90]]), "a song that sings after a minute starts at its beginning");
    CHECK(!singsAt(@[@[@8, @8.3, @30], @[@30, @90, @90]]), "and so does one with something faint in what would be left out");
    CHECK(singsAt(@[@[@26, @26.3, @30], @[@30, @90, @90]]) > 29, "which can be in the seconds that stay");
    CHECK(!singsAt(@[@[@20, @21, @90], @[@50, @90, @90]]), "a shout is not the singing");
    CHECK(!singsAt(@[@[@30, @90, @120]]), "values that are none of these");
}

// What was written down of the song "x", as {letter, day, end, kind}.
static SGDJTaste *found(NSArray<NSArray *> *lines) {
    NSMutableArray *notes = [NSMutableArray array];
    for (NSArray *line in lines) {
        SGDJNote *one = note([line[0] characterAtIndex:0], kStart + [line[1] doubleValue] * 86400, @"a");
        one.song = @"spotify:track:x";
        one.end = [line[2] integerValue];
        one.kind = [line[3] integerValue];
        [notes addObject:one];
    }
    return tasteOf(notes);
}
static NSString *dueOn(SGDJTaste *taste) {
    NSMutableArray *days = [NSMutableArray array];
    for (int day = 0; day < 200; day++) if ([taste findsDueAt:kStart + day * 86400 + 60].count != [taste findsDueAt:kStart + (day - 1) * 86400 + 60].count) [days addObject:@(day)];
    return [days componentsJoinedByString:@"-"];
}
static void finds(void) {
    printf("Good finds:\n");
    NSArray *new = @[@"p", @0, @(SGDJEndFinished), @(SGDJKindNew)], *back = @[@"p", @6, @(SGDJEndFinished), @(SGDJKindFamiliar)], *again = @[@"p", @21, @(SGDJEndFinished), @(SGDJKindFamiliar)];
    CHECK([dueOn(found(@[new])) isEqualToString:@"5-60"], "a new song that was heard to its end comes back after 5 days, but not after 60: %s", dueOn(found(@[new])).UTF8String);
    CHECK([dueOn(found(@[new, back])) isEqualToString:@"20-66"], "once more, 14 days after that: %s", dueOn(found(@[new, back])).UTF8String);
    CHECK(!dueOn(found(@[new, back, again])).length && !found(@[new, back, again]).finds.count, "and no third time");
    BOOL ends = YES;
    for (NSArray *line in @[@[@"p", @6, @(SGDJEndSkipped), @(SGDJKindFamiliar)], @[@"p", @6, @(SGDJEndSearched), @(SGDJKindMix)], @[@"l", @1, @0, @-1], @[@"h", @1, @0, @-1], @[@"a", @1, @0, @-1], @[@"o", @1, @0, @-1], @[@"o", @1, @1, @-1], @[@"q", @1, @0, @-1]])
        ends &= !found(@[new, line]).finds.count && !found(@[new, line, @[@"p", @8, @0, @(SGDJKindNew)]]).finds.count;
    CHECK(ends, "one skip ends it, and so does a like, a playlist, hiding it, or the listener playing or queueing it, for good");
    CHECK(found(@[new, @[@"p", @6, @(SGDJEndOther), @(SGDJKindFamiliar)]]).finds.count == 1, "other music in the middle of it does not");
    BOOL none = YES;
    for (NSArray *line in @[@[@"p", @0, @(SGDJEndSkipped), @(SGDJKindNew)], @[@"p", @0, @(SGDJEndOther), @(SGDJKindNew)], @[@"p", @0, @0, @(SGDJKindFamiliar)], @[@"p", @0, @0, @(SGDJKindNow)], @[@"p", @0, @0, @-1], @[@"o", @0, @0, @-1], @[@"l", @0, @0, @-1]]) none &= !found(@[line]).finds.count && !found(@[line, @[@"p", @1, @0, @(SGDJKindNew)]]).finds.count;
    CHECK(none, "a song that was skipped, left or known the first time is none, then or later");
    SGDJNote *asked = played(kStart, @"a", 200), *asleep = played(kStart, @"b", 200);
    asked.asked = YES;
    asleep.alone = 3;
    CHECK(!tasteOf(@[asked, asleep]).finds.count, "nor one that was asked for, or that played to an empty room");
    SGDJNote *opens = played(kStart, @"a", 200), *searched = played(kStart, @"b", 200);
    opens.kind = SGDJKindRadio;
    opens.source = SGDJStation(opens.song);
    searched.source = SGDJTasters;
    CHECK(!tasteOf(@[opens, searched]).finds.count, "nor the known song that its own radio starts with, or one of a search");
    SGDJNote *request = played(kStart + 6 * 86400, @"a", 200), *before = played(kStart, @"a", 200);
    request.song = before.song;
    request.asked = YES;
    CHECK(tasteOf(@[before]).finds.count == 1 && !tasteOf(@[before, request]).finds.count, "and asking for one ends it");
    // Three new ones a day for 40 days, and one that came back 15 days ago.
    NSMutableArray *many = [NSMutableArray array];
    for (int one = 0; one < 120; one++) [many addObject:played(kStart + one * 28800, @"m", 200)];
    SGDJNote *second = played(kStart + 25 * 86400, @"m", 200);
    second.song = [many[3] song];
    second.kind = -1;
    [many addObject:second];
    NSArray<NSString *> *due = [tasteOf(many) findsDueAt:kStart + 40 * 86400];
    CHECK(due.count > 100 && [due[0] isEqualToString:second.song], "one that came back once goes before %lu others", (unsigned long)due.count - 1);
    CHECK([due[1] isEqualToString:[many[105] song]], "then the newest of them, which played 5 days ago, not the one that is nearly given up");
}

// The X on a song of the DJ's is written down as a hidden song, and so is Spotify's own.
static void refused(void) {
    printf("Refused songs:\n");
    NSString *folder = SGDJLearningFolder = [NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
    NSArray *traits = @[@"sound:calm", @"sound:slow", @"sound:sad", @"sound:Jazz"];
    SGDJNote *x = note(SGDJNoteHidden, kStart, @"x"), *skip = played(kStart, @"x", 60), *less = nil;
    x.title = @"Paper\tMoon";
    x.traits = skip.traits = traits;
    skip.source = nil; skip.kind = -1;
    less = [SGDJNote noteOf:[x.line stringByTrimmingCharactersInSet:NSCharacterSet.newlineCharacterSet]];
    CHECK([less.title isEqualToString:@"Paper Moon"] && [less.traits isEqual:traits] && !skip.title, "its title is written down for the page");
    double by = [tasteOf(@[x]) drawTo:artist(@"x") at:kStart], bySkip = [tasteOf(@[skip]) drawTo:artist(@"x") at:kStart];
    double sound = [tasteOf(@[x]) leanTo:traits late:NO at:kStart], soundSkip = [tasteOf(@[skip]) leanTo:traits late:NO at:kStart];
    printf("      the artist's radio: %.2f times as likely, %.2f after a skip; its traits: %.2f, %.2f after a skip\n", by, bySkip, sound, soundSkip);
    CHECK(by < bySkip && bySkip < 1 && sound < soundSkip && soundSkip < 0, "it says more against the artist and the traits than a skip");
    SGDJTaste *once = tasteOf(@[x]), *never_ = tasteOf(@[]);
    never_.told = SGDJToldAlso(nil, artist(@"x"), @"x", SGDJWordLess, kStart);
    CHECK(![once leavesOut:artist(@"x") at:kStart random:always] && !once.neverPlaysAny && by > 1.5 * [never_ drawTo:artist(@"x") at:kStart], "and far less than leaving the artist out, who still plays");
    SGDJNote *twin = note(SGDJNoteHidden, kStart, @"x");
    twin.traits = traits;
    CHECK([tasteOf(@[x, twin]) drawTo:artist(@"x") at:kStart] == by, "the same song refused twice counts once");

    sLearns = YES;
    signs(@"xone", YES);
    SGDJLearn(note(SGDJNoteLiked, kStart - 2, @"x"));
    SGDJLearn(played(kStart - 1, @"x", 200));
    double was = drawn(@"x");
    NSString *path = [folder stringByAppendingPathComponent:@"DJ-xone.tsv"];
    [SGDJNotebook flush];
    NSString *before = [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:nil];
    SGDJLearn(x);
    CHECK(SGDJTasteNow().hidden.count == 1 && [SGDJTasteNow().hiddenNotes[0].title length] && drawn(@"x") < was, "a refused song is known at once");
    SGDJSource *source = [SGDJSource source:@"spotify:playlist:p" kind:SGDJKindMix];
    BOOL came = NO;
    for (int i = 0; i < 50; i++) {
        source.tracks = @[@"spotify:track:1", x.song, @"spotify:track:2"];
        came |= [SGDJPickSongs(source, SGDJTasteNow().hidden, 3, ^{ return (double)arc4random_uniform(1000) / 1000; }) containsObject:x.song];
    }
    CHECK(!came, "and the DJ does not pick it");
    SGDJChoice *choice = [SGDJChoice new];
    choice.heard = SGDJHeardSong;
    choice.first = x.song;
    SGDJSource *request = [SGDJSource source:SGDJRequested kind:SGDJKindNow];
    request.tracks = @[@"spotify:track:1", @"spotify:track:2"];   // playRequest leaves hidden ones out
    request.first = x.song;
    CHECK([SGDJPickAsked(request, @[], NSSet.set, 10)[0] isEqualToString:x.song] && [SGDJSongsToQueue(choice, @[], @[]) isEqual:@[x.song]], "but plays or queues it when it is asked for by name");

    signs(@"xtwo", YES);
    CHECK(!SGDJTasteNow().hidden.count && drawn(@"x") == 1, "another account knows nothing of it");
    signs(@"xone", YES);
    CHECK(SGDJTasteNow().hidden.count == 1 && drawn(@"x") < was, "and it is still refused after a relaunch");

    __block BOOL done = NO;
    SGDJTakeBack(@"spotify:track:other", nil);
    SGDJTakeBack(x.song, ^{ done = YES; });
    SGDJLearn(note(SGDJNoteLiked, kStart + 1, @"y"));   // while the file is read again
    for (int i = 0; i < 200 && !done; i++) [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
    [SGDJNotebook flush];
    NSString *after = [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:nil];
    id out = nil;
    [[NSURL fileURLWithPath:path] getResourceValue:&out forKey:NSURLIsExcludedFromBackupKey error:nil];
    CHECK(done && !SGDJTasteNow().hidden.count && drawn(@"x") == was && drawn(@"y") > 1 && [after hasPrefix:before] && ![after containsString:x.song] && [out boolValue], "undone, nothing of it is left, and what came meanwhile is");
    done = NO;
    SGDJLearn(note(SGDJNoteLiked, NSDate.date.timeIntervalSince1970 - 10, @"z"));
    SGDJLearn(x);
    SGDJTakeBack(x.song, ^{ done = YES; });
    SGDJForget(artist(@"z"));
    for (int i = 0; i < 200 && !done; i++) [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
    CHECK(done && drawn(@"z") == 1 && drawn(@"y") > 1, "an artist forgotten while one is taken back stays forgotten");
    done = NO;
    SGDJLearn(x);
    SGDJTakeBack(x.song, ^{ done = YES; });
    SGDJForgetAll();
    for (int i = 0; i < 200 && !done; i++) [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
    CHECK(done && drawn(@"x") == 1 && !SGDJTasteNow().hidden.count, "everything forgotten while one is taken back stays forgotten");

    NSMutableDictionary *kept = [NSMutableDictionary dictionaryWithDictionary:sStored];
    CHECK(SGDJLearnsNow(), "it learns");
    double now = NSDate.date.timeIntervalSince1970;
    SGDJKeep(@{@"nights": SGDJNightBegins(nil, now, NSTimeZone.localTimeZone)});
    CHECK(!SGDJLearnsNow(), "but nothing with Not me tonight on");
    sStored = kept;
    sLearns = NO;
    CHECK(!SGDJLearnsNow(), "nor with the switch off");
    sLearns = YES;
    [SGDJNotebook flush];
    [NSFileManager.defaultManager removeItemAtPath:folder error:nil];
}

#pragma mark - What a better model needs

static SGPBField *number(uint32_t field, uint8_t wire, const void *bytes, NSUInteger length) {
    SGPBField *one = [SGPBField new];
    one.number = field;
    one.wire = wire;
    one.payload = [NSData dataWithBytes:bytes length:length];
    return one;
}
static uint64_t zigzag(int64_t value) { return (uint64_t)(value << 1) ^ (uint64_t)(value >> 63); }
static SGPBField *word(NSString *text, float weight, uint8_t kind) { return SGPBBytes(1, message(@[SGPBString(1, text), number(2, 5, &weight, 4), number(3, 2, &kind, 1)])); }

// A song as Spotify's three answers say it.
static SGDJSong *factsOf(NSString *address, double at) {
    SGDJSong *song = [SGDJSong new];
    song.song = address;
    song.at = at;
    uint8_t gid[16] = {1, 2, 3};
    NSData *some = [NSData dataWithBytes:gid length:16];
    double tempo = 128.5;
    [song read:SGPBParse(message(@[SGPBString(2, @"Title"), SGPBBytes(3, message(@[SGPBBytes(1, some), SGPBVarint(4, 2), SGPBBytes(6, message(@[SGPBVarint(1, zigzag(2011)), SGPBVarint(2, zigzag(3))]))])),
        SGPBBytes(4, message(@[SGPBBytes(1, some)])), SGPBBytes(4, message(@[SGPBBytes(1, some)])), SGPBVarint(7, zigzag(241500)), SGPBVarint(8, zigzag(63)), SGPBVarint(9, 1),
        SGPBBytes(10, message(@[SGPBString(1, @"isrc"), SGPBString(2, @"USABC9912345")])), SGPBVarint(18, 1), SGPBString(22, @"es"), SGPBString(28, @"Live\tin Rome")])) kind:SGMetadataTrack];
    [song read:SGPBParse(message(@[number(1, 1, &tempo, 8), SGPBBytes(2, message(@[SGPBString(1, @"F#"), SGPBVarint(2, 1), SGPBBytes(3, message(@[SGPBString(1, @"11A")]))]))])) kind:SGDJMetadataTempo];
    [song read:SGPBParse(message(@[word(@"calm", 0.4, 2), word(@"rock: soft", 0.9, 1)])) kind:SGDJMetadataWords];
    return song;
}
static NSString *bare(NSString *line) { return [line stringByTrimmingCharactersInSet:NSCharacterSet.newlineCharacterSet]; }
static NSDictionary<NSString *, SGDJSong *> *songsOf(SGDJSongbook *book, SGDJNotebook *history) {
    __block NSDictionary *got = nil;
    [history read:^id(NSArray<SGDJNote *> *notes) { return book.songs; } then:^(id songs) { got = songs; }];
    while (!got) [NSRunLoop.currentRunLoop runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
    return got;
}

static void records(void) {
    printf("\nWhat is written down for a better model:\n");
    SGDJNote *one = played(kStart, @"a", 71);
    NSString *old = [[[bare(one.line) componentsSeparatedByString:@"\t"] subarrayWithRange:NSMakeRange(0, 18)] componentsJoinedByString:@"\t"];
    one.zone = -300; one.lasted = 95; one.list = @"playlist"; one.start = SGDJStartNext; one.states = @"sf"; one.ahead = 40; one.back = 12; one.again = 2;
    SGDJOdds *odds = [SGDJOdds new];
    odds.ofSource = 0.125; odds.ofSong = 0.3; odds.sources = 9; odds.songs = 50;
    odds.ends = 0.625; odds.worth = -1.5; odds.rules = 7; odds.known = YES;
    one.odds = odds;
    one.cut = SGDJCutDevice;
    SGDJNote *back = [SGDJNote noteOf:bare(one.line)];
    CHECK(back.zone == -300 && back.lasted == 95 && [back.list isEqual:@"playlist"] && [back.start isEqual:@"n"] && [back.states isEqual:@"sf"] && back.ahead == 40 && back.back == 12 && back.again == 2 &&
          back.odds.ofSource == 0.125 && back.odds.ofSong == 0.3 && back.odds.sources == 9 && back.odds.songs == 50 && back.odds.ends == 0.625 && back.odds.worth == -1.5 && back.odds.rules == 7 && back.odds.known && [back.cut isEqual:@"d"], "a line has how the song was left and how likely it was picked");
    SGDJNote *before = [SGDJNote noteOf:old];
    CHECK(before.heard == 71 && !before.list && !before.odds && !before.lasted, "a line of an older version is read without that");
    CHECK([[bare(one.line) componentsSeparatedByString:@"\t"] count] == 28 && [bare(one.line) hasPrefix:old], "and an older version finds its own fields where they were");
    CHECK([[SGDJNote noteOf:[bare(one.line) stringByAppendingString:@"\tnewer\t7"]].line isEqual:[bare(one.line) stringByAppendingString:@"\tnewer\t7\n"]], "what a newer version added stays when the file is written anew");

    SGDJSong *song = factsOf(@"spotify:track:f", kStart), *read = [SGDJSong songOf:bare(song.line)];
    BOOL (^whole)(SGDJSong *) = ^BOOL(SGDJSong *of) {
        return of.tempo == 128.5 && of.pitch == 6 && of.mode == 1 && of.key == 10 && of.artists.count == 2 && [of.album hasPrefix:@"spotify:album:"] && of.albumType == 2 && [of.date isEqual:@"2011-03"] && of.length == 241.5 && of.popularity == 63 &&
            of.strong && of.lyrics && [of.language isEqual:@"es"] && [of.version hasPrefix:@"Live"] && [of.recording isEqual:@"USABC9912345"] && of.sung == -1 && fabs([of.words[@"calm"] doubleValue] - 0.4) < 0.001;
    };
    CHECK(whole(song), "Spotify's answer is read");
    CHECK(whole(read) && [read.song isEqual:song.song] && read.at == kStart && [read.line isEqual:song.line] && [read.traits isEqual:song.traits] && read.lively == song.lively, "and is the same from its line, with the same traits");
    CHECK([song.wordList isEqual:@"rock  soft:90:1;calm:40:2"] && ![song.line containsString:@"Title"], "each word has its weight and what it is, and no title is written");
    CHECK(![SGDJSong songOf:@""] && ![SGDJSong songOf:@"spotify:track:a\t1"], "half a line is none");

    NSString *folder = [NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString], *path = [folder stringByAppendingPathComponent:@"songs.tsv"];
    SGDJNotebook *history = [[SGDJNotebook alloc] initWithPath:[folder stringByAppendingPathComponent:@"h.tsv"]];
    SGDJSongbook *book = [[SGDJSongbook alloc] initWithPath:path];
    CHECK([[SGDJSong songOf:[bare(song.line) stringByAppendingString:@"\tnewer\tstill"]].line isEqualToString:[bare(song.line) stringByAppendingString:@"\tnewer\tstill\n"]], "what a newer version wrote of a song stays");
    SGDJSong *later = factsOf(@"spotify:track:f", kStart + 9);
    later.popularity = 70;
    [book add:@[song, factsOf(@"spotify:track:g", kStart)]];
    [book add:@[later]];
    NSDictionary<NSString *, SGDJSong *> *songs = songsOf(book, history);
    id out = nil;
    [[NSURL fileURLWithPath:path] getResourceValue:&out forKey:NSURLIsExcludedFromBackupKey error:nil];
    CHECK(songs.count == 2 && songs[@"spotify:track:f"].popularity == 70 && [out boolValue], "a song is kept once, as it was said last, and not in a backup");
    NSMutableString *many = [NSMutableString string];
    for (int i = 0; i < SGDJSongsMost + 40; i++) [many appendString:factsOf([NSString stringWithFormat:@"spotify:track:%d", i], kStart).line];
    [many appendString:factsOf(@"spotify:track:0", kStart + 1).line];
    [many writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:nil];
    double clock = CFAbsoluteTimeGetCurrent();
    songs = songsOf(book, history);
    double took = CFAbsoluteTimeGetCurrent() - clock;
    songs = songsOf(book, history);
    out = nil;
    NSURL *url = [NSURL fileURLWithPath:path];
    [url getResourceValue:&out forKey:NSURLIsExcludedFromBackupKey error:nil];
    CHECK(songs.count == SGDJSongsMost && songs[@"spotify:track:0"] && !songs[@"spotify:track:1"] && [out boolValue], "%d songs at most, and the oldest go first (%.2f s to read on this Mac)", SGDJSongsMost, took);
    [book erase];
    CHECK(!songsOf(book, history).count, "erased, nothing is left");
    [NSFileManager.defaultManager removeItemAtPath:folder error:nil];
    CHECK([SGDJListOf(@"spotify:user:someone:collection") isEqual:@"liked"] && [SGDJListOf(@"spotify:album:x") isEqual:@"album"] && [SGDJListOf(@"spotify:internal:vitrine-dj:1") isEqual:@"dj"] && [SGDJListOf(@"spotify:user:someone") isEqual:@"other"] && [SGDJListOf(nil) isEqual:@"other"],
          "where a song played from is a word, never a name");
    for (NSNumber *what in @[@(SGDJNoteAutoplay), @(SGDJNoteElse)]) {
        SGDJNote *find = played(kStart - kDay, @"a", 200), *heard = note((SGDJNoteKind)what.integerValue, kStart, @"a");
        heard.end = SGDJEndFinished;
        heard.song = find.song;
        SGDJTaste *taste = tasteOf(@[find, heard]);
        CHECK([taste drawTo:artist(@"a") at:kStart] < [tasteOf(@[find]) drawTo:artist(@"a") at:kStart - 1] && ![taste hasPlayed:@"spotify:track:none"] && !taste.finds.count && tasteOf(@[find]).finds.count == 1,
              "%s is written down and moves no score, and a song of it is no find any more", what.integerValue == SGDJNoteElse ? "what the listener plays without the DJ" : "what Autoplay plays");
    }
}

// The tempo, the years, the language and how many people play a song.
static void numbers(void) {
    printf("\nWhat the numbers of a song say:\n");
    SGDJParts counts = SGDJCounts;
    SGDJCounts.unsure = SGDJCounts.likes = 0;
    SGDJSong *(^song)(double, NSString *, NSString *, NSInteger) = ^(double tempo, NSString *date, NSString *language, NSInteger popularity) {
        SGDJSong *one = [SGDJSong new];
        one.tempo = tempo; one.date = date; one.language = language; one.popularity = popularity;
        return one;
    };
    __block int count = 0;
    SGDJNote *(^with)(SGDJSong *, double) = ^(SGDJSong *facts, double heard) {
        count++;
        SGDJNote *one = played(kStart - kDay + 300 * count, [NSString stringWithFormat:@"m%d", count], heard);
        one.facts = facts;
        return one;
    };
    double now = kStart;
    double (^lean)(SGDJTaste *, SGDJSong *) = ^(SGDJTaste *taste, SGDJSong *one) {
        SGDJNote *asked = [SGDJNote new];
        asked.at = now;
        asked.kind = -1;
        asked.facts = one;
        return [taste worthOf:asked late:NO];
    };
    SGDJSong *(^beats)(double) = ^(double tempo) { return song(tempo, nil, nil, -1); }, *(^from)(NSString *) = ^(NSString *date) { return song(0, date, nil, -1); }, *(^in)(NSString *) = ^(NSString *language) { return song(0, nil, language, -1); },
        *(^known)(NSInteger) = ^(NSInteger popularity) { return song(0, nil, nil, popularity); };
    NSMutableArray *notes = [NSMutableArray array];
    for (int i = 0; i < 15; i++) {
        [notes addObject:with(song(91, @"1991-02-01", @"es", 5), 200)];
        [notes addObject:with(song(128, @"2020", @"en", 90), 40)];
    }
    SGDJTaste *taste = tasteOf(notes);
    CHECK(lean(taste, beats(91)) > 0.15 && fabs(lean(taste, beats(182)) - lean(taste, beats(91))) < 1e-9 && lean(taste, beats(128)) < -0.15, "a tempo they like is liked at twice the beats too (%.2f, %.2f), and not another (%.2f)", lean(taste, beats(91)), lean(taste, beats(182)), lean(taste, beats(128)));
    CHECK(lean(taste, beats(94)) > 0.6 * lean(taste, beats(91)) && lean(taste, beats(94)) < lean(taste, beats(91)), "one near it nearly as much");
    CHECK(lean(taste, from(@"1989")) > 0.1 && lean(taste, from(@"2020")) < -0.1 && lean(taste, from(@"1960")) == 0, "years near those they like, not those they skip, and nothing of others");
    SGDJSong *again = from(@"2015");
    again.recording = @"USABC9100001";
    CHECK(lean(taste, again) > 0.1, "a new edition of an old song is an old song");
    CHECK(lean(taste, in(@"es")) > 0.1 && lean(taste, in(@"en")) < -0.1 && lean(taste, in(@"fr")) == 0, "languages");
    CHECK(lean(taste, known(5)) > 0.1 && lean(taste, known(95)) < -0.1, "and songs that few or many people play");
    CHECK(lean(taste, song(0, nil, nil, -1)) == 0 && lean(taste, nil) == 0 && lean(tasteOf(@[]), song(91, @"1991", @"es", 5)) == 0, "nothing known, nothing said");
    CHECK([taste leansAt:now], "the DJ looks for them");
    SGDJThought *said = thought(taste, @"sound:language:es", now);
    CHECK(said.likes && said.songs == 15 && !said.skipped && thought(taste, @"sound:year:2020", now).skipped == 15, "the page can say each, with the songs it rests on");
    taste.told = SGDJToldAlso(nil, @"sound:language:es", nil, SGDJWordLess, now);
    CHECK(lean(taste, in(@"es")) < -2, "what the listener says goes first");
    taste.told = nil;
    [taste forget:@"sound:language:es" at:now];
    CHECK(lean(taste, in(@"es")) == 0 && lean(taste, from(@"1991")) > 0.1, "one can be forgotten without the others");
    SGDJNote *like = with(song(91, @"1991", @"es", 5), 0);
    like.what = SGDJNoteLiked;
    CHECK(lean(tasteOf(@[like]), in(@"es")) > 0, "a like counts for them");
    SGDJSong *later = in(@"es");
    NSUInteger before = later.numbers.count;
    [later read:SGPBParse([NSData dataWithBytes:"\xb2\x01\x02" "en" length:5]) kind:SGMetadataTrack];
    CHECK(before == 1 && later.numbers[@"sound:language:en"] && !later.numbers[@"sound:language:es"], "what Spotify says later of a song counts");
    SGDJCounts = counts;
}

// What the listener really likes, beside what they let play.
static void loves(void) {
    printf("\nWhat they like, and not only let play:\n");
    SGDJParts counts = SGDJCounts;
    SGDJCounts.unsure = SGDJCounts.artist = 0;
    double now = kStart;
    __block int count = 0;
    SGDJNote *(^by)(NSString *, double) = ^(NSString *artist, double heard) {
        count++;
        SGDJNote *one = played(kStart - 5 * kDay + 300 * count, [NSString stringWithFormat:@"l%d", count], heard);
        one.artist = one.artistName = artist;
        one.traits = nil;
        one.kind = SGDJKindNew;
        return one;
    };
    SGDJNote *(^what)(SGDJNoteKind, SGDJNote *, double) = ^(SGDJNoteKind kind, SGDJNote *of, double after) {
        SGDJNote *one = played(of.at + after, of.song, 0);
        one.what = kind;
        one.song = of.song;
        one.artist = one.artistName = of.artist;
        one.traits = nil;
        return one;
    };
    double (^worth)(NSArray<SGDJNote *> *, NSString *) = ^(NSArray<SGDJNote *> *notes, NSString *artist) {
        SGDJNote *one = [SGDJNote new];
        one.at = now;
        one.kind = -1;
        one.artist = artist;
        return [tasteOf(notes) worthOf:one late:NO];
    };
    NSString *safe = @"spotify:artist:safe", *dear = @"spotify:artist:dear";
    NSMutableArray<SGDJNote *> *notes = [NSMutableArray array];
    for (int i = 0; i < 8; i++) {
        [notes addObject:by(safe, 200)];
        SGDJNote *one = by(dear, 200);
        if (i % 2) [notes addObject:what(SGDJNoteLiked, one, -20)];
        [notes addObject:one];
    }
    CHECK(worth(notes, dear) > 0.8 && worth(notes, safe) < 0.05, "both always play to their end, and the one they like comes first (%.2f, %.2f)", worth(notes, dear), worth(notes, safe));
    SGDJNote *one = by(dear, 200), *again = by(dear, 200), *late = what(SGDJNoteLiked, one, 4000), *early = what(SGDJNoteLiked, one, -20);
    again.again = 1;
    double liked = worth(@[early, one], dear);
    CHECK(liked > 0.3 && worth(@[one], dear) < 0 && worth(@[one], dear) > -0.1, "one like says much, and none very little (%.2f, %.2f)", liked, worth(@[one], dear));
    CHECK(worth(@[one, late], dear) > 0.3 && fabs(worth(@[one, late], dear) - liked) < 0.1, "a like after the song is one too (%.2f)", worth(@[one, late], dear));
    CHECK(worth(@[again], dear) > 0.3 && worth(@[one, what(SGDJNoteAdded, one, -5)], dear) > 0.3, "so is playing it again, or adding it to a playlist");
    SGDJNote *before = [SGDJNote new];
    before.at = now;
    before.kind = -1;
    before.artist = dear;
    before.song = notes.lastObject.song;
    CHECK([tasteOf(notes) worthOf:before late:NO] == 0, "it brings other songs of the artist, not those that played");
    SGDJNote *asks = [SGDJNote new];
    asks.at = now;
    asks.kind = -1;
    asks.artist = dear;
    CHECK([tasteOf(notes) leanToSong:asks late:NO] == 0, "which songs of a source come goes by it, not which source");
    double undone = worth(@[early, one, what(SGDJNoteUnliked, one, 5000)], dear), after = worth(@[one, late, what(SGDJNoteUnliked, one, 5000)], dear);
    CHECK(undone < 0.05 && after < 0.05, "an unlike takes it back (%.2f, %.2f)", undone, after);
    SGDJNote *own = what(SGDJNoteOwn, one, kDay);
    own.heard = 200;
    own.end = SGDJEndFinished;
    CHECK(worth(@[early, one, own, what(SGDJNoteUnliked, one, 2 * kDay)], dear) < worth(@[one, own], dear) + 0.05, "an unlike takes back the like and nothing else, though the song played since");
    SGDJNote *left = by(dear, 60);
    left.end = SGDJEndOther;
    left.cut = SGDJCutOther;
    CHECK(worth(@[what(SGDJNoteLiked, left, -20), left], dear) > 0.3 && worth(@[left], dear) == 0, "a like counts though the song was cut off");
    CHECK(worth(@[one, own], dear) > 0.1, "playing it by themselves later says something (%.2f)", worth(@[one, own], dear));
    SGDJNote *known = by(dear, 200);
    known.kind = SGDJKindFamiliar;
    CHECK(worth(@[known], dear) == 0, "a song that they know can be liked already, so no like says nothing");
    NSMutableArray<SGDJNote *> *album = [NSMutableArray array];
    for (int i = 0; i < 30; i++) [album addObject:what(SGDJNoteAdded, by(dear, 200), 0)];
    CHECK(worth(album, dear) == 0, "nor do thirty songs that the DJ never played");
    SGDJTaste *taste = tasteOf(notes);
    SGDJNote *ask = [SGDJNote new];
    ask.at = now;
    ask.kind = -1;
    ask.artist = dear;
    taste.told = SGDJToldAlso(nil, dear, nil, SGDJWordWrong, now);
    CHECK([taste worthOf:ask late:NO] == 0, "no preference is none");
    taste.told = nil;
    [taste forget:dear at:now];
    CHECK([taste worthOf:ask late:NO] == 0, "and it is forgotten with the artist");
    SGDJNote *next = by(dear, 200), *undo = what(SGDJNoteUnliked, notes.lastObject, 0);
    next.at = now + 100;
    undo.at = now + 200;
    ask.at = now + 300;
    [taste take:next];
    double without = [taste worthOf:ask late:NO];
    [taste take:undo];
    CHECK([taste worthOf:ask late:NO] > without - 0.02, "an unlike does not take back what was forgotten");
    SGDJCounts = counts;
    double new = worth(notes, @"spotify:artist:new");
    CHECK(new > worth(notes, safe) - 0.5 && new < worth(notes, dear), "an artist that the DJ knows nothing of comes nearly as often as the safe one, and less than the one they like (%.2f, %.2f, %.2f)", worth(notes, safe), new, worth(notes, dear));

    // Whether an artist's songs are finished, without any like.
    SGDJCounts.unsure = SGDJCounts.likes = 0;
    NSString *left_ = @"spotify:artist:left";
    NSMutableArray<SGDJNote *> *both = [NSMutableArray array];
    for (int i = 0; i < 5; i++) [both addObjectsFromArray:@[by(safe, 200), by(left_, 60)]];
    double (^of)(NSString *, NSString *, NSDictionary *) = ^(NSString *artist, NSString *song, NSDictionary *told) {
        SGDJNote *one = [SGDJNote new];
        one.at = now;
        one.kind = -1;
        one.artist = artist;
        one.song = song;
        SGDJTaste *taste = tasteOf(both);
        taste.told = told;
        return [taste worthOf:one late:NO];
    };
    CHECK(of(safe, @"spotify:track:other", nil) > 0.3 && of(left_, @"spotify:track:other", nil) < -0.3 && of(nil, @"spotify:track:other", nil) == 0, "an artist whose songs they finish comes more often than one whose songs they leave (%.2f, %.2f)", of(safe, @"spotify:track:other", nil), of(left_, @"spotify:track:other", nil));
    CHECK(of(safe, both[0].song, nil) == 0 && of(left_, both[1].song, nil) < -0.3 && of(safe, both[0].song, SGDJToldAlso(nil, safe, nil, SGDJWordMore, now)) > 1, "with other songs than those that played, unless they said that they want more of the artist");
    SGDJCounts = counts;
    SGDJCounts.artist = SGDJCounts.unsure = 0;
    NSMutableArray<SGDJNote *> *search = [NSMutableArray array];
    for (int i = 0; i < 4; i++) {
        SGDJNote *one = by(dear, 4);
        one.at = kStart - 1000 + 5 * i;
        [search addObject:one];
    }
    [search addObject:by(safe, 200)];
    search.lastObject.at = kStart - 700;
    CHECK(worth(search, dear) == 0 && worth(@[search[0], search.lastObject], dear) < 0, "the skips of a search say nothing of what they like, a quick skip by itself does");
    SGDJNote *first = by(dear, 200), *early2 = what(SGDJNoteLiked, first, -2 * kDay), *own2 = what(SGDJNoteOwn, first, 1000);
    own2.heard = 200;
    own2.end = SGDJEndFinished;
    CHECK(worth(@[early2, first, own2], dear) > 0 && fabs(worth(@[early2, first, own2, what(SGDJNoteUnliked, first, 2000)], dear) - worth(@[early2, first, own2], dear)) < 0.001, "an unlike takes nothing back when its like did not count");
    // A song that they let play counts for its artist's likes only once it is clear that they heard it.
    SGDJNote *quiet = by(dear, 200), *touch = by(safe, 60);
    quiet.alone = 5;
    CHECK(worth(@[quiet], dear) == 0 && worth(@[quiet, touch], dear) < 0, "that a song was not liked says nothing while the room can be empty");
    SGDJCounts = counts;
}

// 14 songs that were looked at: one by an artist who is left out, two by one who is mostly skipped of whom one was let in, one that nothing is known of.
// How the songs of this session went.
static void thisSession(void) {
    printf("\nThis session:\n");
    SGDJParts counts = SGDJCounts;
    NSString *const kCalm = [SGDJTraitPrefix stringByAppendingString:@"calm"], *const kEnergetic = [SGDJTraitPrefix stringByAppendingString:@"energetic"], *const kSpanish = @"sound:language:es";
    SGDJNote *(^went)(double, NSString *, BOOL) = ^(double at, NSString *trait, BOOL ends) {
        SGDJNote *one = played(at, [NSString stringWithFormat:@"%@%.0f", trait, at], ends ? 200 : 60);
        one.lasted = one.heard;
        one.traits = @[trait];
        return one;
    };
    // What the session alone adds to the worth of a song.
    double (^adds)(SGDJTaste *, NSString *, double) = ^(SGDJTaste *taste, NSString *trait, double at) {
        SGDJNote *one = [SGDJNote new];
        one.at = at;
        one.kind = -1;
        one.traits = @[trait];
        double with = [taste worthOf:one late:NO];
        SGDJCounts.session = 0;
        double without = [taste worthOf:one late:NO];
        SGDJCounts = counts;
        return with - without;
    };
    NSMutableArray<SGDJNote *> *before = [NSMutableArray array], *notes = [NSMutableArray array];
    for (int i = 0; i < 60; i++) [before addObject:went(kStart - 3 * kDay + 300 * i, i % 2 ? kCalm : kEnergetic, i % 4 > 1)];   // half of each
    [notes addObjectsFromArray:before];
    for (int i = 0; i < 10; i++) [notes addObject:went(kStart + 300 * i, i % 2 ? kCalm : kEnergetic, i % 2)];
    double now = notes.lastObject.at;
    SGDJTaste *taste = tasteOf(notes);
    CHECK(adds(taste, kCalm, now) > 0.3 && adds(taste, kEnergetic, now) < -0.3, "calm songs were heard to the end and energetic ones skipped, so for now it is more calm ones (%+.2f, %+.2f)", adds(taste, kCalm, now), adds(taste, kEnergetic, now));
    SGDJTaste *hasty = tasteOf(notes);
    double held = adds(hasty, kCalm, now), scored = [hasty leanTo:@[kCalm] late:NO at:now + 10];
    for (int i = 0; i < 2; i++) {
        SGDJNote *skip = went(now + 5 * (i + 1), kCalm, NO);
        skip.heard = skip.lasted = 5;
        [hasty take:skip];
    }
    CHECK(adds(hasty, kCalm, now + 10) < held - 0.2 && [hasty leanTo:@[kCalm] late:NO at:now + 10] == scored, "two quick skips count for it at once, and for good only when it is clear that they are no search");
    SGDJTaste *some = tasteOf([before arrayByAddingObject:went(kStart, kCalm, YES)]);
    double none = adds(some, kEnergetic, kStart);
    [some take:went(kStart + 300, kEnergetic, NO)];
    double one = adds(some, kEnergetic, kStart + 300) - none;
    // Of 14 songs, half of them energetic, how many of these a set of seven has.
    double comes = 0;
    NSMutableArray<NSString *> *pool = [NSMutableArray array];
    for (int i = 0; i < 14; i++) [pool addObject:@(i).stringValue];
    NSArray<NSNumber *> *drawn = SGDJDrawn(pool, NO, 7, ^(NSString *song) { return song.intValue % 2 ? one : 0; });
    for (int i = 1; i < 14; i += 2) comes += drawn[i].doubleValue;
    CHECK(one < -0.05 && comes > 2.8 && comes < 3.5, "one skip does not turn a set over: it has %.1f of 7 songs like it, and not 3.5", comes);
    double first = adds(taste, kEnergetic, now);
    for (int i = 0; i < 10; i++) [taste take:went(now + 300 * (i + 1), kEnergetic, YES)];
    CHECK(adds(taste, kEnergetic, now + 3000) > first + 0.5 && adds(taste, kEnergetic, now + 3000) > 0, "ten songs later the other mood counts (%+.2f)", adds(taste, kEnergetic, now + 3000));
    taste = tasteOf(notes);
    CHECK(fabs(adds(taste, kCalm, now + 3500) - adds(taste, kCalm, now)) < 1e-9 && adds(taste, kCalm, now + 3700) == 0, "a break of an hour ends it");
    [taste take:went(now + 7200, kEnergetic, NO)];
    CHECK(fabs(adds(taste, kCalm, now + 7200)) < 1e-9, "and what comes after it begins anew");
    // Nothing that is kept for good knows of it.
    SGDJNote *next = went(now + 200, kCalm, YES);
    taste = tasteOf(notes);
    adds(taste, kCalm, now);
    double asked = [taste leanTo:@[kCalm] late:NO at:now], chance = [taste chanceOf:next];
    SGDJCounts.session = 0;
    SGDJTaste *plain = tasteOf(notes);
    CHECK([plain leanTo:@[kCalm] late:NO at:now] == asked && [plain chanceOf:next] == chance, "no score and no guess is another for it");
    SGDJCounts = counts;
    taste.told = SGDJToldAlso(nil, kCalm, nil, SGDJWordLess, now);
    CHECK(adds(taste, kCalm, now) == 0, "what the listener says goes first");
    taste.told = nil;
    [taste forget:kCalm at:now];
    CHECK(adds(taste, kCalm, now) == 0 && adds(taste, kEnergetic, now) < -0.3, "and what they have forgotten is gone from it");
    NSMutableArray<SGDJNote *> *requests = [before mutableCopy], *quiet = [before mutableCopy], *spanish = [before mutableCopy];
    for (int i = 0; i < 5; i++) {
        SGDJNote *of = went(kStart + 300 * i, kCalm, NO), *alone = went(kStart + 300 * i, kCalm, YES), *from = went(kStart + 300 * i, kCalm, NO);
        of.asked = YES;
        alone.alone = 4 + i;
        from.traits = nil;
        from.facts = [SGDJSong new];
        from.facts.language = @"es";
        [requests addObject:of];
        [quiet addObject:alone];
        [spanish addObject:from];
    }
    CHECK(adds(tasteOf(requests), kCalm, kStart + 1300) == 0 && adds(tasteOf(quiet), kCalm, kStart + 1300) == 0, "what was asked for does not count, nor what may have played to an empty room");
    CHECK(adds(tasteOf(spanish), kSpanish, kStart + 1300) == 0 && [tasteOf(spanish) leanTo:@[kSpanish] late:NO at:kStart + 1300] < 0, "a mood is for a sound, not for a language");
}

static SGDJDraw *drawing(SGDJTaste *taste, double at) {
    static NSString *const kIds = @"ABCDEFGHIJKLMN";
    NSMutableArray<NSString *> *songs = [NSMutableArray array];
    NSMutableDictionary<NSString *, SGDJSong *> *facts = [NSMutableDictionary dictionary];
    for (NSUInteger i = 0; i < kIds.length; i++) {
        NSString *song = [NSString stringWithFormat:@"spotify:track:%@uLU6hMCjMI75M1A2tKUQ%c", [kIds substringWithRange:NSMakeRange(i, 1)], (char)('a' + i)];
        [songs addObject:song];
        if (i == 13) continue;
        SGDJSong *of = facts[song] = [SGDJSong new];
        of.song = song;
        of.artists = @[artist([NSString stringWithFormat:@"d%lu", (unsigned long)i])];
        of.lively = i % 2 ? 1 : -1;
    }
    SGDJDraw *draw = [SGDJDraw new];
    SGDJSource *source = [SGDJSource source:@"spotify:playlist:37i9dQZF1E35xyz" kind:SGDJKindMix];
    source.chance = 0.125;
    source.rivals = 9;
    source.pool = 50;
    draw.source = source;
    draw.songs = songs;
    draw.kept = [songs filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"NOT SELF IN %@", @[songs[2], songs[5]]]];
    draw.lets = @{songs[5]: @0.25, songs[6]: @0.25};
    draw.facts = facts;
    draw.taste = taste;
    draw.at = at;
    draw.byChance = draw.weighs = YES;
    return draw;
}

static void choices(void) {
    printf("\nWhat a set was chosen from:\n");
    NSMutableArray<SGDJNote *> *before = [NSMutableArray array];
    for (int i = 0; i < 40; i++) {
        SGDJNote *one = played(kStart - (40 - i) * 1000, [NSString stringWithFormat:@"t%d", i], i % 2 ? 60 : 200);
        one.traits = @[[SGDJTraitPrefix stringByAppendingString:i % 2 ? @"energetic" : @"calm"]];
        [before addObject:one];
    }
    SGDJTaste *taste = tasteOf(before);
    const double kEvening = kStart + 20 * 3600;   // 23 o'clock in New York
    SGDJDraw *draw = drawing(taste, kStart), *evening = drawing(tasteOf(@[]), kEvening), *late = drawing(tasteOf(@[]), kEvening);   // nothing was learned yet
    late.late = YES;
    double (^worth)(NSDictionary *, NSString *) = ^(NSDictionary *odds, NSString *song) { return [SGDJOdds oddsOf:odds[song]].worth; };
    double (^chance)(NSDictionary *, NSString *) = ^(NSDictionary *odds, NSString *song) { return [SGDJOdds oddsOf:odds[song]].ofSong; };
    srand48(3);
    NSArray<NSString *> *able = [draw take:SGDJSetMost random:^{ return drand48(); }], *set = [able subarrayWithRange:NSMakeRange(0, 6)], *songs = draw.songs;
    NSDictionary *odds = [draw oddsOf:draw.kept], *plain = [evening oddsOf:@[songs[4], songs[7]]], *hour = [late oddsOf:@[songs[4], songs[7]]];
    CHECK(able.count == SGDJSetMost && ![able containsObject:songs[2]] && ![able containsObject:songs[5]], "it is drawn from the songs that the rules let in");
    CHECK(fabs(chance(odds, songs[6]) / chance(odds, songs[4]) - 0.25) < 0.01, "a song of an artist who comes one time in four has a quarter of the chance of one like it (%.3f, %.3f)", chance(odds, songs[6]), chance(odds, songs[4]));
    CHECK(fabs(worth(plain, songs[4]) - worth(plain, songs[7])) < 0.01 && worth(hour, songs[4]) - worth(hour, songs[7]) > 0.6 && chance(hour, songs[4]) > chance(plain, songs[4]) && chance(hour, songs[7]) < chance(plain, songs[7]),
          "late in the evening what the hour adds is in the worth that is written down, as in the draw (a calm song %.2f, a lively one %.2f)", worth(hour, songs[4]), worth(hour, songs[7]));
    SGDJDraw *radio = drawing(taste, kStart);
    radio.first = songs[6];
    radio.kept = [@[songs[6]] arrayByAddingObjectsFromArray:[draw.kept filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"SELF != %@", songs[6]]]];
    CHECK(chance([radio oddsOf:@[songs[6]]], songs[6]) == 0.25, "so has the song that starts its own radio");
    SGDJDraw *even = drawing(taste, kStart);
    even.weighs = NO;
    CHECK(worth([even oddsOf:even.kept], songs[4]) == 0 && [[even take:SGDJSetMost random:never] isEqual:even.kept], "nothing is worth more when the songs were not weighed");
    SGDJOdds *known = [SGDJOdds oddsOf:odds[songs[4]]], *unknown = [SGDJOdds oddsOf:odds[songs[13]]], *old = [SGDJOdds oddsOf:@"0.125:0.3:9:50:0.625:-1.50"];
    CHECK(known.rules == SGDJRules && known.known && unknown.rules == SGDJRules && !unknown.known && !old.rules && old.ofSong == 0.3 && [old.text isEqual:@"0.125:0.3:9:50:0.625:-1.50"], "the version of the rules is with it, and whether the song was known");
    // How often each song comes, against the chance that is written down.
    double off = 0;
    NSCountedSet *came = [NSCountedSet set];
    enum { kTimes = 40000 };
    for (int i = 0; i < kTimes; i++) @autoreleasepool { [came addObjectsFromArray:[[draw take:SGDJSetMost random:^{ return drand48(); }] subarrayWithRange:NSMakeRange(0, 6)]]; }
    NSDictionary *six = [draw oddsOf:set];
    for (NSString *song in set) {
        double lets = (draw.lets[song] ?: @1).doubleValue, looked = 14 / 50.0;
        off = MAX(off, fabs([came countForObject:song] / (double)kTimes - chance(six, song) / lets / looked));
    }
    CHECK(off < 0.03, "each comes about as often as is written down (at most %.3f off)", off);

    SGDJNote *one = [draw noteOf:set], *back = [SGDJNote noteOf:bare(one.line)];
    printf("      %s\n", [bare(one.line) stringByReplacingOccurrencesOfString:@"\t" withString:@"|"].UTF8String);
    NSArray<NSString *> *parts = [back.context componentsSeparatedByString:@";"], *each = [parts.lastObject componentsSeparatedByString:@","];
    NSString *rules = [NSString stringWithFormat:@"%d:0.125:9:50", SGDJRules];
    CHECK(back.what == SGDJNoteChoice && back.at == kStart && [back.source isEqual:draw.source.uri] && back.kind == SGDJKindMix && [parts[0] isEqual:rules] && each.count == 14, "the line has the rules, the source, and all songs that were looked at");
    NSString *hundredths = [NSString stringWithFormat:@"%.0f", 100 * worth(odds, songs[4])];
    CHECK([each filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"SELF CONTAINS '+'"]].count == 6 && [each[2] containsString:@"!"] && [each[5] containsString:@"?"] && ([each[13] hasSuffix:@"+"] || [each[13] hasSuffix:@"."]) &&
          [each[4] hasSuffix:hundredths], "which ones the set has, which a rule left out, and what each was worth");
    printf("      %lu bytes for 14 songs, %.0f for each of 6 in the set\n", (unsigned long)[one.line lengthOfBytesUsingEncoding:NSUTF8StringEncoding], [one.line lengthOfBytesUsingEncoding:NSUTF8StringEncoding] / 6.0);
    SGDJDraw *asked = drawing(taste, kStart);
    asked.byChance = NO;
    CHECK(![asked noteOf:set] && [SGDJOdds oddsOf:[asked oddsOf:set][set[0]]].ofSong == 0, "there is none of what was asked for");
    // Drawn again just before it plays.
    SGDJTaste *listening = tasteOf(before);
    SGDJDraw *twice = drawing(listening, kStart);
    double (^luck)(void) = ^{ return drand48(); };
    NSArray<NSString *> *was = [twice take:SGDJSetMost random:luck];
    NSString *wrote = [twice oddsOf:was][was[0]];
    for (NSUInteger i = 0; i < 6; i++) {   // since then the calm ones were skipped
        SGDJNote *skip = played(kStart + 60 * (i + 1), [NSString stringWithFormat:@"now%lu", (unsigned long)i], 60);
        skip.traits = @[[SGDJTraitPrefix stringByAppendingString:@"calm"]];
        [listening take:skip];
    }
    NSString *quiet = [was[0] isEqual:songs[4]] ? songs[8] : songs[4];
    double then = worth([twice oddsOf:twice.kept], quiet), later = kStart + 400;
    NSString *queued = [was containsObject:songs[10]] ? songs[12] : songs[10];   // meanwhile it came in another way
    twice.source.pool = 0;                                                       // and something else was picked from the source
    twice.source.chance = 0.5;
    NSArray<NSString *> *anew = [twice again:was odds:wrote without:[NSSet setWithObject:queued] at:later random:luck];
    NSDictionary *others = [twice oddsOf:anew];
    double calm = worth([twice oddsOf:twice.kept], quiet);
    CHECK([anew[0] isEqual:was[0]] && [others[was[0]] isEqual:wrote] && anew.count >= SGDJSetMinimum, "the first song stays, with what was written down of it");
    NSString *starred = [[was[0] componentsSeparatedByString:@":"].lastObject stringByAppendingString:@"*"];
    CHECK(calm < then - 0.3 && [twice noteOf:anew].at == later && [[twice noteOf:anew].context containsString:starred], "the others are weighed by what the listener did since (a calm one %.2f, before %.2f), and the line says so", calm, then);
    off = 0;
    came = [NSCountedSet set];
    for (int i = 0; i < kTimes; i++) @autoreleasepool { [came addObjectsFromArray:[[twice take:SGDJSetMost random:luck] subarrayWithRange:NSMakeRange(0, 6)]]; }
    NSArray<NSString *> *drawnAgain = [[twice take:SGDJSetMost random:luck] subarrayWithRange:NSMakeRange(0, 6)];
    six = [twice oddsOf:drawnAgain];
    for (NSString *song in drawnAgain) if (![song isEqual:was[0]]) off = MAX(off, fabs([came countForObject:song] / (double)kTimes - chance(six, song) / (draw.lets[song] ?: @1).doubleValue / (14 / 50.0)));
    CHECK(![came countForObject:queued] && [SGDJOdds oddsOf:six[drawnAgain[1]]].songs == 50 && [SGDJOdds oddsOf:six[drawnAgain[1]]].ofSource == 0.125 && [[twice noteOf:anew].context hasPrefix:@"3:0.125:9:50;"], "a song that came in another way since then stays out, and what else was picked from the source changes no odds");
    CHECK(off < 0.03 && SGDJRules == 3, "each of them comes about as often as is written down now (at most %.3f off)", off);
    // What 1.0.0-beta.28 to beta.30 ask of a line: 16 fields, one letter, a song's address. They then look for good finds in it.
    NSArray<NSString *> *fields = [bare(one.line) componentsSeparatedByString:@"\t"];
    CHECK(fields.count == 16 && fields[0].length == 1 && [fields[2] hasPrefix:@"spotify:"], "an older version reads past it, and keeps it when it writes the file anew");
    SGDJTaste *after = tasteOf([before arrayByAddingObjectsFromArray:@[one, one]]);
    SGDJNote *next = played(kStart + 9, @"t1", 200);
    CHECK([after chanceOf:next] == [taste chanceOf:next] && ![after hasPlayed:SGDJNoSong] && after.finds.count == taste.finds.count, "and nothing is learned from it");
}

// A history whose lines are from before a line had more than 18 fields.
static void oldLines(void) {
    printf("\nA history of an older version:\n");
    NSMutableArray<SGDJNote *> *old = [NSMutableArray array], *new = [NSMutableArray array];
    srand48(21);
    NSInteger alone = 0;
    for (int i = 0; i < 1500; i++) {
        int by = (int)(drand48() * 60);
        BOOL ends = drand48() < (by < 6 ? 0.1 : 0.85);
        SGDJNote *one = played(kStart - (1500 - i) * 240 - (1500 - i) / 25 * 40000, [NSString stringWithFormat:@"o%d", by], ends ? 200 : 60);
        if (i % 25 == 0) alone = 0;
        one.alone = alone;
        alone = ends ? alone + 1 : 0;
        [new addObject:[SGDJNote noteOf:bare(one.line)]];
        [old addObject:[SGDJNote noteOf:[[[bare(one.line) componentsSeparatedByString:@"\t"] subarrayWithRange:NSMakeRange(0, 18)] componentsJoinedByString:@"\t"]]];
    }
    // As the rule was: the fourth song in a row and those after it never counted.
    SGDJTaste *is = tasteOf(old), *whole = tasteOf(new), *was = tasteOf([old filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"end != %d OR alone < 3", SGDJEndFinished]]);
    double said = 0, said2 = 0;
    int out = 0, out2 = 0;
    for (int by = 0; by < 60; by++) {
        NSString *name = [NSString stringWithFormat:@"o%d", by];
        SGDJNote *next = played(kStart, name, 200);
        said += [was chanceOf:next] / 60;
        said2 += [is chanceOf:next] / 60;
        out += [was letsIn:artist(name) at:kStart] < 1;
        out2 += [is letsIn:artist(name) at:kStart] < 1;
    }
    CHECK([is chanceOf:played(kStart, @"o7", 200)] == [whole chanceOf:played(kStart, @"o7", 200)] && is.finds.count == whole.finds.count, "is learned from as if all fields were there");
    CHECK(said2 >= said && said2 - said < 0.15 && out2 <= out && out2 >= 4, "the new rule thinks a little better of the songs (%.0f %% end, before %.0f %%; of 6 bad artists %d mostly stay out, before %d)", 100 * said2, 100 * said, out2, out);
}

// The chance that a song plays to its end, against how many do.
static void honest(void) {
    printf("\nThe chance that a song plays to its end:\n");
    srand48(9);
    // One who leaves half of the songs, always late, which says little against each. The scores think well of them all.
    NSMutableArray *notes = [NSMutableArray array];
    for (int i = 0; i < 600; i++) [notes addObject:played(kStart - 600 * 300 + 300 * i, [NSString stringWithFormat:@"h%d", i % 40], drand48() < 0.5 ? 200 : 140)];
    SGDJTaste *taste = tasteOf([notes subarrayWithRange:NSMakeRange(0, 300)]);
    double said = 0, ended = 0;
    for (NSUInteger i = 300; i < notes.count; i++) {
        double chance = [taste chanceOf:notes[i]];
        said += chance / 300;
        ended += [(SGDJNote *)notes[i] end] == SGDJEndFinished ? 1 / 300.0 : 0;
        [taste take:notes[i]];
    }
    CHECK(fabs(said - ended) < 0.05, "%.0f %% was said and %.0f %% did", 100 * said, 100 * ended);
    SGDJNote *next = played(kStart, @"never", 0);
    double once = [taste chanceOf:next];
    CHECK(once == [taste chanceOf:next] && ![[taste valueForKey:@"_scores"] objectForKey:artist(@"never")] && [tasteOf(@[]) chanceOf:next] > 0.5, "asking changes nothing");
    SGDJNote *off = played(kStart, @"h1", 60);
    off.end = SGDJEndOther;
    off.cut = SGDJCutClosed;
    [taste take:off];
    CHECK([taste chanceOf:next] == once, "a song that was cut off is neither");
    SGDJNote *find = played(kStart - kDay, @"f", 100), *rest = played(kStart, @"f", 200);
    find.end = SGDJEndOther;
    find.cut = SGDJCutClosed;
    rest.song = find.song;
    CHECK(tasteOf(@[find, rest]).finds.count == 1, "a find that Spotify's closing cut in two is still one");
}

// What is asked of Spotify, and when.
static void asks(void) {
    printf("\nSongs that Spotify is asked about:\n");
    NSString *folder = SGDJLearningFolder = [NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
    double now = NSDate.date.timeIntervalSince1970;
    sLearns = YES;
    signs(@"asks", YES);
    CHECK(!SGDJSongsToAsk(YES), "none when nothing was played");
    int __block count = 0;
    SGDJNote *(^own)(void) = ^{
        SGDJNote *one = note(SGDJNotePlayed, now + count++, @"o");
        one.end = SGDJEndFinished;
        return one;
    };
    for (int i = 0; i < SGDJSongsWait - 1; i++) SGDJLearn(own());
    CHECK(!SGDJSongsToAsk(NO), "none for each song");
    SGDJNote *known = own();
    known.facts = factsOf(known.song, now);
    SGDJLearn(known);
    CHECK(!SGDJSongsToAsk(NO), "none for a song that was looked up with its set");
    SGDJNote *newest = own();
    SGDJLearn(newest);
    NSArray *asked = SGDJSongsToAsk(NO);
    CHECK(asked.count == SGDJSongsWait && [asked[0] isEqual:newest.song] && !SGDJSongsToAsk(NO) && !SGDJSongsToAsk(YES), "%d at once, the newest first, and not again when that fails", SGDJSongsWait);
    NSMutableDictionary *found = [NSMutableDictionary dictionary];
    for (NSString *song in [asked subarrayWithRange:NSMakeRange(0, 5)]) found[song] = factsOf(song, now);
    SGDJKeepSongs(asked, found);
    NSString *path = [folder stringByAppendingPathComponent:@"DJ-asks-songs.tsv"];
    SGDJLearningFlush();
    NSString *text = [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:nil];
    CHECK([[text componentsSeparatedByString:@"\n"] count] == SGDJSongsWait + 2, "all are written, also those that Spotify does not know");
    signs(nil, NO);
    signs(@"asks", YES);
    CHECK([SGDJTasteNow() leanTo:factsOf(@"x", 0).traits late:NO at:now + 100] > 0.1, "then what is known by now of songs that the DJ played before counts");
    SGDJLearn(own());
    CHECK([SGDJSongsToAsk(YES) count] == 1, "after a relaunch only what is new is asked, with the next set");
    SGDJLearn(own());
    SGDJLearn(known);
    CHECK(!SGDJSongsToAsk(YES), "and not again within the hour");
    signs(nil, NO);
    signs(@"asks", YES);
    asked = SGDJSongsToAsk(YES);
    SGDJKeepSongs(asked, nil);
    SGDJLearn(own());
    NSArray *others = SGDJSongsToAsk(NO);
    for (int i = 0; i < SGDJSongsWait && !others; i++) { SGDJLearn(own()); others = SGDJSongsToAsk(NO); }
    CHECK(asked.count && others.count && ![[NSSet setWithArray:others] intersectsSet:[NSSet setWithArray:asked]], "an answer without any words is no answer, but the others have their turn first");
    SGDJNote *half = own();
    half.facts = factsOf(half.song, now);
    half.facts.wordList = nil;
    SGDJLearn(half);
    for (int i = 0; i < SGDJSongsWait - 1; i++) SGDJLearn(own());
    CHECK([SGDJSongsToAsk(NO) containsObject:half.song], "and a song that came without its words is asked for again");
    signs(@"other", YES);
    CHECK(!SGDJSongsToAsk(YES) && ![NSFileManager.defaultManager fileExistsAtPath:[folder stringByAppendingPathComponent:@"DJ-other-songs.tsv"]], "another account has no songs of it");
    signs(@"asks", YES);
    asked = SGDJSongsToAsk(YES);
    SGDJForgetAll();
    SGDJKeepSongs(asked, @{asked[0]: factsOf(asked[0], now)});
    SGDJLearningFlush();
    CHECK(asked.count && ![NSFileManager.defaultManager fileExistsAtPath:path] && ![NSFileManager.defaultManager fileExistsAtPath:[folder stringByAppendingPathComponent:@"DJ-asks.tsv"]],
          "forgotten, both files are gone, and an answer that comes later is not kept");
    sLearns = NO;
    SGDJLearn(own());
    SGDJKeepSongs(asked, @{asked[0]: factsOf(asked[0], now)});
    SGDJLearningFlush();
    CHECK(![NSFileManager.defaultManager fileExistsAtPath:path] && !SGDJSongsToAsk(YES), "nothing is written with the switch off");
    sLearns = YES;
    [NSFileManager.defaultManager removeItemAtPath:folder error:nil];
}

static void odds(void) {
    printf("\nHow likely a pick was:\n");
    srand48(5);
    NSMutableArray<SGDJSource *> *sources = [NSMutableArray array];
    for (int i = 0; i < 14; i++) {
        SGDJSource *source = [SGDJSource source:[NSString stringWithFormat:@"s%d", i] kind:(SGDJKind)(i < 7 ? SGDJKindMix : i == 7 ? SGDJKindPopular : i == 8 ? SGDJKindNew : i == 9 ? SGDJKindRadio : i == 10 ? SGDJKindFamiliar : i == 11 ? SGDJKindHoliday : i == 12 ? SGDJKindYear : SGDJKindNow)];
        source.held = i == 2 || i == 7;
        source.spent = i == 3;
        [sources addObject:source];
    }
    NSMutableDictionary *taste = [NSMutableDictionary dictionaryWithDictionary:@{@"s1": @1.2, @"s4": @-0.8}];
    for (NSInteger kind = 0; kind < SGDJKinds; kind++) taste[SGDJKindSubject(kind)] = @(0.4 + 0.6 * drand48());
    double worst = 0, sums = 0;
    enum { kDraws = 40000 };
    for (NSUInteger set = 0; set < 12; set++) {
        NSString *last = set % 3 == 1 ? @"s8" : set % 3 == 2 ? @"s11" : nil;
        NSArray *these = set == 11 ? [sources subarrayWithRange:NSMakeRange(0, 1)] : sources;
        if (set == 11) last = @"s0";
        NSDictionary<NSString *, NSNumber *> *chances = SGDJChances(these, set, last, taste);
        NSCountedSet *drawn_ = [NSCountedSet set];
        for (int i = 0; i < kDraws; i++) [drawn_ addObject:SGDJNextSource(these, set, last, taste, ^{ return drand48(); }).uri];
        for (SGDJSource *source in these) worst = MAX(worst, fabs(chances[source.uri].doubleValue - [drawn_ countForObject:source.uri] / (double)kDraws));
        sums = MAX(sums, fabs([[chances.allValues valueForKeyPath:@"@sum.self"] doubleValue] - 1));
    }
    CHECK(worst < 0.012 && sums < 1e-6, "the chance of a source is the share of 40,000 draws (at most %.4f off)", worst);

    NSMutableArray<NSString *> *songs = [NSMutableArray array];
    for (int i = 0; i < 20; i++) [songs addObject:[NSString stringWithFormat:@"%d", i]];
    for (int stays = 0; stays < 2; stays++) {
        double (^lean)(NSString *) = ^double(NSString *song) { return (song.intValue % 5 - 2) * 0.9; };
        NSCountedSet *drawn_ = [NSCountedSet set];
        for (int i = 0; i < kDraws; i++) for (NSString *song in SGDJLeaned(songs, stays, 7, lean, ^{ return drand48(); })) [drawn_ addObject:song];
        NSArray<NSNumber *> *chances = SGDJDrawn(songs, stays, 7, lean);
        worst = 0;
        for (NSUInteger i = 0; i < songs.count; i++) worst = MAX(worst, fabs(chances[i].doubleValue - [drawn_ countForObject:songs[i]] / (double)kDraws));
        CHECK(worst < 0.03, "and that of a song close to its share%s (at most %.3f off)", stays ? " when the first one stays" : "", worst);
    }
    CHECK([SGDJDrawn(@[@"a", @"b"], NO, 7, ^(NSString *song) { return 0.0; }) isEqual:(@[@1, @1])] && !SGDJDrawn(@[], NO, 7, ^(NSString *song) { return 0.0; }).count, "too few songs all come");
}

int DJLearnChecks(void) {
    sZone = [NSTimeZone timeZoneWithName:@"UTC"];
    history();
    ends();
    habits();
    rooms();
    hollow();
    others();
    kinds();
    told();
    saves();
    unlike();
    accounts();
    refused();
    sounds();
    moment();
    singing();
    finds();
    records();
    honest();
    numbers();
    loves();
    asks();
    odds();
    thisSession();
    choices();
    oldLines();
    return sFailed;
}
