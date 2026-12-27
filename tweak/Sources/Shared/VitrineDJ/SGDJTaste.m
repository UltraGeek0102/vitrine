#import "SGDJTaste.h"
#import "SGDJOrder.h"
#import "SGDJMoment.h"
#import "SGDJSets.h"

double SGDJSkipSays(double heard, double length) { return heard < SGDJQuick ? 0.3 : length > 0 && heard >= length / 2 ? 0.1 : 1; }

SGDJEnd SGDJEndAt(double heard, double length) {
    // A crossfade starts the next song some seconds early.
    return length > 0 && (heard >= length - 15 || heard >= length * 0.85) ? SGDJEndFinished : SGDJEndSkipped;
}

BOOL SGDJHeardOut(SGDJNote *note) {
    if (note.end != SGDJEndFinished || [note.states containsString:SGDJStateNoSkip]) return NO;
    return !note.ahead || note.again || note.heard - note.ahead + note.back >= note.length / 2;   // an intro or an end that was passed over is no matter
}

SGDJNote *SGDJCandidate(NSString *song, SGDJSong *facts, SGDJSource *source, double at) {
    SGDJNote *note = [SGDJNote new];
    note.what = SGDJNotePlayed;
    note.at = at;
    note.song = song;
    note.facts = facts;
    note.traits = facts.traits;
    note.artist = facts.artists.firstObject;
    note.source = source.uri;
    note.kind = source.kind;
    return note;
}

BOOL SGDJSearches(NSArray<NSNumber *> *skips) {
    BOOL (^within)(NSUInteger, double) = ^BOOL(NSUInteger count, double seconds) {
        return skips.count >= count && skips.lastObject.doubleValue - skips[skips.count - count].doubleValue <= seconds;
    };
    return within(3, 20) || within(5, 30);
}

NSString *SGDJKindSubject(SGDJKind kind) { return [NSString stringWithFormat:@"kind:%ld", (long)kind]; }
static BOOL isArtist(NSString *subject) { return [subject hasPrefix:@"spotify:artist:"]; }
BOOL SGDJIsTrait(NSString *subject) { return [subject hasPrefix:SGDJTraitPrefix]; }
// What a song sounds like late in the evening and at night, a score beside that of the trait for all day.
static NSString *const kLateCalm = @"late:calm", *const kLateLively = @"late:energetic";
static BOOL isLate(NSString *subject) { return [subject hasPrefix:@"late:"]; }
static NSString *lateOf(NSString *trait) { return [trait stringByReplacingOccurrencesOfString:SGDJTraitPrefix withString:@"late:"]; }
static NSString *traitOf(NSString *late) { return [late stringByReplacingOccurrencesOfString:@"late:" withString:SGDJTraitPrefix]; }
// Not years, a language or how many people play it: a mood is for a sound.
static BOOL isOfMoods(NSString *subject) {
    if (isLate(subject)) return NO;
    for (NSString *what in @[@"year:", @"language:", @"played:"]) if ([subject hasPrefix:[SGDJTraitPrefix stringByAppendingString:what]]) return NO;
    return YES;
}
static BOOL isKind(NSString *subject) { return [subject hasPrefix:@"kind:"]; }

NSDictionary<NSString *, NSDictionary *> *SGDJToldAlso(NSDictionary<NSString *, NSDictionary *> *told, NSString *subject, NSString *name, SGDJWord word, double now) {
    NSMutableDictionary *all = [NSMutableDictionary dictionaryWithDictionary:told];
    all[subject] = word == SGDJWordNone ? nil : @{@"word": @(word), @"name": name ?: @"", @"at": @(now)};
    return all;
}

SGDJParts SGDJCounts = {.numbers = 1, .artist = 1, .likes = 1, .unsure = 1, .session = 1};
@implementation SGDJThought
@end

@interface SGDJScore : NSObject {
    @public
    double mean, doubt, start, doubtAtStart, halfLife, at;
    NSUInteger songs, skipped;
    NSInteger saved;
}
@property (nonatomic, copy) NSString *name;
@end
@implementation SGDJScore
+ (instancetype)start:(double)start deviation:(double)deviation days:(double)days {
    SGDJScore *score = [self new];
    score->mean = score->start = start;
    score->doubt = score->doubtAtStart = deviation * deviation;
    score->halfLife = days * 86400;
    return score;
}
- (double)staysAt:(double)now { return now > at ? exp2((at - now) / halfLife) : 1; }   // not when the clock was set back
- (double)meanAt:(double)now { return start + (mean - start) * [self staysAt:now]; }
- (void)ageTo:(double)now {
    if (at) {
        doubt = doubtAtStart + (doubt - doubtAtStart) * [self staysAt:now];
        mean = [self meanAt:now];
    }
    at = MAX(at, now);
}
@end

