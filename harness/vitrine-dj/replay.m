// Judges what Vitrine DJ learns by, on a history: each song is guessed before it is learned from, as it was on the phone. The model is the DJ's own (SGDJTaste.m), alone and with a
// feature that it does not have. There is no real history yet, so the second half makes listeners up. They say whether a feature could help somebody who cares about it, and what it costs somebody
// who does not. They do not say how many people care.
#import "Shared/VitrineDJ/SGDJTaste.h"
#import "Shared/VitrineDJ/SGDJSets.h"
#import "replay.h"

static const double kDay = 86400, kNow = 1800000000;

#pragma mark - Features

static NSArray<NSString *> *features(void) { return @[@"tempo", @"era", @"language", @"popularity", @"explicit", @"version", @"length", @"mode", @"step"]; }

static double yearOf(SGDJSong *song) {
    double year = [song.date substringToIndex:MIN(4u, song.date.length)].doubleValue;
    // A new edition has a late date. The recording's own number has two digits of an earlier year.
    double given = song.recording.length == 12 ? [song.recording substringWithRange:NSMakeRange(5, 2)].doubleValue : NAN;
    if (!isnan(given)) {
        given += given > 40 ? 1900 : 2000;
        year = year ? MIN(year, given) : given;
    }
    return year;
}
static double circle(double tempo) { double at = log2(tempo); return at - floor(at); }   // 80 is 160
static double apart(double a, double b) { double by = fabs(circle(a) - circle(b)); return MIN(by, 1 - by); }

// Shares `value` between the two nearest of points that are 1 apart.
static void between(NSMutableDictionary<NSString *, NSNumber *> *all, NSString *name, double value, NSInteger around, double scale) {
    NSInteger low = (NSInteger)floor(value), high = low + 1;
    double part = value - low;
    if (around) { low %= around; high %= around; }
    all[[NSString stringWithFormat:@"sound:%@:%ld", name, (long)low]] = @(scale * (1 - part));
    all[[NSString stringWithFormat:@"sound:%@:%ld", name, (long)high]] = @(scale * part);
}

static double sScale = 0.4;   // how far a feature can go from nothing before it is learned, against a trait
static NSDictionary<NSString *, NSNumber *> *has(NSString *feature, SGDJSong *song, SGDJSong *before) {
    NSMutableDictionary<NSString *, NSNumber *> *all = [NSMutableDictionary dictionary];
    if (!song) return all;
    if ([feature containsString:@"+"]) {   // some at once
        for (NSString *one in [feature componentsSeparatedByString:@"+"]) [all addEntriesFromDictionary:has(one, song, before)];
        return all;
    }
    void (^one)(NSString *, double) = ^(NSString *name, double value) { all[[@"sound:" stringByAppendingString:name]] = @(sScale * value); };
    if ([feature isEqual:@"tempo"] && song.tempo > 0) between(all, feature, 6 * circle(song.tempo), 6, sScale);
    if ([feature isEqual:@"era"] && yearOf(song)) between(all, feature, (MAX(1950, yearOf(song)) - 1950) / 10, 0, sScale);
    if ([feature isEqual:@"language"] && song.language) one([@"language:" stringByAppendingString:song.language], 1);
    if ([feature isEqual:@"popularity"] && song.popularity >= 0) between(all, feature, MIN(2, song.popularity / 40.0), 0, sScale);
    if ([feature isEqual:@"explicit"] && song.strong) one(feature, 1);
    if ([feature isEqual:@"version"]) for (NSString *kind in @[@"live", @"remix", @"acoustic"]) if ([song.version.lowercaseString containsString:kind]) one([@"version:" stringByAppendingString:kind], 1);
    if ([feature isEqual:@"length"] && song.length > 0) between(all, feature, MIN(4, song.length / 100), 0, sScale);
    if ([feature isEqual:@"mode"] && song.mode) one(@"mode", song.mode == 1 ? 0.5 : -0.5);
    if ([feature isEqual:@"step"] && before) {
        if (song.tempo > 0 && before.tempo > 0) one(@"step:tempo", 2 * apart(song.tempo, before.tempo));
        one(@"step:mood", fabs(song.lively - before.lively) / 2);
    }
    return all;
}

#pragma mark - A history

typedef struct { double loss, squares; int count, in[10], ended[10]; double said[10]; } Score;
static double lossOf(double chance, BOOL ended) { return -log(MAX(1e-9, ended ? chance : 1 - chance)); }
static void add(Score *score, double chance, BOOL ended) {
    int at = MIN(9, (int)(10 * chance));
    score->loss += lossOf(chance, ended);
    score->count++;
    score->in[at]++;
    score->ended[at] += ended;
    score->said[at] += chance;
}
static BOOL judged(SGDJNote *note, NSHashTable<SGDJNote *> *counts) { return note.what == SGDJNotePlayed && !note.asked && (note.end == SGDJEndSkipped || (note.end == SGDJEndFinished && [counts containsObject:note])); }
// The songs that the DJ learns from, now or once the listener touches something: of the others nobody knows whether they were heard.
static NSHashTable<SGDJNote *> *countsIn(NSArray<SGDJNote *> *notes) {
    NSHashTable<SGDJNote *> *all = [NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality];
    SGDJTaste *taste = [[SGDJTaste alloc] initWithTold:nil forgot:nil];
    taste.tries = ^(SGDJNote *note) { [all addObject:note]; return @{}; };
    for (SGDJNote *note in notes) [taste take:note];
    return all;
}
static BOOL isPlay(SGDJNote *note) { return note.what == SGDJNotePlayed || note.what == SGDJNoteOwn || note.what == SGDJNoteQueued || note.what == SGDJNoteAutoplay; }

