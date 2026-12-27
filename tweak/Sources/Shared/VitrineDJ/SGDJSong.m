#import "SGDJSong.h"
#import "Shared/SpotifyMetadata/SGExtendedMetadata.h"

static NSString *const kArtist = @"spotify:artist:", *const kAlbum = @"spotify:album:";

static int64_t signedOf(SGPBField *field) { return (int64_t)(field.varint >> 1) ^ -(int64_t)(field.varint & 1); }
static NSString *clean(NSString *text, NSString *marks) {
    return [[(text ?: @"") componentsSeparatedByCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:marks]] componentsJoinedByString:@" "];
}
static NSString *bare(NSString *address, NSString *prefix) { return [address hasPrefix:prefix] ? [address substringFromIndex:prefix.length] : @""; }

double SGDJBeatsAt(NSInteger point) { return 64 * exp2(point / 6.0); }

@interface SGDJSong ()
@property (atomic, copy) NSDictionary<NSString *, NSNumber *> *said;   // its numbers, worked out once, as its traits are
@property (nonatomic, copy) NSString *more;   // fields of a newer version, kept as they are
@end
@implementation SGDJSong
- (instancetype)init {
    if ((self = [super init])) _pitch = _popularity = _sung = -1;
    return self;
}

// The kinds of a word, packed or one by one.
static NSString *kindsOf(NSArray<SGPBField *> *word) {
    NSMutableArray<NSString *> *kinds = [NSMutableArray array];
    for (SGPBField *field in word) {
        if (field.number != 3) continue;
        if (field.wire == 0) [kinds addObject:[NSString stringWithFormat:@"%llu", field.varint]];
        const uint8_t *bytes = field.payload.bytes;
        for (NSUInteger i = 0; field.wire == 2 && i < field.payload.length; i++) [kinds addObject:[NSString stringWithFormat:@"%d", bytes[i]]];   // all are under 128
    }
    return [kinds componentsJoinedByString:@"/"];
}

- (void)read:(NSArray<SGPBField *> *)message kind:(uint64_t)kind {
    self.said = nil;
    if (kind == SGMetadataTrack) {
        [self readTrack:message];
        return;
    }
    [super read:message kind:kind];
    if (kind == SGDJMetadataTempo) {
        NSArray<SGPBField *> *key = SGPBParse(SGPBFirst(message, 2).payload);
        NSArray<NSString *> *names = @[@"C", @"C#", @"D", @"D#", @"E", @"F", @"F#", @"G", @"G#", @"A", @"A#", @"B"];
        NSUInteger pitch = [names indexOfObject:SGPBText(SGPBFirst(key, 1)) ?: @""];
        _pitch = pitch == NSNotFound ? -1 : (NSInteger)pitch;
        _mode = (NSInteger)SGPBFirst(key, 2).varint;
        return;
    }
    NSMutableDictionary<NSString *, NSString *> *kinds = [NSMutableDictionary dictionary];
    for (SGPBField *field in message) if (field.number == 1) {
        NSArray<SGPBField *> *word = SGPBParse(field.payload);
        NSString *text = SGPBText(SGPBFirst(word, 1));
        if (text) kinds[text] = kindsOf(word);
    }
    NSMutableArray<NSString *> *list = [NSMutableArray array];
    for (NSString *word in [self.words keysSortedByValueUsingComparator:^NSComparisonResult(NSNumber *a, NSNumber *b) { return [b compare:a]; }])
        [list addObject:[NSString stringWithFormat:@"%@:%.0f:%@", clean(word, @":;\t\n\r"), 100 * self.words[word].doubleValue, kinds[word] ?: @""]];
    _wordList = [list componentsJoinedByString:@";"];
}

// metadata.Track, as Spotify 9.2.10 answered on 2026-12-23 for 20 songs.
- (void)readTrack:(NSArray<SGPBField *> *)track {
    NSArray<SGPBField *> *album = SGPBParse(SGPBFirst(track, 3).payload), *date = SGPBParse(SGPBFirst(album, 6).payload);
    _album = SGMetadataURI(@"album", SGPBFirst(album, 1).payload);
    _albumType = (NSInteger)SGPBFirst(album, 4).varint;
    NSMutableArray<NSString *> *day = [NSMutableArray array], *artists = [NSMutableArray array];
    for (uint32_t part = 1; part <= 3 && signedOf(SGPBFirst(date, part)) > 0; part++) [day addObject:[NSString stringWithFormat:part == 1 ? @"%04lld" : @"%02lld", signedOf(SGPBFirst(date, part))]];
    _date = day.count ? [day componentsJoinedByString:@"-"] : nil;
    for (SGPBField *field in track) {
        if (field.number == 4) {
            NSString *artist = SGMetadataURI(@"artist", SGPBFirst(SGPBParse(field.payload), 1).payload);
            if (artist) [artists addObject:artist];
        }
        if (field.number == 10) {
            NSArray<SGPBField *> *identifier = SGPBParse(field.payload);
            if ([SGPBText(SGPBFirst(identifier, 1)) isEqualToString:@"isrc"]) _recording = SGPBText(SGPBFirst(identifier, 2));
        }
    }
    _artists = artists.count ? artists : nil;
    _length = MAX(0, signedOf(SGPBFirst(track, 7))) / 1000.0;
    SGPBField *popularity = SGPBFirst(track, 8);
    _popularity = popularity ? (NSInteger)signedOf(popularity) : -1;
    _strong = SGPBFirst(track, 9).varint != 0;
    _lyrics = SGPBFirst(track, 18).varint != 0;
    _language = SGPBText(SGPBFirst(track, 22));
    _version = SGPBText(SGPBFirst(track, 28));
}