static const double kTold = 1.2;       // the score of what the listener said they want more of
static const double kSavedMost = 0.7;   // how far likes, or unlikes and hidden songs, go by themselves: an artist is not left out for a tidied library
static const double kLeftOut = -0.75;  // about five songs of an artist, all of them skipped
static const double kThought = 0.35;   // a score that the DJ says out loud
static const double kLate = 0.3;        // what the late hour says for a calm song and against a lively one, until late plays say something else: less than a trait that was learned
static const double kLeans = 0.1;       // a trait this far from nothing is looked for in songs
static const double kBreak = 3600;     // seconds without a song that counts, after which it is another session
static const double kMood = 1.2;       // how far a session goes from what was learned, as a deviation: more than any score, as few songs say it, and so little that one skip changes less than one song of a set
static const double kMoodHalf = 10;    // songs after which one of the session counts half
enum { kSession = 20 };                // the songs that count for it
enum { kThoughtSongs = 5, kAlone = 3 };
static const double kThere = 3600;     // seconds before a touch in which the listener was there too
static const double kAway = 5400;      // but when nothing was touched for longer than this, they came back to a room that was empty

@implementation SGDJTaste {
    NSMutableDictionary<NSString *, NSNumber *> *_forgot;
    SGDJScore *_overall;
    SGDJScore *_likes;                                         // how often the listener likes a song that the DJ played
    NSMutableDictionary<NSString *, SGDJScore *> *_liking;     // and how much more often one by an artist, by address
    NSMutableDictionary<NSString *, NSNumber *> *_liked;       // when a song was liked or added to a playlist last
    NSMutableDictionary<NSString *, NSNumber *> *_moved;        // by song, how far its like moved its artist's, for an unlike to take back
    SGDJScore *_level, *_slope;   // from the sum of the scores to the chance that a song plays to its end. The scores count a quick or late skip for little, so by themselves they think too well of the songs
    NSMutableDictionary<NSString *, SGDJScore *> *_scores;   // by subject
    NSMutableDictionary<NSString *, SGDJNote *> *_hidden;      // by song
    NSMutableSet<NSString *> *_played;
    NSMutableDictionary<NSString *, NSNumber *> *_finds;       // when a good find ended last
    NSMutableSet<NSString *> *_returned;                       // those that came back once
    NSMutableSet<NSString *> *_met;                            // every song that something was written down of
    NSMutableArray<SGDJNote *> *_quick;   // skips in a row that can turn out to be a search, which counts for nothing
    BOOL _searches;
    NSMutableArray<SGDJNote *> *_session;           // the last songs of the DJ's that counted, oldest first
    NSDictionary<NSString *, SGDJScore *> *_mood;   // what they say, nil until that is worked out
    NSMutableArray<SGDJNote *> *_waits;   // songs that ended after kAlone others without a touch. They count once the listener shows that they are there
}

- (instancetype)initWithTold:(NSDictionary *)told forgot:(NSDictionary *)forgot {
    if (!(self = [super init])) return nil;
    _told = [told copy];
    _zone = NSTimeZone.localTimeZone;
    _forgot = [NSMutableDictionary dictionaryWithDictionary:forgot];
    _overall = [SGDJScore start:0.3 deviation:0.7 days:90];
    _likes = [SGDJScore start:-3 deviation:1 days:180];
    _liking = [NSMutableDictionary dictionary];
    _liked = [NSMutableDictionary dictionary];
    _moved = [NSMutableDictionary dictionary];
    _level = [SGDJScore start:0 deviation:0.7 days:90];
    _slope = [SGDJScore start:1 deviation:0.3 days:90];
    _scores = [NSMutableDictionary dictionary];
    _hidden = [NSMutableDictionary dictionary];
    _played = [NSMutableSet set];
    _finds = [NSMutableDictionary dictionary];
    _returned = [NSMutableSet set];
    _met = [NSMutableSet set];
    _quick = [NSMutableArray array];
    _waits = [NSMutableArray array];
    _session = [NSMutableArray array];
    return self;
}