// The song that was before each, by the time of its note.
static NSMapTable<SGDJNote *, SGDJSong *> *befores(NSArray<SGDJNote *> *notes) {
    NSMapTable *all = [NSMapTable strongToStrongObjectsMapTable];
    SGDJNote *last;
    for (SGDJNote *note in notes) if (isPlay(note)) {
        if (last.facts && note.lasted && fabs(note.at - note.lasted - last.at) < 30) [all setObject:last.facts forKey:note];
        last = note;
    }
    return all;
}

static NSArray<NSNumber *> *replay(NSArray<SGDJNote *> *notes, NSArray<NSString *> *with, Score *score) {
    NSMapTable<SGDJNote *, SGDJSong *> *before = with.count ? befores(notes) : nil;
    SGDJTaste *taste = [[SGDJTaste alloc] initWithTold:nil forgot:nil];
    if (with.count) taste.tries = ^(SGDJNote *note) {
        NSMutableDictionary *all = [NSMutableDictionary dictionary];
        for (NSString *feature in with) [all addEntriesFromDictionary:has(feature, note.facts, [before objectForKey:note])];
        return all;
    };
    NSMutableArray<NSNumber *> *losses = [NSMutableArray array];
    NSHashTable<SGDJNote *> *counts = countsIn(notes);
    for (SGDJNote *note in notes) @autoreleasepool {
        if (judged(note, counts)) {
            double chance = [taste chanceOf:note];
            add(score, chance, note.end == SGDJEndFinished);
            [losses addObject:@(lossOf(chance, note.end == SGDJEndFinished))];
        }
        [taste take:note];
    }
    return losses;
}

static Score average(NSArray<SGDJNote *> *notes) {
    Score score = {0};
    double ended = 1, all = 2;
    NSHashTable<SGDJNote *> *counts = countsIn(notes);
    for (SGDJNote *note in notes) if (judged(note, counts)) {
        add(&score, ended / all, note.end == SGDJEndFinished);
        ended += note.end == SGDJEndFinished;
        all++;
    }
    return score;
}

static void show(const char *name, Score score) {
    printf("%-28s log loss %.4f\n", name, score.loss / MAX(1, score.count));
    for (int i = 0; i < 10; i++) if (score.in[i]) printf("      said %2.0f %%, ended %2.0f %% of %d songs\n", 100 * score.said[i] / score.in[i], 100.0 * score.ended[i] / score.in[i], score.in[i]);
}

int DJReplay(NSString *history, NSString *songs) {
    NSMutableDictionary<NSString *, SGDJSong *> *facts = [NSMutableDictionary dictionary];
    NSArray *(^lines)(NSString *) = ^(NSString *path) { return [[NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:nil] componentsSeparatedByString:@"\n"]; };
    for (NSString *line in lines(songs)) {
        SGDJSong *song = [SGDJSong songOf:line];
        if (song) facts[song.song] = song;
    }
    NSMutableArray<SGDJNote *> *notes = [NSMutableArray array];
    int known = 0;
    for (NSString *line in lines(history)) {
        SGDJNote *note = [SGDJNote noteOf:line];
        if (!note) continue;
        note.facts = facts[note.song];
        [notes addObject:note];
    }
    NSHashTable<SGDJNote *> *counts = countsIn(notes);
    for (SGDJNote *note in notes) known += judged(note, counts) && note.facts;
    Score mean = average(notes), today = {0};
    if (!mean.count) {
        printf("no song of the DJ's own in this file\n");
        return 1;
    }
    NSArray<NSNumber *> *base = replay(notes, @[], &today);
    printf("%d songs that the DJ picked, %d of them with what they are%s\n\n", mean.count, known, mean.count < 1000 ? ". Under 1,000, this says little" : "");
    show("one average", mean);
    show("the DJ's model", today);
    Score then = {0};   // by an older version of it, perhaps
    for (SGDJNote *note in notes) if (judged(note, counts) && note.odds.ends) add(&then, note.odds.ends, note.end == SGDJEndFinished);
    if (then.count) show("what was said on the phone", then);
    printf("\nwith one more feature: change of the log loss for each song, below 0 is better, and the error of it\n");
    for (NSString *feature in features()) {
        Score more = {0};
        NSArray<NSNumber *> *losses = replay(notes, @[feature], &more);
        double sum = 0, squares = 0;
        for (NSUInteger i = 0; i < losses.count; i++) {
            double by = losses[i].doubleValue - base[i].doubleValue;
            sum += by;
            squares += by * by;
        }
        double by = sum / losses.count;
        printf("  %-12s %+.4f  (%.4f)\n", feature.UTF8String, by, sqrt((squares / losses.count - by * by) / losses.count));
    }
    return 0;
}

#pragma mark - Made-up listeners

enum { kGenres = 12, kArtists = 60, kSongs = 12, kAll = kGenres * kArtists * kSongs };
static NSArray<SGDJSong *> *sWorld;
static double sLogTempo[kAll], sYear[kAll], sPopular[kAll], sMood[kAll];
static int sLanguage[kAll];
static double gauss(void) { return sqrt(-2 * log(1 - drand48())) * cos(2 * M_PI * drand48()); }
static double inside(double value, double low, double high) { return MIN(high, MAX(low, value)); }