// The year it was made in: a new edition has a late date, but its recording kept the number it was given, with two digits of the year.
- (double)year {
    double year = [_date componentsSeparatedByString:@"-"][0].doubleValue;
    if (_recording.length != 12) return year;
    double given = [_recording substringWithRange:NSMakeRange(5, 2)].doubleValue;
    given += given > 40 ? 1900 : 2000;   // the numbers began in 1986, and old recordings got one of that time or of their own year
    return year ? MIN(year, given) : given;
}

- (NSDictionary<NSString *, NSNumber *> *)numbers {
    NSDictionary<NSString *, NSNumber *> *said = self.said;
    if (said) return said;
    NSMutableDictionary<NSString *, NSNumber *> *all = [NSMutableDictionary dictionary];
    void (^add)(NSString *, NSString *, double) = ^(NSString *what, NSString *point, double part) {
        if (part > 0) all[[NSString stringWithFormat:@"%@%@:%@", SGDJTraitPrefix, what, point]] = @(SGDJNumberCounts * part);
    };
    void (^between)(NSString *, double, NSString *(^)(NSInteger)) = ^(NSString *what, double at, NSString *(^name)(NSInteger)) {
        NSInteger low = (NSInteger)floor(at);
        add(what, name(low), 1 - (at - low));
        add(what, name(low + 1), at - low);
    };
    NSString *(^plain)(NSInteger) = ^(NSInteger point) { return [NSString stringWithFormat:@"%ld", (long)point]; };
    double octave = self.tempo > 0 ? log2(self.tempo / 64) : 0;
    if (self.tempo > 0) between(@"beats", 6 * (octave - floor(octave)), ^(NSInteger point) { return plain(point % 6); });
    if (self.year) between(@"year", (MAX(1950, self.year) - 1950) / 10, ^(NSInteger point) { return plain(1950 + 10 * point); });
    if (_language.length) add(@"language", _language, 1);
    if (_popularity >= 0) between(@"played", MIN(2, _popularity / 40.0), plain);
    self.said = all;
    return all;
}

// A new field goes at the end: a line of an older version has fewer.
- (NSString *)line {
    NSMutableArray<NSString *> *artists = [NSMutableArray array];
    for (NSString *artist in _artists) [artists addObject:bare(artist, kArtist)];
    NSString *(^known)(double, NSString *) = ^(double number, NSString *format) { return number > 0 ? [NSString stringWithFormat:format, number] : @""; };
    NSString *(^from0)(NSInteger) = ^(NSInteger number) { return number >= 0 ? [NSString stringWithFormat:@"%ld", (long)number] : @""; };
    NSString *(^text)(NSString *) = ^(NSString *said) { return clean(said, @"\t\n\r"); };
    return [[@[text(_song), [NSString stringWithFormat:@"%.0f", _at], known(self.tempo, @"%.2f"), from0(_pitch), known(_mode, @"%.0f"), from0(self.key), text(_wordList), [artists componentsJoinedByString:@","],
               bare(_album, kAlbum), known(_albumType, @"%.0f"), text(_date), known(_length, @"%.1f"), from0(_popularity), _strong ? @"1" : @"", _lyrics ? @"1" : @"", text(_language), text(_version), text(_recording), from0(_sung)]
             componentsJoinedByString:@"\t"] stringByAppendingFormat:@"%@\n", _more ?: @""];
}

+ (instancetype)songOf:(NSString *)line {
    NSArray<NSString *> *parts = [line componentsSeparatedByString:@"\t"];
    if (parts.count < 19 || ![parts[0] hasPrefix:@"spotify:"]) return nil;
    NSString *(^text)(NSUInteger) = ^NSString *(NSUInteger i) { return parts[i].length ? parts[i] : nil; };
    NSInteger (^from0)(NSUInteger) = ^NSInteger(NSUInteger i) { return parts[i].length ? parts[i].integerValue : -1; };
    SGDJSong *song = [self new];
    song.song = parts[0];
    song.at = parts[1].doubleValue;
    song.tempo = parts[2].doubleValue;
    song.pitch = from0(3);
    song.mode = parts[4].integerValue;
    song.key = from0(5);
    song.wordList = text(6);
    NSMutableDictionary<NSString *, NSNumber *> *words = [NSMutableDictionary dictionary];
    for (NSString *one in [text(6) componentsSeparatedByString:@";"]) {
        NSArray<NSString *> *word = [one componentsSeparatedByString:@":"];
        if (word.count == 3) words[word[0]] = @(word[1].doubleValue / 100);
    }
    song.words = words;
    NSMutableArray<NSString *> *artists = [NSMutableArray array];
    for (NSString *artist in [text(7) componentsSeparatedByString:@","]) [artists addObject:[kArtist stringByAppendingString:artist]];
    song.artists = artists.count ? artists : nil;
    song.album = text(8) ? [kAlbum stringByAppendingString:text(8)] : nil;
    song.albumType = parts[9].integerValue;
    song.date = text(10);
    song.length = parts[11].doubleValue;
    song.popularity = from0(12);
    song.strong = parts[13].boolValue;
    song.lyrics = parts[14].boolValue;
    song.language = text(15);
    song.version = text(16);
    song.recording = text(17);
    song.sung = from0(18);
    if (parts.count > 19) song.more = [@"\t" stringByAppendingString:[[parts subarrayWithRange:NSMakeRange(19, parts.count - 19)] componentsJoinedByString:@"\t"]];
    return song;
}
@end