- (NSSet<NSString *> *)hidden { return [NSSet setWithArray:_hidden.allKeys]; }
- (NSArray<SGDJNote *> *)hiddenNotes {
    return [_hidden.allValues sortedArrayUsingComparator:^NSComparisonResult(SGDJNote *a, SGDJNote *b) { return [@(b.at) compare:@(a.at)] ?: [a.song compare:b.song]; }];
}
- (void)forget:(NSString *)subject at:(double)now {
    _scores[subject] = nil;
    _liking[subject] = nil;
    if (SGDJIsTrait(subject)) _scores[lateOf(subject)] = nil;   // the page shows one for both
    _forgot[subject] = @(now);
    _mood = nil;
}
- (BOOL)hasPlayed:(NSString *)song { return song && [_played containsObject:song]; }

#pragma mark - Learning

static double startOf(NSString *subject) { return [subject isEqualToString:kLateCalm] ? kLate : [subject isEqualToString:kLateLively] ? -kLate : 0; }

// `traits` with what the hour adds.
static NSArray<NSString *> *traitsAt(NSArray<NSString *> *traits, double at, NSTimeZone *zone) {
    BOOL calm = [traits containsObject:[SGDJTraitPrefix stringByAppendingString:@"calm"]];
    if ((!calm && ![traits containsObject:[SGDJTraitPrefix stringByAppendingString:@"energetic"]]) || !SGDJIsLate(at, zone)) return traits;
    return [traits arrayByAddingObject:calm ? kLateCalm : kLateLively];
}

// Nil when there is no subject, or `note` is from before the listener had it forgotten.
- (SGDJScore *)scoreOf:(NSString *)subject named:(NSString *)name for:(SGDJNote *)note {
    if (!subject.length || note.at <= _forgot[isLate(subject) ? traitOf(subject) : subject].doubleValue) return nil;
    SGDJScore *score = _scores[subject];
    if (!score) score = _scores[subject] = [SGDJScore start:startOf(subject) deviation:isArtist(subject) ? 0.7 : 0.5 days:isArtist(subject) ? 180 : isKind(subject) || SGDJIsTrait(subject) || isLate(subject) ? 90 : 45];
    if (name.length) score.name = name;
    [score ageTo:note.at];
    return score;
}

// The part that each of a song's traits has in what they say together, which is as much as one score says.
static double partOf(NSUInteger traits) { return 1 / sqrt(MAX(1, traits)); }

// What a song's traits are scored by, and how much each counts.
- (void)traitsOf:(SGDJNote *)note each:(void (^)(NSString *subject, NSString *name, double part))use {
    NSArray<NSString *> *traits = traitsAt(note.traits ?: note.facts.traits, note.at, _zone);
    for (NSString *trait in traits) if (SGDJIsTrait(trait) || isLate(trait)) use(trait, nil, partOf(traits.count));
    NSDictionary<NSString *, NSNumber *> *numbers = SGDJCounts.numbers ? note.facts.numbers : nil;
    for (NSString *one in numbers) use(one, nil, numbers[one].doubleValue * SGDJCounts.numbers);
    NSDictionary<NSString *, NSNumber *> *more = _tries ? _tries(note) : nil;
    for (NSString *trait in more) use(trait, nil, more[trait].doubleValue);
}
// And all else that a song of the DJ's own rests on, but for the listener's own score.
- (void)subjectsOf:(SGDJNote *)note each:(void (^)(NSString *subject, NSString *name, double part))use {
    if (note.kind >= 0) use(SGDJKindSubject(note.kind), nil, 1);
    if ([note.source hasPrefix:@"spotify:playlist:"]) use(note.source, note.sourceName, 1);
    if (note.artist.length) use(note.artist, note.artistName, 1);
    [self traitsOf:note each:use];
}

- (NSArray<SGDJScore *> *)traitsOf:(SGDJNote *)note parts:(NSMutableArray<NSNumber *> *)parts {
    NSMutableArray<SGDJScore *> *scores = [NSMutableArray array];
    [self traitsOf:note each:^(NSString *subject, NSString *name, double part) {
        SGDJScore *score = [self scoreOf:subject named:name for:note];
        if (!score) return;
        [scores addObject:score];
        [parts addObject:@(part)];
    }];
    return scores;
}

