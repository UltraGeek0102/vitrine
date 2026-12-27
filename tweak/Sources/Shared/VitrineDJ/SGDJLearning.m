#import <AVFoundation/AVFoundation.h>
#import "Core/SGCore.h"
#import "PlayerQueue.h"
#import "SGDJLearning.h"
#import "SGDJMemory.h"

NSString *SGDJLearningFolder;
static BOOL sBegun;
static NSString *sAccount;                               // whose the rest is, nil while none is known
static SGDJNotebook *sHistory;
static SGDJTaste *sTaste;
static NSMutableArray<SGDJNote *> *sSince;               // written down while the file is read, nil when it is not
static NSUInteger sReads;                                // only the last one started counts
static NSMutableArray<dispatch_block_t> *sReady;
static NSString *sOutput;
static SGDJSongbook *sSongs;
static NSMutableDictionary<NSString *, NSNumber *> *sSaid;   // when Spotify said what a song is, for those in the file
static NSMutableOrderedSet<NSString *> *sLacks;              // songs of the history that it did not say it of in time, the newest last
static NSMutableArray<SGDJSong *> *sUnwritten;
static NSUInteger sNew;                                      // songs that came to sLacks since some were asked for
static NSMutableSet<NSString *> *sTried;                     // songs that it was asked for in this launch and gave half an answer
static double sAskedAt;

NSNotificationName const SGDJForgotAll = @"SGDJForgotAll";

NSString *SGDJOutput(void) { return sOutput; }
SGDJTaste *SGDJTasteNow(void) { return sTaste; }

#pragma mark - The account's own

NSDictionary<NSString *, id> *SGDJOwn(void) { return (sAccount ? SGDJKept()[@"accounts"][sAccount] : nil) ?: @{}; }
void SGDJKeepOwn(NSDictionary<NSString *, id> *changes) {
    if (!sAccount) return;
    NSMutableDictionary *own = [SGDJOwn() mutableCopy];
    [own addEntriesFromDictionary:changes];
    [own removeObjectsForKeys:[changes allKeysForObject:NSNull.null]];
    NSMutableDictionary *accounts = [NSMutableDictionary dictionaryWithDictionary:SGDJKept()[@"accounts"]];
    accounts[sAccount] = own;
    SGDJKeep(@{@"accounts": accounts});
}
NSDictionary<NSString *, NSDictionary *> *SGDJTold(void) { return SGDJOwn()[@"told"] ?: @{}; }

// Up to 1.0.0-beta.26 the scores and taps were one set for the phone. They go to the first account that is seen.
static void adopt(void) {
    NSDictionary *kept = SGDJKept();
    NSMutableDictionary *old = [NSMutableDictionary dictionary], *gone = [NSMutableDictionary dictionary];
    for (NSString *key in @[@"taste", @"taps"]) if (kept[key]) {
        old[key] = kept[key];
        gone[key] = NSNull.null;
    }
    if (!old.count) return;
    SGDJKeepOwn(old);
    SGDJKeep(gone);
}

#pragma mark - The history

static SGDJTaste *made(NSDictionary *own, NSArray<SGDJNote *> *notes) {
    SGDJTaste *taste = [[SGDJTaste alloc] initWithTold:own[@"told"] forgot:own[@"forgot"]];
    for (SGDJNote *note in notes) [taste take:note];
    return taste;
}

static void readOutput(void) {
    NSString *output = AVAudioSession.sharedInstance.currentRoute.outputs.firstObject.portType;
    dispatch_async(dispatch_get_main_queue(), ^{ sOutput = output; });
}

static void writeSongs(void) {
    [sSongs add:sUnwritten];
    sUnwritten = [NSMutableArray array];
}

static BOOL lacks(NSString *song, NSNumber *said, double at) { return [song hasPrefix:@"spotify:track:"] && (!said || at - said.doubleValue >= SGDJSongStands); }