// Genres with their own tempos, moods and years, artists with their own language, years and fame.
static void makeWorld(void) {
    if (sWorld) return;
    srand48(11);
    NSArray *genres = @[@"pop", @"rock", @"hip hop", @"electronic", @"jazz", @"classical", @"country", @"metal", @"folk", @"r&b", @"reggae", @"latin"], *languages = @[@"en", @"es", @"fr", @"zxx", @"ko"];
    NSMutableArray<SGDJSong *> *world = [NSMutableArray array];
    for (int genre = 0; genre < kGenres; genre++) {
        double beats = 85 + 50 * drand48(), mood = 1.4 * drand48() - 0.7, years = 1975 + 40 * drand48();
        for (int artist = 0; artist < kArtists; artist++) {
            int language = drand48() < 0.65 ? 0 : 1 + (int)(4 * drand48());
            double year = inside(years + 14 * gauss(), 1955, 2024), fame = 45 + 18 * gauss();
            for (int i = 0; i < kSongs; i++) {
                NSUInteger at = world.count;
                SGDJSong *song = [SGDJSong new];
                song.song = [NSString stringWithFormat:@"spotify:track:%lu", (unsigned long)at];
                song.at = kNow;
                song.artists = @[[NSString stringWithFormat:@"spotify:artist:%d", genre * kArtists + artist]];
                double lively = inside(mood + 0.6 * gauss(), -1, 1);
                song.tempo = beats * exp2(0.35 * gauss() + 0.2 * lively);
                song.wordList = @"";
                song.words = @{genres[genre]: @0.9, @"energetic": @(MAX(0.01, 0.5 + 0.5 * lively)), @"calm": @(MAX(0.01, 0.5 - 0.5 * lively)), drand48() < 0.5 ? @"happy" : @"sad": @(0.5 + 0.4 * drand48())};
                song.language = languages[language];
                double when = round(inside(year + 5 * gauss(), 1950, 2026));
                song.date = [NSString stringWithFormat:@"%.0f", when];
                song.popularity = (NSInteger)inside(fame + 12 * gauss(), 0, 100);
                song.strong = drand48() < (genre == 2 ? 0.6 : 0.12);
                song.version = drand48() < 0.06 ? @"Live" : drand48() < 0.05 ? @"Remix" : nil;
                song.length = inside(215 + 55 * gauss(), 90, 600);
                song.mode = drand48() < 0.6 ? 2 : 1;
                sLogTempo[at] = circle(song.tempo);
                sYear[at] = when;
                sPopular[at] = song.popularity;
                sMood[at] = song.lively;
                sLanguage[at] = language;
                NSString *line = song.line;   // as it is read from the file
                SGDJSong *read = [SGDJSong songOf:line];
                read.words = song.words;
                [world addObject:read];
            }
        }
    }
    sWorld = world;
}

typedef struct {
    double all, kind[SGDJKinds], genre[kGenres], artist[kGenres * kArtists], mood, source[24];
    double tempo, year; int language, sign;
    double loves[kGenres], lovesArtist[kGenres * kArtists];   // what they like more than they finish, or less
    int moves;                 // songs in one mood, 0 for always the same. A session begins in a new one. Below 0: any number of songs, so many on average
    BOOL leaves, away;         // in every second session they go out for hours and the DJ plays on; and they are out now
    int sets;                  // of a session
    double wants[kGenres], lively;   // now
} Listener;

static void meet(Listener *who) {
    who->sets = 6;
    who->all = 0.6 + 0.5 * gauss();
    for (int i = 0; i < SGDJKinds; i++) who->kind[i] = 0.35 * gauss();
    for (int i = 0; i < kGenres; i++) who->genre[i] = 0.6 * gauss();
    for (int i = 0; i < kGenres * kArtists; i++) who->artist[i] = 0.6 * gauss();
    for (int i = 0; i < 24; i++) who->source[i] = 0.3 * gauss();
    who->mood = 0.5 * gauss();
    for (int i = 0; i < kGenres; i++) who->loves[i] = 0.5 * who->genre[i] + 0.5 * gauss();
    for (int i = 0; i < kGenres * kArtists; i++) who->lovesArtist[i] = 0.5 * who->artist[i] + 0.6 * gauss();
    who->tempo = drand48();
    who->year = 1965 + 60 * drand48();
    who->language = (int)(5 * drand48());
    who->sign = drand48() < 0.5 ? -1 : 1;
}

// About 1 between a song that has what they care for and one that has not, on the scale where 1 takes 50 % to 73 %.
static double cares(NSString *feature, const Listener *who, int song, int before) {
    SGDJSong *one = sWorld[song];
    if (!feature) return 0;
    if ([feature isEqual:@"tempo"]) return 0.7 * cos(2 * M_PI * (sLogTempo[song] - who->tempo));
    if ([feature isEqual:@"era"]) return 0.7 - 0.05 * MIN(35, fabs(sYear[song] - who->year));
    if ([feature isEqual:@"language"]) return who->sign > 0 ? (sLanguage[song] == who->language ? 0.9 : -0.3) : (sLanguage[song] == who->language ? -1.2 : 0.1);
    if ([feature isEqual:@"popularity"]) return who->sign * (sPopular[song] - 45) / 30;
    if ([feature isEqual:@"explicit"]) return one.strong ? -1.2 : 0.1;
    if ([feature isEqual:@"version"]) return one.version ? -1.2 : 0.1;
    if ([feature isEqual:@"length"]) return who->sign * (one.length - 215) / 80;
    if ([feature isEqual:@"mode"]) return who->sign * (one.mode == 1 ? 0.6 : -0.4);
    if ([feature isEqual:@"step"] && before >= 0) return 0.5 - 2.4 * apart(one.tempo, sWorld[before].tempo) - 0.5 * fabs(sMood[song] - sMood[before]);
    return 0;
}
static int artistOf(int song) { return song / kSongs; }
static double chanceOf(const Listener *who, NSString *feature, int song, int before, SGDJKind kind, int source) {
    int genre = song / (kArtists * kSongs);
    double sum = who->all + who->kind[kind] + who->source[source] + who->genre[genre] + who->artist[artistOf(song)] + who->mood * sMood[song] + cares(feature, who, song, before) + who->wants[genre] + who->lively * sMood[song];
    return 1 / (1 + exp(-sum));
}
static double likes(const Listener *who, int song) { return 1 / (1 + exp(3.2 - who->loves[song / (kArtists * kSongs)] - who->lovesArtist[artistOf(song)])); }   // when they heard it to its end