static double sumOf(NSArray<SGDJScore *> *scores, NSArray<NSNumber *> *parts) {
    double sum = 0;
    for (NSUInteger i = 0; i < scores.count; i++) sum += parts[i].doubleValue * scores[i]->mean;
    return sum;
}

// A song was `heard` to its end or not, and counts by `weight`.
static void learn(BOOL heard, double weight, NSArray<SGDJScore *> *scores, NSArray<NSNumber *> *parts) {
    double doubt = 0;
    for (NSUInteger i = 0; i < scores.count; i++) doubt += parts[i].doubleValue * parts[i].doubleValue * scores[i]->doubt;
    double chance = 1 / (1 + exp(-sumOf(scores, parts))), q = weight * chance * (1 - chance);
    for (NSUInteger i = 0; i < scores.count; i++) {
        double part = parts[i].doubleValue;
        scores[i]->mean += part * scores[i]->doubt * weight * (heard - chance) / (1 + q * doubt);
        scores[i]->doubt -= part * part * scores[i]->doubt * scores[i]->doubt * q / (1 + q * doubt);
    }
}

- (double)chanceOf:(SGDJNote *)note {
    __block double sum = [_overall meanAt:note.at];
    [self subjectsOf:note each:^(NSString *subject, NSString *name, double part) {
        SGDJScore *score = self->_scores[subject];
        sum += part * (score ? [score meanAt:note.at] : startOf(subject));
    }];
    return 1 / (1 + exp(-([_level meanAt:note.at] + sum * [_slope meanAt:note.at])));
}

#pragma mark - This session

static void goesOn(NSMutableArray<SGDJNote *> *session, SGDJNote *note) {
    if (note.at - note.lasted - session.lastObject.at > kBreak) [session removeAllObjects];
    [session addObject:note];
    if (session.count > kSession) [session removeObjectAtIndex:0];
}

// By trait, how much better or worse this session's songs went than the scores above expect of them. Those stay as they are.
- (NSDictionary<NSString *, SGDJScore *> *)moodAt:(double)now {
    NSMutableArray<SGDJNote *> *session = _session;
    if (_quick.count && !_searches) {   // skipped just now: for good they count once it is clear that they are no search
        session = [_session mutableCopy];
        for (SGDJNote *note in _quick) goesOn(session, note);
    }
    if (now - session.lastObject.at > kBreak) return nil;
    if (_mood) return _mood;
    NSMutableDictionary<NSString *, SGDJScore *> *mood = [NSMutableDictionary dictionary];
    NSUInteger since = session.count;
    for (SGDJNote *note in session) {
        since--;
        double chance = [self chanceOf:note];
        NSMutableArray<SGDJScore *> *scores = [NSMutableArray arrayWithObject:[SGDJScore start:log(chance / (1 - chance)) deviation:0 days:1]];   // what was expected, which does not move
        NSMutableArray<NSNumber *> *parts = [NSMutableArray arrayWithObject:@1];
        [self traitsOf:note each:^(NSString *subject, NSString *name, double part) {
            if (!isOfMoods(subject) || note.at <= self->_forgot[subject].doubleValue) return;
            [scores addObject:mood[subject] ?: (mood[subject] = [SGDJScore start:0 deviation:kMood days:1])];
            [parts addObject:@(part)];
        }];
        BOOL heard = note.end == SGDJEndFinished;
        double says = heard || note.heard < SGDJQuick ? 1 : SGDJSkipSays(note.heard, note.length);   // "not now" is what this is about
        learn(heard, says * exp2(-(double)since / kMoodHalf), scores, parts);
    }
    return _mood = mood;
}

- (void)learn:(BOOL)heard from:(SGDJNote *)note {
    double weight = heard ? 1 : SGDJSkipSays(note.heard, note.length);
    [_overall ageTo:note.at];
    NSMutableArray<NSNumber *> *parts = [NSMutableArray arrayWithObject:@1];
    NSMutableArray<SGDJScore *> *scores = [NSMutableArray arrayWithObject:_overall];
    [self subjectsOf:note each:^(NSString *subject, NSString *name, double part) {
        SGDJScore *score = [self scoreOf:subject named:name for:note];
        if (!score) return;
        [scores addObject:score];
        [parts addObject:@(part)];
    }];
    goesOn(_session, note);
    [_level ageTo:note.at];
    [_slope ageTo:note.at];
    learn(heard, 1, @[_level, _slope], @[@1, @(sumOf(scores, parts))]);
    learn(heard, weight, scores, parts);
    for (SGDJScore *score in scores) {
        score->songs++;
        score->skipped += weight > 0.1 && !heard;
    }
}

