// What Vitrine DJ learns from. Each song that plays while the DJ is switched on is written down with how it ended, whoever chose it, and so are likes, hidden
// songs and songs added to a playlist. Whether a song came back, and whether the listener then played it by themselves, can be read from the order of
// a song's lines, and which song was before it from the times (`at` and `lasted`). SGDJTaste.h makes scores of them. What the songs are is in a second file, each once.
//
// Both files stay on the phone and out of its backups. They never hold the words of a request, a title but of hidden songs, a place, or who else listens, and the log never
// says what is in them. Foundation only (harness/vitrine-dj).
#import <Foundation/Foundation.h>
#import "SGDJSets.h"
#import "SGDJSong.h"

typedef NS_ENUM(unichar, SGDJNoteKind) {   // the letter in the file
    SGDJNotePlayed = 'p',     // the DJ's song ended or was left
    SGDJNoteQueued = 'q',     // the same of one that the listener queued while the DJ played
    SGDJNoteOwn = 'o',        // the same of one that the listener played, and the DJ had once
    SGDJNoteElse = 'e',       // and of any other that the listener played. Nothing is learned from it: in a simulation the guesses about the DJ's songs got worse (harness/vitrine-dj/replay.m)
    SGDJNoteAutoplay = 'r',   // and of one that Spotify's Autoplay played, from which nothing is learned but that a good find was heard again
    SGDJNoteLiked = 'l',
    SGDJNoteUnliked = 'u',
    SGDJNoteHidden = 'h',
    SGDJNoteUnhidden = 's',
    SGDJNoteAdded = 'a',      // to a playlist
    SGDJNoteRemoved = 'd',    // from one
    SGDJNoteChoice = 'c',     // what one set of the DJ's was chosen from (SGDJDraw.h), before the lines of its songs. It is of no song, so `song` is SGDJNoSong
};
static NSString *const SGDJNoSong = @"spotify:set";   // an address, as a line without one is none to older versions
typedef NS_ENUM(NSInteger, SGDJEnd) {   // the number in the file
    SGDJEndFinished = 0,
    SGDJEndSkipped = 1,
    SGDJEndSearched = 2,      // skipped while the DJ tried unlike songs
    SGDJEndOther = 3,         // left with Back, by other music, by the DJ button or as a blocked song: it says nothing of the song
};

static NSString *const SGDJStartItself = @"i", *const SGDJStartNext = @"n", *const SGDJStartBack = @"b", *const SGDJStartChosen = @"c";   // after the end of the one before, after a skip, with Back, and from another list
// Neither to the end nor skipped, so nothing is learned from it: with Back, by other music, as Spotify closed, on the way to another device, after a long pause, and by the X or a blocked artist.
static NSString *const SGDJCutBack = @"b", *const SGDJCutOther = @"o", *const SGDJCutClosed = @"c", *const SGDJCutDevice = @"d", *const SGDJCutPaused = @"p", *const SGDJCutRefused = @"x";
static NSString *const SGDJStateShuffle = @"s", *const SGDJStateRepeats = @"r", *const SGDJStateRepeatsOne = @"1", *const SGDJStateTimer = @"t",   // a sleep timer ran
    *const SGDJStateNoSkip = @"n",      // Spotify allowed no skip, so an end says less
    *const SGDJStateFront = @"f",       // Spotify was on the screen
    *const SGDJStateSpeed = @"v",       // at another speed than 1x, where moves in the song are not counted
    *const SGDJStateSpoken = @"w";      // the DJ said something before the song or over it

// Real history says only how the songs went that the DJ picked. To judge another way of picking by it, one has to know how likely each pick was.
@interface SGDJOdds : NSObject <NSCopying>
@property (nonatomic) double ofSource, ofSong;         // the chance that the set came from its source, and that the song came into the set from that. Close, not exact (SGDJSets.h). 0 when not known
@property (nonatomic) NSInteger sources, songs;        // how many there were to choose from
@property (nonatomic) double ends, worth;              // what the DJ thought then: the chance that the song plays to its end, and how much likelier it made the song when it drew it, as a power of two
@property (nonatomic) NSInteger rules;                 // SGDJRules' of then (SGDJDraw.h), 0 in lines from before they were counted
@property (nonatomic) BOOL known;                      // Spotify had said what the song is. Else the DJ thought without its artist and its sound
@property (nonatomic, readonly) NSString *text;        // of all of them, for the file and for the sets that are kept
+ (instancetype)oddsOf:(NSString *)text;
@end