// The sources of a DJ: seven mixes of two genres, and one or two of each other kind.
enum { kSources = 14 };
static NSArray<SGDJSource *> *sourcesOf(int genres[kSources][2]) {
    NSMutableArray<SGDJSource *> *all = [NSMutableArray array];
    for (int i = 0; i < kSources; i++) {
        SGDJKind kind = (SGDJKind)(i < 7 ? SGDJKindMix : i < 9 ? SGDJKindRadio : i < 11 ? SGDJKindFamiliar : i == 11 ? SGDJKindPopular : i == 12 ? SGDJKindNew : SGDJKindNow);
        [all addObject:[SGDJSource source:[NSString stringWithFormat:@"spotify:playlist:%d", i] kind:kind]];
        genres[i][0] = (int)(kGenres * drand48());
        genres[i][1] = (int)(kGenres * drand48());
    }
    return all;
}
static int songFrom(int source, SGDJKind kind, int genres[kSources][2], const Listener *who) {
    for (;;) {
        int song = genres[source][drand48() < 0.5] * kArtists * kSongs + (int)(kArtists * kSongs * drand48());
        if (kind == SGDJKindPopular && sPopular[song] < 60) continue;
        if (kind == SGDJKindNew && sYear[song] < 1995) continue;
        if (kind == SGDJKindFamiliar && who->artist[artistOf(song)] < 0) continue;
        return song;
    }
}

static SGDJNote *noteFor(int song, double at, BOOL ended, double lasted) {
    SGDJNote *note = [SGDJNote new];
    SGDJSong *facts = sWorld[song];
    note.at = at;
    note.song = facts.song;
    note.artist = facts.artists[0];
    note.artistName = [facts.artists[0] substringFromIndex:15];
    note.facts = facts;
    note.length = facts.length;
    double where = drand48();
    note.heard = ended ? facts.length : where < 0.35 ? 3 + 12 * drand48() : where < 0.8 ? 15 + (facts.length / 2 - 15) * drand48() : facts.length * (0.5 + 0.3 * drand48());
    note.end = ended ? SGDJEndFinished : SGDJEndSkipped;
    note.lasted = lasted;
    return note;
}

// As many of them as make a set on the phone, by their lengths.
static NSArray<NSNumber *> *sized(NSArray<NSNumber *> *songs) {
    NSMutableArray<NSString *> *all = [NSMutableArray array];
    NSMutableDictionary<NSString *, NSNumber *> *lengths = [NSMutableDictionary dictionary];
    for (NSNumber *song in songs) {
        SGDJSong *one = sWorld[song.unsignedIntegerValue];
        [all addObject:one.song];
        lengths[one.song] = @(one.length);
    }
    return [songs subarrayWithRange:NSMakeRange(0, SGDJSetOf(all, lengths, NO, ^{ return drand48(); }).count)];
}

typedef struct { double loss, ended, liked, fresh, artists, genres, again; int picks, untouched; } Result;   // the last: songs in a row that they let play
// How the DJ picks: by which more features, whether each set is picked only when the last one is over, and whether its songs are drawn again from those that were looked at when so many of the set before are still to be left:
// 3 on the phone, just before they go in the queue, and 0 for never.
typedef struct { NSString *with; BOOL late; int redraws; double knows; } Way;   // `knows`: it also knows the mood itself, which is the most that a session's score can bring

// One song plays. How many played in this mood.
static int hear(Listener *who, NSString *feature, int song, SGDJSource *source, NSArray<SGDJSource *> *sources, double *now, int *before, Result *result, int *perGenre, NSMutableSet<NSNumber *> *heard, NSMutableSet<NSNumber *> *artists,
                NSMutableArray<NSNumber *> *ended, SGDJTaste *taste, NSMutableArray<SGDJNote *> *history, unsigned short *own, int number) {
    if (*before < 0) number = result->untouched = 0;
    if (who->moves && (!number || (who->moves > 0 ? number % who->moves == 0 : erand48(own) * -who->moves < 1))) {
        for (int i = 0; i < kGenres; i++) who->wants[i] = erand48(own) < 0.3 ? 1 : -0.5;
        who->lively = erand48(own) < 0.5 ? 0.9 : -0.9;
    }
    double chance = chanceOf(who, feature, song, *before, source.kind, (int)[sources indexOfObject:source]), love = likes(who, song);
    BOOL ends = who->away || drand48() < chance;
    double lasts = ends ? sWorld[song].length : 60;
    *now += lasts;
    SGDJNote *note = noteFor(song, *now, ends, lasts);
    note.what = SGDJNotePlayed;
    note.traits = note.facts.traits;
    note.kind = source.kind;
    note.source = note.sourceName = source.uri;
    if (who->away) {
        note.alone = result->untouched++;
        [taste take:note];
        return 0;
    }
    result->loss += lossOf([taste chanceOf:note], ends);
    result->ended += chance;
    result->liked += chance * love;
    result->picks++;
    note.alone = result->untouched;
    result->untouched = ends ? result->untouched + 1 : 0;
    result->again += [heard containsObject:@(song)];
    [heard addObject:@(song)];
    result->fresh += ![artists containsObject:@(artistOf(song))];
    [artists addObject:@(artistOf(song))];
    perGenre[song / (kArtists * kSongs)]++;
    if (ends && drand48() < love) {
        SGDJNote *like = noteFor(song, *now - 20, YES, 0);
        like.what = SGDJNoteLiked;
        like.traits = note.traits;
        note.alone = result->untouched = 0;
        [taste take:like];
        [history addObject:like];
    }
    if (ends) [ended addObject:@(song)];
    [taste take:note];
    [history addObject:note];
    *before = song;
    return number + 1;
}