// A song that the listener asked for, queued or played says something for its artist and its traits when it was heard. When it was not, the request can have been
// understood wrong.
- (void)chosen:(SGDJNote *)note {
    if (!SGDJHeardOut(note)) return;
    SGDJScore *artist = [self scoreOf:note.artist named:note.artistName for:note];
    NSMutableArray<NSNumber *> *parts = [NSMutableArray arrayWithArray:artist ? @[@1] : @[]];
    NSArray<SGDJScore *> *scores = [artist ? @[artist] : @[] arrayByAddingObjectsFromArray:[self traitsOf:note parts:parts]];
    learn(YES, 0.5, scores, parts);
    for (SGDJScore *score in scores) score->songs++;
}

// A song was `liked` or not, and counts by `weight`. How far that moved its artist's.
- (double)likes:(BOOL)liked weight:(double)weight from:(SGDJNote *)note {
    if (!note.artist.length || note.at <= _forgot[note.artist].doubleValue) return 0;
    SGDJScore *artist = _liking[note.artist] ?: (_liking[note.artist] = [SGDJScore start:0 deviation:0.7 days:180]);
    [_likes ageTo:note.at];
    [artist ageTo:note.at];
    double before = artist->mean;
    learn(liked, weight, @[_likes, artist], @[@1, @1]);
    return artist->mean - before;
}

- (void)save:(SGDJNote *)note up:(BOOL)up counts:(BOOL)counts {
    SGDJScore *artist = [self scoreOf:note.artist named:note.artistName for:note];
    NSMutableArray<NSNumber *> *parts = [NSMutableArray array];
    NSArray<SGDJScore *> *traits = [self traitsOf:note parts:parts];
    void (^move)(SGDJScore *, double) = ^(SGDJScore *score, double by) {
        double mean = score->mean;
        score->mean = up ? MAX(mean, MIN(kSavedMost, mean + by)) : MIN(mean, MAX(-kSavedMost, mean - by));
        if (counts) score->saved = MAX(0, score->saved + (up ? 1 : -1));
    };
    if (artist) move(artist, artist->doubt);
    for (NSUInteger i = 0; i < traits.count; i++) move(traits[i], traits[i]->doubt * parts[i].doubleValue * parts[i].doubleValue);
}

// Only the first thing written down of a song makes it a find.
- (void)find:(SGDJNote *)note {
    if ([note.cut isEqualToString:SGDJCutClosed]) return;   // the rest of it can still play
    if (note.what == SGDJNoteAutoplay && note.end != SGDJEndFinished) {   // the listener did not choose it and did not hear it out
        [_met addObject:note.song];
        return;
    }
    BOOL known = !_finds[note.song] && [_met containsObject:note.song], plays = note.what == SGDJNotePlayed && !note.asked;
    BOOL new = note.kind == SGDJKindNew || note.kind == SGDJKindMix || note.kind == SGDJKindPopular || note.kind == SGDJKindRadio || note.kind == SGDJKindYear;
    // A song's radio starts with that song, which the listener knows. After a relaunch nothing says where a song of a search came from.
    if ([note.source isEqualToString:SGDJStation(note.song)] || [note.source isEqualToString:SGDJTasters]) new = NO;
    BOOL ends = note.end == SGDJEndSkipped || note.end == SGDJEndSearched;
    if (known || !plays || ends || [_returned containsObject:note.song]) _finds[note.song] = nil;
    else if (_finds[note.song]) {
        [_returned addObject:note.song];
        _finds[note.song] = @(note.at);
    }
    else if (new && SGDJHeardOut(note) && note.alone < kAlone) _finds[note.song] = @(note.at);
    [_met addObject:note.song];
}

- (NSSet<NSString *> *)finds { return [NSSet setWithArray:_finds.allKeys]; }

