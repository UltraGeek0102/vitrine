// What Vitrine DJ makes of its history (SGDJNotebook.h): a small model of the chance that the listener lets a song play to its end. It adds up
// scores for the listener, the kind of set, the playlist, the artist and what the song sounds like (SGDJOrder.h). Each has a doubt, so that a few songs move it little, and goes back to where it
// started with time. The design and its numbers come from a simulation (notes/dj-learning/design.md). What the listener says goes before all of it.
// Foundation only (harness/vitrine-dj). An object belongs to one queue at a time.
#import <Foundation/Foundation.h>
#import "SGDJNotebook.h"

enum { SGDJQuick = 15 };   // seconds: a song skipped sooner was skipped quickly
// How much a skip says against the song, by where it was: 0.3 when it was quick, which means "not now", 1 until half the song, and 0.1 after it.
double SGDJSkipSays(double heard, double length);
// How a song of `length` that was left at `heard` ended, when it ended by itself or the listener went on to the next one.
SGDJEnd SGDJEndAt(double heard, double length);
// Whether the listener let the song play to its end. Not when they moved to its last seconds, nor while Spotify allowed no skip: then its end says nothing.
BOOL SGDJHeardOut(SGDJNote *note);
// Whether the quick skips at these times, oldest first, are a search for something else: the last 3 within 20 s, or the last 5 within 30 s.
BOOL SGDJSearches(NSArray<NSNumber *> *skips);

// What a score is about: an artist or a playlist by its address, or a kind of set by this.
NSString *SGDJKindSubject(SGDJKind kind);
BOOL SGDJIsTrait(NSString *subject);   // or a trait of a song by its name with SGDJTraitPrefix

// What the listener said of a subject.
typedef NS_ENUM(NSInteger, SGDJWord) {
    SGDJWordNone,
    SGDJWordMore,
    SGDJWordLess,
    SGDJWordWrong,   // what the DJ thinks is wrong: it goes by nothing here
};
// `told`, a dictionary by subject of {word, name, at}, with one more. SGDJWordNone takes back what was said.
NSDictionary<NSString *, NSDictionary *> *SGDJToldAlso(NSDictionary<NSString *, NSDictionary *> *told, NSString *subject, NSString *name, SGDJWord word, double now);

// Something the DJ thinks, for its page.
@interface SGDJThought : NSObject
@property (nonatomic, copy) NSString *subject, *name;     // the name is nil for a kind and a trait
@property (nonatomic) SGDJKind kind;                      // -1 for all others
@property (nonatomic) BOOL likes;
@property (nonatomic) NSUInteger songs, skipped, saved;   // what it rests on: songs played and those of them skipped, and likes and playlist adds
@end

// How much each part counts in what a song is worth, beside its sound: the numbers of SGDJSong.h, how often the artist's songs are finished, whether the listener really likes the artist, what the DJ is unsure about, and how the songs of this session went.
// The harness sets others to compare them (replay.m); with 0 for all it picks like the DJ of 1.0.0-beta.30.
typedef struct { double numbers, artist, likes, unsure, session; } SGDJParts;
extern SGDJParts SGDJCounts;
// A song that `source` could bring, for what the DJ thinks of it.
SGDJNote *SGDJCandidate(NSString *song, SGDJSong *facts, SGDJSource *source, double at);

enum { SGDJThoughtsMost = 30, SGDJTraitsMost = 6 };
@interface SGDJTaste : NSObject
// `forgot` has, by subject, the time until which nothing counts.
- (instancetype)initWithTold:(NSDictionary<NSString *, NSDictionary *> *)told forgot:(NSDictionary<NSString *, NSNumber *> *)forgot;
@property (nonatomic, strong) NSTimeZone *zone;   // which hours are late, the phone's own unless set
- (void)take:(SGDJNote *)note;   // in the order of their times
- (double)scoreFor:(NSString *)subject at:(double)now;
- (double)chanceOf:(SGDJNote *)note;   // that a song the DJ picked plays to its end: of songs that get 0.7, 7 in 10 do. Changes nothing
// Only the harness sets this, to try a feature on a history before the DJ goes by it (harness/vitrine-dj/replay.m): more traits of a song, each with how strongly it has it.
@property (nonatomic, copy) NSDictionary<NSString *, NSNumber *> *(^tries)(SGDJNote *note);
@property (nonatomic, copy) NSDictionary<NSString *, NSDictionary *> *told;
- (void)forget:(NSString *)subject at:(double)now;
// What SGDJNextSource takes: by a playlist's address how much likelier it is, and by a kind's subject the chance that the kind keeps its turn.
- (NSDictionary<NSString *, NSNumber *> *)weightsAt:(double)now;
// Whether songs by the artist stay out of a set: always when the listener said so, and 3 times in 4 when most of them were skipped.
- (BOOL)leavesOut:(NSString *)artist at:(double)now random:(double (^)(void))random;
- (double)letsIn:(NSString *)artist at:(double)now;   // how likely it is that they do not: 0, 0.25 or 1
- (BOOL)neverPlays:(NSString *)artist;   // the listener said so
@property (nonatomic, readonly) BOOL neverPlaysAny;
- (BOOL)leavesOutAnyAt:(double)now;
// How much likelier a song with these traits is, as a power of two: 0 for one of which nothing is known. With `late` and at a late hour (SGDJMoment.h)
// a calm song is a little likelier and a lively one less, until the listener's late plays say something else.
- (double)leanTo:(NSArray<NSString *> *)traits late:(BOOL)late at:(double)now;
// The same for a song with its numbers, and with how songs that sound like it went in this session: the last 20 that the DJ picked, those of just now the most. That is kept in memory only, is over after
// an hour without a song that counts, and changes no score. A source is as much likelier as its songs are by this.
- (double)leanToSong:(SGDJNote *)note late:(BOOL)late;
// And what the DJ picks a source's songs by. It is not the chance that a song plays to its end (chanceOf:), or the DJ would play the same safe songs for ever: it adds how often the artist's songs are finished, whether the listener likes the
// artist's songs (a like, a playlist, playing one again or by themselves later) for a song that the DJ did not play yet, and a little for artists and sounds that few songs told it about.
// In a simulation (harness/vitrine-dj/replay.m), likes that counted for genres, for songs that had played or for whole sources too brought fewer skips, but also fewer genres and more songs again.
- (double)worthOf:(SGDJNote *)note late:(BOOL)late;
- (BOOL)leansAt:(double)now;   // whether it is for any, but for the hour
// How much likelier the artist's radio is, 1 for one of whom nothing is known.
- (double)drawTo:(NSString *)artist at:(double)now;
@property (nonatomic, readonly) NSSet<NSString *> *hidden;   // the songs that the listener hid or refused
@property (nonatomic, readonly) NSArray<SGDJNote *> *hiddenNotes;   // what was written down of them, the newest first
- (BOOL)hasPlayed:(NSString *)song;                          // the DJ has
// Good finds: songs that the DJ brought as new ones and that played to their end. Each comes back twice at most, the first time after 5 days and
// then after 14 more, but none that was not heard for 60 days. A skip ends it, and so does whatever shows that the listener knows the song by now: they liked, queued or played
// it, asked for it, or added it to a playlist.
@property (nonatomic, readonly) NSSet<NSString *> *finds;
- (NSArray<NSString *> *)findsDueAt:(double)now;             // those that came back once first, then the newest
- (NSArray<SGDJThought *> *)thoughtsAt:(double)now;          // the clearest first
@end