// A listener's sets, picked `way`. The chance that each pick is heard to its end is known here, so it is added up and not drawn.
static Result live(const Listener *of, NSString *feature, Way way, int plays, long seed, NSMutableArray<SGDJNote *> *history) {
    enum { kRecent = 300, kRadio = 7, kAway = 10 };
    Listener *who = malloc(sizeof *who);
    *who = *of;
    unsigned short own[3] = {(unsigned short)seed, 7, 9};   // the listener's moods are the same however the DJ picks
    srand48(seed);
    int genres[kSources][2], perGenre[kGenres] = {0}, number = 0;
    int (*of_)[2] = genres;
    NSArray<SGDJSource *> *sources = sourcesOf(genres);
    SGDJTaste *taste = [[SGDJTaste alloc] initWithTold:nil forgot:nil];
    int before = -1, *was = &before;
    if (way.with) taste.tries = ^(SGDJNote *note) { return has(way.with, note.facts, *was >= 0 ? sWorld[*was] : nil); };
    Result result = {0};
    double now = kNow - plays / 56.0 * kDay, *clock = &now;
    __block NSString *last;
    __block int radio = -1;
    NSMutableDictionary<NSString *, NSArray<NSNumber *> *> *looked = [NSMutableDictionary dictionary];
    NSMutableOrderedSet<NSNumber *> *recent = [NSMutableOrderedSet orderedSet];
    NSMutableSet<NSNumber *> *heard = [NSMutableSet set], *artists = [NSMutableSet set];
    NSMutableArray<NSNumber *> *ended = [NSMutableArray array];   // this session's
    double (^trueMood)(int) = ^(int song) { return 2 * way.knows * (who->wants[song / (kArtists * kSongs)] + who->lively * sMood[song]); };
    double (^worth)(int, SGDJSource *, BOOL) = ^(int song, SGDJSource *from, BOOL whole) {
        SGDJNote *one = [SGDJNote new];
        one.what = SGDJNotePlayed;
        one.at = *clock;
        one.facts = sWorld[song];
        one.song = one.facts.song;
        one.traits = one.facts.traits;
        one.artist = one.facts.artists[0];
        one.kind = from.kind;
        one.source = from.uri;
        return whole ? [taste leanToSong:one late:NO] + trueMood(song) : [taste worthOf:one late:NO] + trueMood(song);
    };
    __block SGDJSource *source;
    NSArray<NSNumber *> *(^pick)(NSUInteger) = ^(NSUInteger set) {
        srand48(seed * 7919 + (long)set * 2);   // the same luck for each way of picking, or its own effect would be lost in that
        NSMutableDictionary *by = [[taste weightsAt:*clock] mutableCopy];
        for (SGDJSource *one in sources) if (looked[one.uri]) {
            double sum = 0;
            for (NSNumber *song in looked[one.uri]) sum += worth(song.intValue, one, YES);
            by[one.uri] = @([by[one.uri] doubleValue] + inside(sum / looked[one.uri].count, -1.6, 1.6));
        }
        SGDJSource *from = source = SGDJNextSource(sources, set, last, by, ^{ return drand48(); });
        last = from.uri;
        int at = (int)[sources indexOfObject:from];
        NSMutableDictionary<NSString *, NSNumber *> *found = [NSMutableDictionary dictionary];
        for (int tries = 0; found.count < 14; tries++) {
            int song = songFrom(at, from.kind, of_, who);
            if (at == kRadio && radio >= 0 && drand48() < 0.85) {   // a song's radio: its genre and mood, mostly
                song = radio / (kArtists * kSongs) * kArtists * kSongs + (int)(kArtists * kSongs * drand48());
                if (fabs(sMood[song] - sMood[radio]) > 0.5) continue;
            }
            if (tries > 2000 || ![recent containsObject:@(song)]) found[sWorld[song].song] = @(song);
        }
        looked[from.uri] = [found objectsForKeys:[found.allKeys sortedArrayUsingSelector:@selector(compare:)] notFoundMarker:@0];
        NSArray<NSString *> *songs = SGDJLeaned([found.allKeys sortedArrayUsingSelector:@selector(compare:)], NO, 7, ^double(NSString *address) { return worth(found[address].intValue, from, NO); }, ^{ return drand48(); });
        NSArray<NSNumber *> *picked = sized([found objectsForKeys:songs notFoundMarker:@0]);
        [recent addObjectsFromArray:picked];
        while (recent.count > kRecent) [recent removeObjectAtIndex:0];
        // A set of familiar songs brings the radio of one of them, or half of the time of a song that was heard.
        if (from.kind == SGDJKindFamiliar) {
            radio = songFrom(at, from.kind, of_, who);
            if (ended.count && drand48() < 0.5) radio = ended.lastObject.intValue;
        }
        return picked;
    };
    // The introduction names the first song, so that one stays.
    NSArray<NSNumber *> *(^again)(NSArray<NSNumber *> *, SGDJSource *) = ^(NSArray<NSNumber *> *picked, SGDJSource *from) {
        NSMutableArray<NSNumber *> *all = [looked[from.uri] mutableCopy];
        [all removeObject:picked[0]];
        [all insertObject:picked[0] atIndex:0];
        NSArray<NSString *> *songs = SGDJLeaned([all valueForKey:@"stringValue"], YES, 7, ^double(NSString *song) { return worth(song.intValue, from, NO); }, ^{ return drand48(); });
        [recent removeObjectsInArray:picked];
        NSMutableArray<NSNumber *> *new = [NSMutableArray array];
        for (NSString *song in songs) [new addObject:@(song.intValue)];
        NSArray<NSNumber *> *set = sized(new);
        [recent addObjectsFromArray:set];
        return set;
    };
    NSArray<NSNumber *> *ready;
    SGDJSource *readyFrom;
    for (NSUInteger set = 0, of = 0, sets = 0, session = 0; result.picks < plays; set++, of++) @autoreleasepool {
        if (of == sets) {   // a new session
            now += kDay / 2 - 80 * 60;
            before = -1;
            [ended removeAllObjects];
            ready = nil;
            of = 0;
            sets = (NSUInteger)who->sets + (who->leaves && session++ % 2 ? kAway : 0);
        }
        BOOL away = sets > (NSUInteger)who->sets && of >= 3 && of < 3 + kAway;
        if (who->away && !away) number = 0;   // back in another mood
        who->away = away;
        NSArray<NSNumber *> *songs = ready ?: pick(set);
        SGDJSource *from = ready ? readyFrom : source;
        ready = nil;
        // The phone picks the next set as soon as this one plays.
        if (!way.late && of + 1 < sets) {
            ready = pick(set + 1);
            readyFrom = source;
        }
        srand48(seed * 7919 + (long)set * 2 + 1);
        for (NSUInteger i = 0; i < songs.count; i++) {
            if (ready && way.redraws && i == songs.count - MIN(songs.count, (NSUInteger)way.redraws)) ready = again(ready, readyFrom);
            number = hear(who, feature, songs[i].intValue, from, sources, &now, &before, &result, perGenre, heard, artists, ended, taste, history, own, number);
        }
        if (ready && way.redraws < 0) ready = again(ready, readyFrom);
    }
    double spread = 0;
    for (int i = 0; i < kGenres; i++) if (perGenre[i]) spread -= perGenre[i] / (double)result.picks * log(perGenre[i] / (double)result.picks);
    result.genres = exp(spread);   // as many genres as if all came as often
    result.artists = artists.count;
    free(who);
    return result;
}