- (NSArray<NSString *> *)findsDueAt:(double)now {
    enum { kFirst = 5, kAgain = 14, kLost = 60 };   // days
    NSArray<NSString *> *due = [_finds.allKeys filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSString *song, NSDictionary *bindings) {
        double days = (now - self->_finds[song].doubleValue) / 86400;
        return days >= ([self->_returned containsObject:song] ? kAgain : kFirst) && days < kLost;
    }]];
    // More finds come than can return. With the oldest first, each would wait until it is nearly given up.
    return [due sortedArrayUsingComparator:^NSComparisonResult(NSString *a, NSString *b) {
        BOOL again = [self->_returned containsObject:a];
        if (again != [self->_returned containsObject:b]) return again ? NSOrderedAscending : NSOrderedDescending;
        return [self->_finds[b] compare:self->_finds[a]] ?: [a compare:b];
    }];
}

#pragma mark - An empty room

// Whether the listener touched something after a song that ended when `alone` others had ended without a touch.
static BOOL touches(SGDJNote *note, NSInteger alone) {
    switch (note.what) {
        case SGDJNotePlayed: case SGDJNoteQueued: case SGDJNoteOwn: case SGDJNoteElse: case SGDJNoteAutoplay:
            return note.end == SGDJEndSkipped || note.end == SGDJEndSearched || note.ahead || note.back || note.alone <= alone;   // with a pause or a tap in between it is counted anew
        default: return YES;   // a like, a hidden song, a playlist
    }
}

// A song that ended untouched after others can have played to an empty room, so it waits. If it never counted, the DJ would learn from every skip and from few of the songs that were let play.
- (BOOL)waits:(SGDJNote *)note {
    double touch = note.at - note.lasted;   // at the earliest: a song can have been paused for long
    BOOL away = _waits.count && touch - _waits[0].at > kAway;
    if (_waits.count && touches(note, _waits.lastObject.alone)) {
        NSArray<SGDJNote *> *heard = away ? @[] : _waits;
        _waits = [NSMutableArray array];
        for (SGDJNote *one in heard) if (touch - one.at <= kThere) {
            if (one.what == SGDJNotePlayed) [self loves:one];
            [self heard:one];
        }
    }
    BOOL counts = note.what == SGDJNotePlayed || note.what == SGDJNoteQueued || note.what == SGDJNoteOwn;
    if (!counts || note.alone < kAlone || note.ahead || note.back || !SGDJHeardOut(note)) return NO;
    if (away && _waits.count > 1) [_waits removeLastObject];   // none of them counts any more, but for when it began and how many there were
    [_waits addObject:note];
    return YES;
}

- (void)heard:(SGDJNote *)note {
    if (note.what == SGDJNoteOwn) [self likes:YES weight:0.5 from:note];
    if (note.what != SGDJNotePlayed || note.asked) [self chosen:note];
    else [self learn:YES from:note];
}

// Whether a song of the DJ's that they heard or skipped was liked: playing it again is as good as a like. One they know can be liked already, so that no like says nothing.
- (void)loves:(SGDJNote *)note {
    if (note.asked) return;
    if (note.again > 0) [self likes:YES weight:1 from:note];
    else if (note.kind != SGDJKindFamiliar && !_liked[note.song]) [self likes:NO weight:1 from:note];
}

