#import "SGDJNotebook.h"

static NSString *clean(NSString *text) {
    return [[(text ?: @"") componentsSeparatedByCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"\t\n\r"]] componentsJoinedByString:@" "];
}

@implementation SGDJOdds
- (id)copyWithZone:(NSZone *)zone { return self; }
- (NSString *)text {
    NSString *text = [NSString stringWithFormat:@"%.3g:%.3g:%ld:%ld:%.3f:%.2f", _ofSource, _ofSong, (long)_sources, (long)_songs, _ends, _worth];
    return _rules ? [text stringByAppendingFormat:@":%ld:%d", (long)_rules, _known] : text;   // an old line stays as it was
}
+ (instancetype)oddsOf:(NSString *)text {
    NSArray<NSString *> *parts = [text componentsSeparatedByString:@":"];
    if (parts.count < 4) return nil;
    SGDJOdds *odds = [self new];
    odds.ofSource = parts[0].doubleValue;
    odds.ofSong = parts[1].doubleValue;
    odds.sources = parts[2].integerValue;
    odds.songs = parts[3].integerValue;
    if (parts.count > 5) {
        odds.ends = parts[4].doubleValue;
        odds.worth = parts[5].doubleValue;
    }
    if (parts.count > 7) {
        odds.rules = parts[6].integerValue;
        odds.known = parts[7].boolValue;
    }
    return odds;
}
@end

@implementation SGDJNote {
    NSArray<NSString *> *_more;   // the fields of a newer version, which stay when the file is written anew
}
- (instancetype)init {
    if ((self = [super init])) _kind = -1;
    return self;
}
// A new field goes at the end: a line of an older version has fewer.
- (NSString *)line {
    NSString *(^some)(double) = ^(double number) { return round(number) ? [NSString stringWithFormat:@"%.0f", number] : @""; };
    NSString *line = [[@[[NSString stringWithFormat:@"%C", _what], [NSString stringWithFormat:@"%.0f", _at], clean(_song), clean(_artist), clean(_artistName), clean(_source), clean(_sourceName),
               @(_kind), @(_place), [NSString stringWithFormat:@"%.0f", _heard], [NSString stringWithFormat:@"%.0f", _length], @(_end), @(_alone), @(_asked), clean(_output), clean(_context), clean([_traits componentsJoinedByString:@","]), clean(_title),
               some(_zone), some(_lasted), clean(_list), clean(_start), clean(_states), some(_ahead), some(_back), some(_again), clean(_odds.text), clean(_cut)] arrayByAddingObjectsFromArray:_more ?: @[]]
             componentsJoinedByString:@"\t"];
    // A choice uses the first fields only.
    if (_what == SGDJNoteChoice) line = [line stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    return [line stringByAppendingString:@"\n"];
}
+ (instancetype)noteOf:(NSString *)line {
    NSArray<NSString *> *parts = [line componentsSeparatedByString:@"\t"];
    if (parts.count < 16 || parts[0].length != 1 || ![parts[2] hasPrefix:@"spotify:"]) return nil;
    NSString *(^text)(NSUInteger) = ^NSString *(NSUInteger i) { return parts[i].length ? parts[i] : nil; };
    SGDJNote *note = [self new];
    note.what = [parts[0] characterAtIndex:0];
    note.at = parts[1].doubleValue;
    note.song = parts[2];
    note.artist = text(3);
    note.artistName = text(4);
    note.source = text(5);
    note.sourceName = text(6);
    note.kind = parts[7].integerValue;
    note.place = parts[8].integerValue;
    note.heard = parts[9].doubleValue;
    note.length = parts[10].doubleValue;
    note.end = parts[11].integerValue;
    note.alone = parts[12].integerValue;
    note.asked = parts[13].boolValue;
    note.output = text(14);
    note.context = text(15);
    if (parts.count > 16) note.traits = [text(16) componentsSeparatedByString:@","];
    if (parts.count > 17) note.title = text(17);
    if (parts.count > 26) {
        note.zone = parts[18].integerValue;
        note.lasted = parts[19].doubleValue;
        note.list = text(20);
        note.start = text(21);
        note.states = text(22);
        note.ahead = parts[23].doubleValue;
        note.back = parts[24].doubleValue;
        note.again = parts[25].integerValue;
        note.odds = [SGDJOdds oddsOf:text(26)];
        if (parts.count > 27) note.cut = text(27);
        note->_more = parts.count > 28 ? [parts subarrayWithRange:NSMakeRange(28, parts.count - 28)] : nil;
    }
    return note;
}
@end

#pragma mark - Files of lines, on the queue

static void keepOutOfBackup(NSURL *file) { [file setResourceValue:@YES forKey:NSURLIsExcludedFromBackupKey error:nil]; }

static void eachLine(NSURL *file, void (^use)(NSString *line)) {
    // Line by line, so that a line with bytes that are no text does not take the others with it.
    NSData *data = [NSData dataWithContentsOfURL:file] ?: NSData.data;
    const char *bytes = data.bytes;
    for (NSUInteger from = 0; from < data.length;) {
        const char *end = memchr(bytes + from, '\n', data.length - from);
        NSUInteger length = (end ? (NSUInteger)(end - bytes) : data.length) - from;
        @autoreleasepool {
            NSString *line = [[NSString alloc] initWithBytes:bytes + from length:length encoding:NSUTF8StringEncoding];
            if (line) use(line);
        }
        from += length + 1;
    }
}

static void writeLines(NSURL *file, NSArray<NSString *> *lines) {
    [[lines componentsJoinedByString:@""] writeToURL:file atomically:YES encoding:NSUTF8StringEncoding error:nil];
    keepOutOfBackup(file);   // it is a new one
}

static void addLines(NSURL *url, NSString *lines) {
    BOOL there = [NSFileManager.defaultManager fileExistsAtPath:url.path];
    if (!there) [NSFileManager.defaultManager createDirectoryAtURL:url.URLByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:nil];
    FILE *file = fopen(url.fileSystemRepresentation, "a+");
    if (!file) return;
    // A line that was cut short must not take the next one with it.
    BOOL cut = !fseek(file, -1, SEEK_END) && fgetc(file) != '\n';
    fseek(file, 0, SEEK_END);
    if (cut) fputc('\n', file);
    fputs(lines.UTF8String, file);
    fclose(file);
    if (!there) keepOutOfBackup(url);
}

#pragma mark - The history

@implementation SGDJNotebook {
    NSURL *_file;
    dispatch_queue_t _queue;
}

// One for all: an account that is signed out and in again has a second notebook of the same file.
static dispatch_queue_t theQueue(void) {
    static dispatch_queue_t queue;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ queue = dispatch_queue_create("vitrine.dj.history", dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_UTILITY, 0)); });
    return queue;
}