typedef struct { double sum, squares; int count; } Mean;
static void put(Mean *mean, double value) { mean->sum += value; mean->squares += value * value; mean->count++; }
static double of(Mean mean) { return mean.sum / mean.count; }
static double errorOf(Mean mean) { return sqrt(MAX(0, mean.squares / mean.count - of(mean) * of(mean)) / mean.count); }

int DJListeners(int count, int plays, NSArray<NSString *> *some, double scale) {
    if (scale) sScale = scale;
    makeWorld();
    printf("%d made-up listeners of each sort, %d songs each. Log loss: change for each song, below 0 is better. Ended: change of the share of picks heard to their end, in points.\n\n", count, plays);
    printf("%-12s %-31s %-31s\n%-12s %-15s %-15s %-15s %-15s\n", "", "who care about it", "who do not", "feature", "log loss", "ended", "log loss", "ended");
    for (NSString *feature in some.count ? some : features()) {
        // "era:tempo+era" is a listener who cares about the first, with the DJ going by all of the others.
        NSString *cares_ = [feature componentsSeparatedByString:@":"].firstObject, *with_ = [feature componentsSeparatedByString:@":"].lastObject;
        Mean loss[2] = {{0}}, ended[2] = {{0}};
        for (int sort = 0; sort < 2; sort++) for (int i = 0; i < count; i++) @autoreleasepool {
            Listener *who = calloc(1, sizeof *who);
            srand48(1000 + i);
            meet(who);
            NSMutableArray<SGDJNote *> *notes = [NSMutableArray array];
            Result today = live(who, sort ? nil : cares_, (Way){0}, plays, 5000 + i, notes), more = live(who, sort ? nil : cares_, (Way){.with = with_}, plays, 5000 + i, nil);
            Score plain = {0}, with = {0};   // on the same songs
            replay(notes, @[], &plain);
            replay(notes, @[with_], &with);
            put(&loss[sort], with.loss / with.count - plain.loss / plain.count);
            put(&ended[sort], 100 * (more.ended / more.picks - today.ended / today.picks));
            free(who);
        }
        printf("%-12s", feature.UTF8String);
        for (int sort = 0; sort < 2; sort++) printf(" %+.4f (%.4f) %+5.2f (%.2f)  ", of(loss[sort]), errorOf(loss[sort]), of(ended[sort]), errorOf(ended[sort]));
        printf("\n");
        fflush(stdout);
    }
    return 0;
}

// "likes=1,artist=1,redraws=3", or "now,session=1,redraws=3" for the DJ of before the session's score with that
static Way wayOf(NSString *said) {
    Way way = {0};
    SGDJCounts = (SGDJParts){0};
    if ([said hasPrefix:@"now"]) SGDJCounts = (SGDJParts){.numbers = 1, .artist = 1, .likes = 1, .unsure = 1};
    for (NSString *part in [said componentsSeparatedByString:@","]) {
        NSArray<NSString *> *is = [part componentsSeparatedByString:@"="];
        double to = is.lastObject.doubleValue;
        if ([is[0] isEqual:@"numbers"]) SGDJCounts.numbers = to;
        if ([is[0] isEqual:@"artist"]) SGDJCounts.artist = to;
        if ([is[0] isEqual:@"likes"]) SGDJCounts.likes = to;
        if ([is[0] isEqual:@"unsure"]) SGDJCounts.unsure = to;
        if ([is[0] isEqual:@"late"]) way.late = to > 0;
        if ([is[0] isEqual:@"redraws"]) way.redraws = (int)to;
        if ([is[0] isEqual:@"knows"]) way.knows = to;
        if ([is[0] isEqual:@"session"]) SGDJCounts.session = to;
    }
    return way;
}