- (void)take:(SGDJNote *)note {
    if (note.what == SGDJNoteChoice) return;   // of no song, so nobody met one
    _mood = nil;
    [self find:note];
    BOOL waits = [self waits:note];
    switch (note.what) {
        case SGDJNoteLiked:
        case SGDJNoteAdded:
            {
                BOOL counts = [self hasPlayed:note.song] && !_liked[note.song];
                _liked[note.song] = @(note.at);
                if (counts) _moved[note.song] = @([self likes:YES weight:1 from:note]);
            }
            [self save:note up:YES counts:YES];
            return;
        case SGDJNoteUnliked:
            if (_liking[note.artist] && _moved[note.song] && _liked[note.song].doubleValue > _forgot[note.artist].doubleValue) {
                SGDJScore *artist = _liking[note.artist];
                [artist ageTo:note.at];
                artist->mean -= _moved[note.song].doubleValue * exp2((_liked[note.song].doubleValue - note.at) / (180 * 86400));
            }
            _moved[note.song] = nil;
            _liked[note.song] = nil;
            [self save:note up:NO counts:YES];
            return;
        case SGDJNoteHidden:
            if (_hidden[note.song]) return;   // one tap can come as two calls of Spotify's
            _hidden[note.song] = note;
            [self save:note up:NO counts:NO];
            return;
        case SGDJNoteUnhidden:
            [_hidden removeObjectForKey:note.song];
            [self save:note up:YES counts:NO];
            return;
        case SGDJNoteQueued:
        case SGDJNoteOwn: if (!waits && SGDJHeardOut(note)) [self heard:note]; return;
        case SGDJNotePlayed: break;
        case SGDJNoteRemoved: return;   // tidying up a playlist
        default: return;                // only written down, or of a newer version
    }
    // One that was liked while it played for the first time counts now, however it ended, and one liked later counted then.
    BOOL during = ![self hasPlayed:note.song] && _liked[note.song].doubleValue >= note.at - MAX(note.lasted, note.heard) - 5;
    BOOL quick = note.end == SGDJEndSkipped && note.heard < SGDJQuick && !note.asked;
    if (during) _moved[note.song] = @([self likes:YES weight:1 from:note]);
    else if (!quick && (note.end == SGDJEndSkipped || (SGDJHeardOut(note) && !waits))) [self loves:note];
    [_played addObject:note.song];
    if (!quick || note.at - _quick.lastObject.at > 30) {
        if (!_searches) for (SGDJNote *one in _quick) {
            [self loves:one];
            [self learn:NO from:one];
        }
        [_quick removeAllObjects];
        _searches = NO;
    }
    if (quick) {
        [_quick addObject:note];
        _searches |= SGDJSearches([_quick valueForKey:@"at"]);
    }
    else if (note.end == SGDJEndSkipped && !note.asked) [self learn:NO from:note];
    else if (SGDJHeardOut(note) && !waits) [self heard:note];
}

#pragma mark - What comes of it

- (double)scoreFor:(NSString *)subject at:(double)now {
    switch ((SGDJWord)[_told[subject][@"word"] integerValue]) {
        case SGDJWordMore: return kTold;
        case SGDJWordLess: return -kTold;
        case SGDJWordWrong: return 0;
        case SGDJWordNone: break;
    }
    SGDJScore *score = _scores[subject];
    return score ? [score meanAt:now] : startOf(subject);
}

- (NSDictionary<NSString *, NSNumber *> *)weightsAt:(double)now {
    NSMutableDictionary *weights = [NSMutableDictionary dictionary];
    for (NSString *subject in [_scores.allKeys arrayByAddingObjectsFromArray:_told.allKeys ?: @[]])
        if (!isArtist(subject) && !isKind(subject) && !SGDJIsTrait(subject) && !isLate(subject)) weights[subject] = @(2 * [self scoreFor:subject at:now]);
    double best = -INFINITY;
    for (NSInteger kind = 0; kind < SGDJKindHoliday; kind++) best = MAX(best, [self scoreFor:SGDJKindSubject(kind) at:now]);
    // What comes for a few weeks says nothing about the kinds that play all year.
    // A kind that is skipped a lot still comes, or nothing could change the DJ's mind. New music comes at least half as often as it would.
    for (NSInteger kind = 0; kind < SGDJKinds; kind++) {
        NSString *subject = SGDJKindSubject(kind);
        weights[subject] = @(MIN(1, MAX(kind == SGDJKindNew ? 0.5 : 0.3, exp([self scoreFor:subject at:now] - best))));
    }
    return weights;
}

- (BOOL)neverPlays:(NSString *)artist { return [_told[artist][@"word"] integerValue] == SGDJWordLess; }

- (BOOL)neverPlaysAny {
    for (NSString *subject in _told) if (isArtist(subject) && [self neverPlays:subject]) return YES;
    return NO;
}

- (BOOL)leavesOut:(NSString *)artist at:(double)now random:(double (^)(void))random {
    double in = [self letsIn:artist at:now];
    return in == 0 || (in < 1 && random() < 1 - in);
}

- (double)letsIn:(NSString *)artist at:(double)now {
    if (!artist) return 1;
    return [self neverPlays:artist] ? 0 : [self scoreFor:artist at:now] < kLeftOut ? 0.25 : 1;
}

- (BOOL)leavesOutAnyAt:(double)now {
    for (NSString *subject in [_scores.allKeys arrayByAddingObjectsFromArray:_told.allKeys ?: @[]]) if (isArtist(subject) && [self scoreFor:subject at:now] < kLeftOut) return YES;
    return NO;
}