static void readHistory(void) {
    writeSongs();
    SGDJTaste *before = sTaste;
    NSUInteger number = ++sReads;
    sSince = [NSMutableArray array];
    NSDictionary *own = SGDJOwn();
    SGDJSongbook *book = sSongs;
    __block NSMutableDictionary<NSString *, NSNumber *> *said = [NSMutableDictionary dictionary];
    __block NSMutableOrderedSet<NSString *> *lacking = [NSMutableOrderedSet orderedSet];
    [sHistory read:^id(NSArray<SGDJNote *> *notes) {
        NSDictionary<NSString *, SGDJSong *> *songs = book.songs;
        for (NSString *song in songs) said[song] = @(songs[song].at);
        // The file of songs holds fewer than a long history has. Those that fell out of it are not asked for again, or others would fall out for them.
        NSMutableSet<NSString *> *newest = [NSMutableSet set];
        for (SGDJNote *note in notes.reverseObjectEnumerator) if (newest.count < SGDJSongsMost && note.song) [newest addObject:note.song];
        for (SGDJNote *note in notes) {
            note.facts = songs[note.song];
            if (![newest containsObject:note.song]) continue;
            if (!lacks(note.song, said[note.song], note.at)) continue;
            [lacking removeObject:note.song];
            [lacking addObject:note.song];
        }
        SGLog(@"vitrine dj: learned from %lu lines, %lu songs", (unsigned long)notes.count, (unsigned long)songs.count);
        return made(own, notes);
    } then:^(SGDJTaste *taste) {
        if (number != sReads) return;           // another account since, or another song was taken back
        if (sTaste == before) {                 // else all of it was forgotten meanwhile
            sTaste = taste;
            [said addEntriesFromDictionary:sSaid ?: @{}];
            [lacking unionOrderedSet:sLacks ?: [NSOrderedSet orderedSet]];
            for (NSString *song in lacking.array) if (!lacks(song, sSaid[song], NSDate.date.timeIntervalSince1970)) [lacking removeObject:song];
            sSaid = said;
            sLacks = lacking;
        }
        sTaste.told = SGDJTold();               // the listener can have told it more meanwhile
        for (SGDJNote *note in sSince) [sTaste take:note];
        sSince = nil;
        NSArray<dispatch_block_t> *waiting = sReady;
        sReady = nil;
        for (dispatch_block_t one in waiting) one();
    }];
}

void SGDJLearningTurns(void) {
    NSString *account = SGDJAccount();
    if (!sBegun || account == sAccount || [account isEqualToString:sAccount]) return;
    writeSongs();
    sSongs = nil;
    sSaid = nil;
    sLacks = nil;
    sNew = 0;
    sAskedAt = 0;
    sTried = nil;
    sAccount = [account copy];
    sHistory = nil;   // what it was still told to write is written
    sTaste = nil;
    sSince = nil;
    sReads++;
    if (!account) return;
    adopt();
    NSString *folder = SGDJLearningFolder ?: [NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory, NSUserDomainMask, YES).firstObject stringByAppendingPathComponent:@"Vitrine"];
    sHistory = [[SGDJNotebook alloc] initWithPath:[folder stringByAppendingPathComponent:[NSString stringWithFormat:@"DJ-%@.tsv", account]]];
    sSongs = [[SGDJSongbook alloc] initWithPath:[folder stringByAppendingPathComponent:[NSString stringWithFormat:@"DJ-%@-songs.tsv", account]]];
    readHistory();
}

void SGDJLearningBegin(void (^ready)(void)) {
    if (sTaste && !sSince) { if (ready) ready(); return; }
    if (ready) [sReady = sReady ?: [NSMutableArray array] addObject:ready];
    if (sBegun) return;
    sBegun = YES;
    SGDJLearningTurns();
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{ readOutput(); });
    // On the thread that posts it, which is not the main one.
    [NSNotificationCenter.defaultCenter addObserverForName:AVAudioSessionRouteChangeNotification object:nil queue:nil usingBlock:^(NSNotification *note) { readOutput(); }];
}

BOOL SGDJLearnsNow(void) {
    NSTimeZone *zone = NSTimeZone.localTimeZone;
    return sHistory && SGEnabled(SGKeyVitrineDJLearns) && !SGDJNightEnds(SGDJNightsAt(SGDJKept()[@"nights"], NSDate.date.timeIntervalSince1970, zone, NO), zone);
}

void SGDJLearn(SGDJNote *note) {
    enum { kSongsAtOnce = 10 };
    if (!SGEnabled(SGKeyVitrineDJLearns) || !sHistory) return;
    [sHistory add:note];
    if (lacks(note.song, sSaid[note.song], note.at)) {
        if (!sSaid) sSaid = [NSMutableDictionary dictionary];
        if (!sLacks) sLacks = [NSMutableOrderedSet orderedSet];
        [sLacks removeObject:note.song];
        if (note.facts.wordList.length) {   // else a part of the answer was missing, or it has none, which the next one says
            sSaid[note.song] = @(note.facts.at);
            [sUnwritten addObject:note.facts];
            // Those that are lost when Spotify is closed are asked for again.
            if (sUnwritten.count >= kSongsAtOnce) writeSongs();
        } else {
            [sLacks addObject:note.song];
            sNew++;
        }
    }
    if (sSince) [sSince addObject:note];
    else [sTaste take:note];
}