- (instancetype)initWithPath:(NSString *)path {
    if ((self = [super init])) {
        _file = [NSURL fileURLWithPath:path];
        _queue = theQueue();
    }
    return self;
}

// On the queue, like -write:.
- (NSMutableArray<SGDJNote *> *)notes {
    NSMutableArray<SGDJNote *> *notes = [NSMutableArray array];
    eachLine(_file, ^(NSString *line) {
        SGDJNote *note = [SGDJNote noteOf:line];
        if (note) [notes addObject:note];
    });
    return notes;
}

- (void)write:(NSArray<SGDJNote *> *)notes { writeLines(_file, [notes valueForKey:@"line"]); }

static BOOL hides(SGDJNote *note) { return note.what == SGDJNoteHidden || note.what == SGDJNoteUnhidden; }
static BOOL isOther(SGDJNote *note) { return note.what == SGDJNoteOwn || note.what == SGDJNoteElse || note.what == SGDJNoteAutoplay; }

// Whether some of a long file went.
static BOOL cut(NSMutableArray<SGDJNote *> *notes) {
    if (notes.count <= SGDJNotesMost) return NO;
    NSUInteger before = notes.count;
    // A hidden song stays hidden, however long ago that was.
    NSIndexSet *(^old)(BOOL (^)(SGDJNote *)) = ^(BOOL (^is)(SGDJNote *)) {
        return [notes indexesOfObjectsAtIndexes:[NSIndexSet indexSetWithIndexesInRange:NSMakeRange(0, notes.count - SGDJNotesMost)] options:0 passingTest:^BOOL(SGDJNote *note, NSUInteger i, BOOL *stop) { return is(note); }];
    };
    NSIndexSet *others = [notes indexesOfObjectsPassingTest:^BOOL(SGDJNote *note, NSUInteger i, BOOL *stop) { return isOther(note); }];
    __block NSUInteger go = others.count > SGDJOthersMost ? MIN(notes.count - SGDJNotesMost, others.count - SGDJOthersMost) : 0;
    [notes removeObjectsAtIndexes:[others indexesPassingTest:^BOOL(NSUInteger i, BOOL *stop) { return go && go--; }]];
    if (notes.count > SGDJNotesMost) {
        NSUInteger hidden = old(^(SGDJNote *note) { return hides(note); }).count;
        __block NSUInteger spare = hidden > SGDJHiddenMost ? hidden - SGDJHiddenMost : 0;
        [notes removeObjectsAtIndexes:old(^BOOL(SGDJNote *note) { return !hides(note) || (spare && spare--); })];
    }
    return notes.count < before;
}