- (double)leanTo:(NSArray<NSString *> *)traits late:(BOOL)late at:(double)now {
    double sum = 0;
    if (late) traits = traitsAt(traits, now, _zone);
    for (NSString *trait in traits) if (!isLate(trait) || !_told[traitOf(trait)]) sum += (_told[trait] ? 1 : partOf(traits.count)) * [self scoreFor:trait at:now];
    return 2 * sum;
}

// How uncertain a score is, as a deviation squared, and `most` for one that nothing was learned for.
static double doubtOf(SGDJScore *score, double most, double now) { return score ? score->doubtAtStart + (score->doubt - score->doubtAtStart) * [score staysAt:now] : most; }

- (double)leanToSong:(SGDJNote *)note late:(BOOL)late {
    NSDictionary<NSString *, NSNumber *> *numbers = note.facts.numbers;
    __block double sum = [self leanTo:note.traits late:late at:note.at];
    [self traitsOf:note each:^(NSString *subject, NSString *name, double part) {
        if (numbers[subject]) sum += 2 * (self->_told[subject] ? part / SGDJNumberCounts : part) * [self scoreFor:subject at:note.at];   // what the listener said counts in full
    }];
    NSDictionary<NSString *, SGDJScore *> *mood = SGDJCounts.session ? [self moodAt:note.at] : nil;
    if (mood) [self traitsOf:note each:^(NSString *subject, NSString *name, double part) {
        if (mood[subject] && !self->_told[subject]) sum += 2 * SGDJCounts.session * part * mood[subject]->mean;
    }];
    return sum;
}

- (double)worthOf:(SGDJNote *)note late:(BOOL)late {
    double now = note.at;
    __block double doubt = doubtOf(_scores[note.artist], 0.49, now);
    [self traitsOf:note each:^(NSString *subject, NSString *name, double part) { if (!isLate(subject)) doubt += part * part * doubtOf(self->_scores[subject], 0.25, now); }];
    BOOL again = [self hasPlayed:note.song];
    double likes = _told[note.artist] || again ? 0 : [_liking[note.artist] meanAt:now], ends = note.artist ? [self scoreFor:note.artist at:now] : 0;
    if (again && !_told[note.artist]) ends = MIN(0, ends);   // an artist whose songs are finished comes with other songs, or the same ones would play again and again
    return [self leanToSong:note late:late] + 2 * (SGDJCounts.artist * ends + SGDJCounts.likes * likes + SGDJCounts.unsure * sqrt(doubt));
}

- (BOOL)leansAt:(double)now {
    for (NSString *subject in [_scores.allKeys arrayByAddingObjectsFromArray:_told.allKeys ?: @[]]) if (SGDJIsTrait(subject) && fabs([self scoreFor:subject at:now]) >= kLeans) return YES;
    return NO;
}

- (double)drawTo:(NSString *)artist at:(double)now { return exp2(2 * [self scoreFor:artist at:now]); }

- (NSArray<SGDJThought *> *)thoughtsAt:(double)now {
    NSMutableArray<SGDJThought *> *thoughts = [NSMutableArray array];
    [_scores enumerateKeysAndObjectsUsingBlock:^(NSString *subject, SGDJScore *score, BOOL *stop) {
        double mean = [score meanAt:now];
        if (self->_told[subject] || fabs(mean) < kThought || (score->songs < kThoughtSongs && !score->saved && mean > kLeftOut) || (!isKind(subject) && !SGDJIsTrait(subject) && !score.name)) return;
        SGDJThought *thought = [SGDJThought new];
        thought.subject = subject;
        thought.name = score.name;
        thought.kind = isKind(subject) ? [subject substringFromIndex:5].integerValue : -1;
        thought.likes = mean > 0;
        thought.songs = score->songs;
        thought.skipped = score->skipped;
        thought.saved = (NSUInteger)score->saved;
        [thoughts addObject:thought];
    }];
    [thoughts sortUsingComparator:^NSComparisonResult(SGDJThought *a, SGDJThought *b) {
        return [@(fabs([self->_scores[b.subject] meanAt:now])) compare:@(fabs([self->_scores[a.subject] meanAt:now]))] ?: [a.subject compare:b.subject];
    }];
    NSUInteger traits = 0;
    for (SGDJThought *thought in [thoughts copy]) if (SGDJIsTrait(thought.subject) && ++traits > SGDJTraitsMost) [thoughts removeObject:thought];
    return [thoughts subarrayWithRange:NSMakeRange(0, MIN(thoughts.count, (NSUInteger)SGDJThoughtsMost))];
}
@end
