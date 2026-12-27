// What Spotify says of one song, as raw as it comes: for what Vitrine DJ learns now, and for a better model of its history later. It comes in one request
// for many songs (SGMetadataTrack, SGDJMetadataTempo and SGDJMetadataWords), and is kept in a file of its own (SGDJSongbook in SGDJNotebook.h).
// Spotify gives no number for energy or danceability. Foundation only (harness/vitrine-dj).
#import "SGDJOrder.h"

static const double SGDJNumberCounts = 0.4;
@interface SGDJSong : SGDJSound
@property (nonatomic, copy) NSString *song;             // its address
@property (nonatomic) double at;                        // Unix seconds, when Spotify said it
@property (nonatomic) NSInteger pitch, mode;            // the key: 0 for C to 11 for B, and 1 minor, 2 major. -1 and 0 when they are not known
@property (nonatomic, copy) NSString *wordList;         // "club:76:1/3;calm:61:2": each word, its weight in hundredths and Spotify's numbers for what it is: 1 genre, 2 mood, 3 activity, 4 instrument, 6 era, 11 language
@property (nonatomic, copy) NSArray<NSString *> *artists;   // addresses, the main one first
@property (nonatomic, copy) NSString *album, *date;     // its address, and when it came out: "2001-03-12", "1998". A collection's or a new edition's own date, so an old song can have a late one
@property (nonatomic) NSInteger albumType;              // 1 album, 2 single, 3 compilation, 4 EP
@property (nonatomic) double length;                    // seconds
@property (nonatomic) NSInteger popularity;             // 0 to 100 on that day, -1 when it is not known
@property (nonatomic) BOOL strong, lyrics;              // marked explicit; and it has lyrics
@property (nonatomic, copy) NSString *language, *version, *recording;   // "en", and "zxx" for no words; "Remastered 2011"; its ISRC, one for all albums it is on, with the year it was given in the 6th and 7th place
@property (nonatomic) NSInteger sung;                   // in a hundred, how much of it is sung. -1 when it was not asked for (SGDJSinging.h)
@property (nonatomic, readonly) NSString *line;         // with its newline
// What its numbers say, for the scores: a tempo, years, a language and how many people play it, by names with SGDJTraitPrefix, each with how much it counts (SGDJNumberCounts at most). A number between two points
// counts for both. In a simulation the DJ found more songs that somebody with such a taste hears to the end (harness/vitrine-dj/replay.m).
//   beats:0 to 5   SGDJBeatsAt, each 2^(1/6) times the last. 80 and 160 are the same
//   year:1990      ten years apart, from 1950
//   language:es    zxx for a song without words
//   played:0 to 2  by few, some and many
@property (nonatomic, readonly) NSDictionary<NSString *, NSNumber *> *numbers;
+ (instancetype)songOf:(NSString *)line;                // nil for a line that is none
@end

double SGDJBeatsAt(NSInteger point);   // the beats a minute of a "beats" point, from 64 to under 128
