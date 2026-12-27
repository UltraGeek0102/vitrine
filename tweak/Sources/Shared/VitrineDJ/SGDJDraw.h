// Which songs of those that were looked at make a set: chance, bent by what each is worth to the listener. The same object writes down how likely that was, so what is saved is
// what the songs were drawn by. Foundation only (harness/vitrine-dj).
#import "SGDJTaste.h"

// The version of the rules by which songs are picked, saved with each pick. It goes up with every change to which songs can come or how likely each is.
// 1: by its sound and the hour. 2: by its tempo, years, language and popularity, and by what the listener does with the artist's songs too.
enum { SGDJRules = 2 };

@interface SGDJDraw : NSObject
@property (nonatomic, strong) SGDJSource *source;
@property (nonatomic, copy) NSArray<NSString *> *songs;   // those that were looked at
@property (nonatomic, copy) NSArray<NSString *> *kept;    // and those of them that the rules about artists let in
@property (nonatomic, copy) NSDictionary<NSString *, NSNumber *> *lets;   // the chance that the rules let a song in, for those of an artist who mostly stays out (-[SGDJTaste letsIn:at:]), in or not
@property (nonatomic, copy) NSDictionary<NSString *, SGDJSong *> *facts;
@property (nonatomic, copy) NSString *first;              // starts the set when it is in `kept`, not by chance
@property (nonatomic) BOOL find;                          // and that is a good find, which comes back by a rule of its own
@property (nonatomic) BOOL byChance;                      // NO for what the listener asked for and for an album: then nothing says how likely it was
@property (nonatomic) BOOL weighs, late;                  // by what they are worth, and with what the late hour adds. All are worth 0 when it does not weigh them
@property (nonatomic, strong) SGDJTaste *taste;
@property (nonatomic) double at;                          // Unix seconds
@property (nonatomic, readonly) BOOL stays;               // `first` starts the set
- (NSArray<NSString *> *)take:(NSUInteger)most random:(double (^)(void))random;
// SGDJOdds' text for each song of `set`, which are the first ones that -take:random: gave, in any order.
- (NSDictionary<NSString *, NSString *> *)oddsOf:(NSArray<NSString *> *)set;
// What the set was chosen from, nil when chance had no part. In its `context`: SGDJRules, the chance of the source, among how many sources, among how many songs of it, and then each song that was looked at without the
// "spotify:track:": '+' when the set has it, '.' when it was not drawn, '?' when its artist is mostly skipped and stayed out this time, and '!' when the listener does not want or has blocked its
// artist. After that comes what it was worth in hundredths, nothing when Spotify had not said what the song is.
//   1:0.125:9:50;4uLU6hMCjMI75M1A2tKUQC+35,7ouMYWpwJ422jRcDASZB7P.-120,3n3Ppam7vgaVa1iaRUc9Lp?-210
- (SGDJNote *)noteOf:(NSArray<NSString *> *)set;
@end