// Each way of picking against that of 1.0.0-beta.30, or against BASE, for listeners of four sorts. Differences, of the same listeners.
int DJWays(int count, int plays, NSArray<NSString *> *ways) {
    long first = getenv("FIRST") ? atol(getenv("FIRST")) : 20000;   // other listeners, to confirm what was chosen on these
    makeWorld();
    static const struct { const char *name; double all; int moves, sets; BOOL leaves, cares; } kSorts[] = {
        {"steady", 0, 0, 6}, {"moods of 14", 0, 14, 6}, {"moods of 3", 0, 3, 6}, {"cares", 0, 0, 6, .cares = YES}, {"one mood each", 0, 1000, 6}, {"moods of 40", 0, 40, 16}, {"jumps about", 0, -8, 6}, {"skips a lot", -1.4, 0, 6}, {"leaves the room", 0, 1000, 6, .leaves = YES},
        {"skips, with moods", -1.4, 1000, 6}};
    NSArray<NSString *> *cares_ = @[@"tempo", @"era", @"language", @"popularity"];
    printf("%-34s %-17s %15s %14s %14s %14s %14s %10s\n", "way", "listeners", "skips in 100", "likes in 1000", "new artists %", "artists", "genres", "repeats %");
    double (*before)[6] = malloc((size_t)count * sizeof *before);   // of each listener, the way to compare with
    for (NSUInteger sort = 0; sort < sizeof kSorts / sizeof *kSorts; sort++) {
        if (getenv("SORT") && ![[@(getenv("SORT")) componentsSeparatedByString:@","] containsObject:@(sort).stringValue]) continue;
        for (NSUInteger at = 0; at <= ways.count; at++) {
            NSString *said = at ? ways[at - 1] : getenv("BASE") ? @(getenv("BASE")) : @"";
            Way way = wayOf(said);
            Mean by[6] = {{0}}, base[6] = {{0}};
            for (int i = 0; i < count; i++) @autoreleasepool {
                Listener *who = calloc(1, sizeof *who);
                srand48(first + i);
                meet(who);
                who->all += kSorts[sort].all;
                who->moves = kSorts[sort].moves;
                who->sets = kSorts[sort].sets;
                who->leaves = kSorts[sort].leaves;
                Result one = live(who, kSorts[sort].cares ? cares_[(NSUInteger)i % 4] : nil, way, plays, first + 10000 + i, nil);
                double picks = one.picks, is[6] = {100 - 100 * one.ended / picks, 1000 * one.liked / picks, 100 * one.fresh / picks, one.artists, one.genres, 100 * one.again / picks};
                if (!at) memcpy(before[i], is, sizeof is);
                for (int k = 0; k < 6; k++) { put(&by[k], is[k] - before[i][k]); put(&base[k], before[i][k]); }
                free(who);
            }
            if (!at) continue;
            printf("%-34s %-17s", said.UTF8String, kSorts[sort].name);
            for (int k = 0; k < 6; k++) printf(" %6.2f%+.2f(%.2f)", of(base[k]), of(by[k]), errorOf(by[k]));
            printf("\n");
            fflush(stdout);
        }
    }
    free(before);
    return 0;
}

// What the listener's own songs, played without the DJ between its sessions, say about the DJ's. `times` is how often each counts, with the half of the weight that SGDJTaste gives them.
int DJOwnPlays(int count, int plays) {
    makeWorld();
    printf("%d made-up listeners, %d songs of the DJ's each and as many of their own. The DJ's log loss for each of its songs:\n", count, plays);
    Mean own[2][3] = {{{0}}};
    for (int album = 0; album < 2; album++) for (int i = 0; i < count; i++) @autoreleasepool {
        Listener *who = calloc(1, sizeof *who);
        srand48(3000 + i);
        meet(who);
        NSMutableArray<SGDJNote *> *notes = [NSMutableArray array], *all = [NSMutableArray array];
        live(who, nil, (Way){0}, plays, 9000 + i, notes);
        // Their library: what they like best of what they came across.
        NSMutableArray<NSNumber *> *library = [NSMutableArray array];
        while (library.count < 300) {
            int song = (int)(kAll * drand48());
            if (drand48() < pow(chanceOf(who, nil, song, -1, SGDJKindFamiliar, 9), 4)) [library addObject:@(song)];
        }
        for (NSUInteger at = 0; at < notes.count; at++) {
            [all addObject:notes[at]];
            if (at % 21 != 20) continue;
            double now = notes[at].at + 3600;
            int first = library[(NSUInteger)(300 * drand48())].intValue;
            for (int n = 0; n < 21; n++) {
                // Half of the time an album plays to nobody, which the DJ is not told.
                BOOL empty = album && (at / 21) % 2;
                int song = empty ? artistOf(first) * kSongs + n % kSongs : library[(NSUInteger)(300 * drand48())].intValue;
                double chance = chanceOf(who, nil, song, -1, SGDJKindFamiliar, 9);
                BOOL ended = empty || drand48() < chance / (chance + (1 - chance) * exp(-0.8));
                SGDJNote *note = noteFor(song, now += 200, ended, 200);
                note.what = SGDJNoteOwn;
                note.kind = -1;
                note.alone = empty ? n : n % 3;
                note.traits = nil;   // it has them from its facts
                [all addObject:note];
            }
        }
        for (int times = 0; times < 3; times++) {
            NSMutableArray<SGDJNote *> *told = [NSMutableArray array];
            for (SGDJNote *note in all) for (int n = 0; n < (note.what == SGDJNoteOwn ? times : 1); n++) [told addObject:note];
            Score score = {0};
            replay(told, @[], &score);
            put(&own[album][times], score.loss / score.count);
        }
        free(who);
    }
    for (int album = 0; album < 2; album++) printf("  %s: %.4f without their own songs, %.4f with them as they count now, %.4f with twice that\n", album ? "half of their own plays are albums that nobody hears" : "they hear all that they play                       ", of(own[album][0]), of(own[album][1]), of(own[album][2]));
    return 0;
}