NSArray<NSString *> *SGDJSongsToAsk(BOOL set) {
    double now = NSDate.date.timeIntervalSince1970;
    if (!sLacks.count || sSince || !SGDJLearnsNow() || (sNew < SGDJSongsWait && !(set && fabs(now - sAskedAt) > 3600))) return nil;
    sNew = 0;
    sAskedAt = now;
    NSMutableOrderedSet<NSString *> *left = [sLacks.reversedOrderedSet mutableCopy];
    [left minusSet:sTried ?: NSSet.set];
    if (!left.count) return nil;
    NSArray<NSString *> *newest = left.array;
    return [newest subarrayWithRange:NSMakeRange(0, MIN(newest.count, (NSUInteger)SGDJSongsAtOnce))];
}

void SGDJKeepSongs(NSArray<NSString *> *asked, NSDictionary<NSString *, SGDJSong *> *songs) {
    if (!SGEnabled(SGKeyVitrineDJLearns)) return;
    if (!songs) {
        [sTried = sTried ?: [NSMutableSet set] addObjectsFromArray:asked];
        return;
    }
    for (NSString *one in asked) {
        if (![sLacks containsObject:one]) continue;   // all was forgotten meanwhile
        SGDJSong *song = songs[one];
        if (!song) {   // Spotify knows nothing of it, and is not asked each time
            song = [SGDJSong new];
            song.song = one;
            song.at = NSDate.date.timeIntervalSince1970;
        }
        [sUnwritten addObject:song];
        sSaid[one] = @(song.at);
        [sLacks removeObject:one];
    }
    writeSongs();
}

void SGDJTell(NSString *subject, NSString *name, SGDJWord word) {
    if (!sAccount) return;
    NSDictionary *told = SGDJToldAlso(SGDJTold(), subject, name, word, NSDate.date.timeIntervalSince1970);
    sTaste.told = told;
    SGDJKeepOwn(@{@"told": told});
}

void SGDJForget(NSString *subject) {
    if (!sAccount) return;
    double now = NSDate.date.timeIntervalSince1970;
    NSMutableDictionary *forgot = [NSMutableDictionary dictionaryWithDictionary:SGDJOwn()[@"forgot"]];
    forgot[subject] = @(now);
    SGDJKeepOwn(@{@"forgot": forgot});
    [sTaste forget:subject at:now];
    SGDJTell(subject, nil, SGDJWordNone);
    if (sSince) readHistory();   // the scores that are being made do not know of it
}

// What a song taught cannot be taken off the scores, on which each later one rests. They are made again without it.
void SGDJTakeBack(NSString *song, void (^done)(void)) {
    if (!sHistory) return;
    [sHistory takeBack:song];
    if (done) [sReady = sReady ?: [NSMutableArray array] addObject:done];
    readHistory();
}

// The account's own, and no other's. The songs played lately stay known, or they would all come again.
void SGDJForgetAll(void) {
    if (!sAccount) return;
    [sHistory erase];
    [sSongs erase];
    [sUnwritten removeAllObjects];
    [sSaid removeAllObjects];
    [sLacks removeAllObjects];
    sNew = 0;
    sTaste = [[SGDJTaste alloc] initWithTold:nil forgot:nil];
    if (sSince) sSince = [NSMutableArray array];
    SGDJKeepOwn(@{@"told": NSNull.null, @"forgot": NSNull.null, @"taste": NSNull.null, @"taps": NSNull.null, @"holiday": NSNull.null});
    NSMutableArray<NSDictionary *> *sets = [NSMutableArray array];
    for (NSDictionary *set in SGDJKept()[@"sets"]) {
        NSMutableDictionary *one = [set mutableCopy];
        if ([one[@"account"] isEqual:sAccount]) one[@"odds"] = nil;
        [sets addObject:one];
    }
    SGDJKeep(@{@"request": NSNull.null, @"sets": sets});
    [NSNotificationCenter.defaultCenter postNotificationName:SGDJForgotAll object:nil];
}

void SGDJLearningFlush(void) {
    writeSongs();
    [SGDJNotebook flush];
}