@interface SGDJNote : NSObject
@property (nonatomic) SGDJNoteKind what;
@property (nonatomic) double at;                       // Unix seconds, when it ended
@property (nonatomic, copy) NSString *song, *artist;   // addresses
@property (nonatomic, copy) NSString *artistName;
@property (nonatomic, copy) NSString *source, *sourceName;   // of the DJ's songs: SGDJSource's
@property (nonatomic) SGDJKind kind;                   // its kind, -1 when that is not known
@property (nonatomic) NSInteger place;                 // in the set, from 0
@property (nonatomic) double heard, length;            // where the song was left, and its length, in seconds
@property (nonatomic) SGDJEnd end;
@property (nonatomic) NSInteger alone;                 // songs that ended by themselves since the listener last touched anything
@property (nonatomic) BOOL asked;                      // of a set that the listener asked for
@property (nonatomic, copy) NSString *output;          // AVAudioSession's port type: "CarAudio", "Speaker"
@property (nonatomic, copy) NSString *context;         // of a playlist's songs: its address. Of a choice: the songs
@property (nonatomic, copy) NSArray<NSString *> *traits;   // what it sounds like (SGDJOrder.h), nil when that was not known and in lines from before 2026-12-24
@property (nonatomic, copy) NSString *title;           // of a hidden song, for the page of what was learned; nil when that was not known and in older lines
// The rest is of songs that played, and in no line from before 2026-12-26.
@property (nonatomic) NSInteger zone;                  // minutes the clock is ahead of UTC
@property (nonatomic) double lasted;                   // seconds from its start to `at`, pauses included. The song before is the one whose line ends then
@property (nonatomic, copy) NSString *list;            // what it played from: "album", "playlist", "liked", "artist", "radio", "search", "dj", "other". Of a playlist the address is in `context`
@property (nonatomic, copy) NSString *start;           // how it came: SGDJStart's
@property (nonatomic, copy) NSString *states;          // as it ended, a letter each: SGDJState's
@property (nonatomic) double ahead, back;              // seconds that the listener moved ahead and back in it
@property (nonatomic) NSInteger again;                 // times it started over: by Back, or on repeat
@property (nonatomic, copy) SGDJOdds *odds;            // of the DJ's songs, nil when chance had no part or that is not known
@property (nonatomic, copy) NSString *cut;             // why it was cut off, when that was no skip: SGDJCut's. `end` is SGDJEndOther then
@property (nonatomic, strong) SGDJSong *facts;         // what Spotify says of the song, nil when that is not known. Not in the line: it is in SGDJSongbook
@property (nonatomic, readonly) NSString *line;        // with its newline
+ (instancetype)noteOf:(NSString *)line;               // nil for a line that is none
@end

enum { SGDJNotesMost = 20000, SGDJHiddenMost = 1000, SGDJOthersMost = 5000 };
@interface SGDJNotebook : NSObject
- (instancetype)initWithPath:(NSString *)path;
// Every note, oldest first, handed to `use` on a background queue. `done` runs on the main queue with what `use` answered. A file of more
// than SGDJNotesMost is cut to that, and to the newest SGDJHiddenMost of the lines before those that say which songs are hidden. The songs that played without the DJ go first,
// down to SGDJOthersMost of them: somebody who plays much by themselves would else push out the DJ's songs, of which most is learned.
- (void)read:(id (^)(NSArray<SGDJNote *> *notes))use then:(void (^)(id answer))done;
- (void)add:(SGDJNote *)note;   // after what was asked before
- (void)takeBack:(NSString *)song;   // that it was hidden, as if it had never been
- (void)erase;
+ (void)flush;                  // waits for all of it, of every notebook
@end

// The songs of the history, a line for each. One that is asked for again gets a new line, and the last one counts.
enum { SGDJSongsMost = 6000, SGDJSongStands = 30 * 86400 };   // seconds: Spotify lets its app keep such an answer offline for so long. An older one is asked for again when the song plays
@interface SGDJSongbook : NSObject
- (instancetype)initWithPath:(NSString *)path;
- (NSDictionary<NSString *, SGDJSong *> *)songs;   // by address. Only in the block that -[SGDJNotebook read:then:] runs. A file of more than SGDJSongsMost loses those written down first
- (void)add:(NSArray<SGDJSong *> *)songs;          // written at once
- (void)erase;
@end