typedef struct { double said, ends, empties, away; int picks; } Room;
static NSString *const kEmpty = @"sound:empty";

// A listener's sets, two sessions a day. In every second session one who `leaves` goes out for 2 to 5 hours, and the DJ plays on to its last song. Back again they pause or skip like at any other time. What is
// known of them is measured while they are there.
static Room dwell(const Listener *who, int plays, BOOL leaves, long seed) {
    enum { kSession = 28, kSet = 7 };
    srand48(seed);
    int genres[kSources][2], untouched = 0;
    NSArray<SGDJSource *> *sources = sourcesOf(genres);
    SGDJTaste *taste = [[SGDJTaste alloc] initWithTold:nil forgot:nil];
    taste.tries = ^(SGDJNote *note) { return [note.output isEqual:kEmpty] ? @{kEmpty: @0} : @{}; };   // counts what was learned of an empty room, and changes nothing
    Room room = {0};
    double now = kNow - plays / 56.0 * kDay, back = 0;
    NSString *last;
    __block SGDJSource *source;
    NSMutableArray<NSNumber *> *left = [NSMutableArray array];
    for (NSUInteger set = 0, song = 0, session = 0; room.picks < plays;) @autoreleasepool {
        if (song == kSession) {
            song = untouched = 0;
            session++;
            now += kDay / 2 - 70 * 60;
        }
        if (!left.count) {
            source = SGDJNextSource(sources, set++, last, [taste weightsAt:now], ^{ return drand48(); });
            last = source.uri;
            NSMutableDictionary<NSString *, NSNumber *> *found = [NSMutableDictionary dictionary];
            while (found.count < 2 * kSet) {
                int one = songFrom((int)[sources indexOfObject:source], source.kind, genres, who);
                found[sWorld[one].song] = @(one);
            }
            for (NSString *one in SGDJLeaned([found.allKeys sortedArrayUsingSelector:@selector(compare:)], NO, kSet, ^double(NSString *address) {
                return [taste leanTo:[sWorld[found[address].intValue] traits] late:NO at:now];
            }, ^{ return drand48(); })) [left addObject:found[one]];
        }
        int one = left[0].intValue;
        [left removeObjectAtIndex:0];
        if (leaves && session % 2 && song == kSession / 2 && !back) back = now + 3600 * (2 + 3 * drand48());
        BOOL empty = now < back;
        double chance = chanceOf(who, nil, one, -1, source.kind, (int)[sources indexOfObject:source]);
        BOOL ends = empty || drand48() < chance;
        double lasts = ends ? sWorld[one].length : 60;
        now += lasts;
        SGDJNote *note = noteFor(one, now, ends, lasts);
        note.what = SGDJNotePlayed;
        note.traits = note.facts.traits;
        note.kind = source.kind;
        note.source = note.sourceName = source.uri;
        if (empty && now >= back && drand48() < 0.5) untouched = 0;   // they come back during this one, and pause
        note.alone = untouched;
        untouched = ends ? untouched + 1 : 0;
        if (empty) {
            note.output = kEmpty;
            room.away++;
        } else {
            back = 0;
            song++;
            room.picks++;
            room.ends += chance;
            room.said += [taste chanceOf:note];
        }
        [taste take:note];
    }
    room.empties = [[[taste valueForKey:@"_scores"][kEmpty] valueForKey:@"songs"] doubleValue];
    return room;
}

int DJRooms(int count, int plays) {
    makeWorld();
    printf("%d made-up listeners of each sort, %d songs that each was there for. The chance the DJ gives a song on average, how many they really hear to the end, and what it learned from an empty room:\n", count, plays);
    static const struct { const char *name; double all; } kSorts[] = {{"ordinary", 0.6}, {"skips rarely", 2}, {"skips a lot", -0.8}};
    for (int sort = 0; sort < 3; sort++) for (int leaves = 0; leaves < 2; leaves++) {
        Mean said = {0}, ends = {0}, empties = {0}, away = {0}, off = {0};
        for (int i = 0; i < count; i++) @autoreleasepool {
            Listener *who = calloc(1, sizeof *who);
            srand48(40000 + i);
            meet(who);
            who->all = kSorts[sort].all;
            Room room = dwell(who, plays, leaves, 50000 + i);
            put(&said, 100 * room.said / room.picks);
            put(&ends, 100 * room.ends / room.picks);
            put(&off, 100 * (room.said - room.ends) / room.picks);
            put(&empties, room.empties);
            put(&away, room.away);
            free(who);
        }
        printf("  %-12s %-17s said %.1f %%, heard %.1f %% (%.1f): %+.1f off (%.1f)", kSorts[sort].name, leaves ? "leaves the room" : "always there", of(said), of(ends), errorOf(ends), of(off), errorOf(off));
        if (leaves) printf(", learned from %.0f of %.0f songs that nobody heard", of(empties), of(away));
        printf("\n");
        fflush(stdout);
    }
    return 0;
}

void DJWriteListener(NSString *folder, NSString *feature, int plays) {
    makeWorld();
    Listener *who = calloc(1, sizeof *who);
    srand48(7);
    meet(who);
    NSMutableArray<SGDJNote *> *notes = [NSMutableArray array];
    live(who, feature, (Way){0}, plays, 77, notes);
    free(who);
    NSString *(^path)(NSString *) = ^(NSString *name) { return [folder stringByAppendingPathComponent:name]; };
    [[[notes valueForKey:@"line"] componentsJoinedByString:@""] writeToFile:path(@"DJ-made-up.tsv") atomically:YES encoding:NSUTF8StringEncoding error:nil];
    [[[sWorld valueForKey:@"line"] componentsJoinedByString:@""] writeToFile:path(@"DJ-made-up-songs.tsv") atomically:YES encoding:NSUTF8StringEncoding error:nil];
}