- (void)read:(id (^)(NSArray<SGDJNote *> *))use then:(void (^)(id))done {
    dispatch_async(_queue, ^{
        NSMutableArray<SGDJNote *> *notes = [self notes];
        if (cut(notes)) [self write:notes];
        id answer = use(notes);
        dispatch_async(dispatch_get_main_queue(), ^{ done(answer); });
    });
}

- (void)add:(SGDJNote *)note {
    NSString *line = note.line;
    dispatch_async(_queue, ^{ addLines(self->_file, line); });
}

- (void)takeBack:(NSString *)song {
    dispatch_async(_queue, ^{
        NSArray<SGDJNote *> *notes = [self notes];
        NSArray<SGDJNote *> *left = [notes filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(SGDJNote *note, NSDictionary *b) { return !hides(note) || ![note.song isEqualToString:song]; }]];
        if (left.count < notes.count) [self write:left];
    });
}

- (void)erase { dispatch_async(_queue, ^{ [NSFileManager.defaultManager removeItemAtURL:self->_file error:nil]; }); }
+ (void)flush { dispatch_sync(theQueue(), ^{}); }
@end

#pragma mark - The songs

@implementation SGDJSongbook {
    NSURL *_file;
}
- (instancetype)initWithPath:(NSString *)path {
    if ((self = [super init])) _file = [NSURL fileURLWithPath:path];
    return self;
}

- (NSDictionary<NSString *, SGDJSong *> *)songs {
    enum { kSpare = 500 };   // lines that others replaced
    NSMutableDictionary<NSString *, SGDJSong *> *songs = [NSMutableDictionary dictionary];
    NSMutableOrderedSet<NSString *> *order = [NSMutableOrderedSet orderedSet];
    __block NSUInteger lines = 0;
    eachLine(_file, ^(NSString *line) {
        SGDJSong *song = [SGDJSong songOf:line];
        if (!song) return;
        lines++;
        if (songs[song.song]) [order removeObject:song.song];
        [order addObject:song.song];
        songs[song.song] = song;
    });
    if (order.count <= SGDJSongsMost && lines <= order.count + kSpare) return songs;
    if (order.count > SGDJSongsMost) {
        NSArray<NSString *> *old = [order.array subarrayWithRange:NSMakeRange(0, order.count - SGDJSongsMost)];
        [songs removeObjectsForKeys:old];
        [order minusSet:[NSSet setWithArray:old]];
    }
    writeLines(_file, [[songs objectsForKeys:order.array notFoundMarker:SGDJSong.new] valueForKey:@"line"]);
    return songs;
}

- (void)add:(NSArray<SGDJSong *> *)songs {
    if (!songs.count) return;
    NSString *lines = [[songs valueForKey:@"line"] componentsJoinedByString:@""];
    dispatch_async(theQueue(), ^{ addLines(self->_file, lines); });
}

- (void)erase { dispatch_async(theQueue(), ^{ [NSFileManager.defaultManager removeItemAtURL:self->_file error:nil]; }); }
@end
