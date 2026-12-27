#import "SGDJDraw.h"
#import "SGDJOrder.h"

@implementation SGDJDraw {
    NSMutableDictionary<NSString *, NSNumber *> *_worth;   // worked out once for each song
    NSString *_opener, *_openerOdds;                       // of -again:odds:without:at:random:
    double _chance;                                        // the source's of when it was set
    NSUInteger _rivals, _pool;
}

- (void)setSource:(SGDJSource *)source {
    _source = source;
    _chance = source.chance;
    _rivals = source.rivals;
    _pool = source.pool;
}

- (BOOL)stays {
    NSString *first = _opener ?: _first;
    return first && [_kept.firstObject isEqualToString:first];
}

- (double)worth:(NSString *)song {
    if (!_weighs) return 0;
    if (!_worth) _worth = [NSMutableDictionary dictionary];
    NSNumber *known = _worth[song];
    if (!known) known = _worth[song] = @([_taste worthOf:SGDJCandidate(song, _facts[song], _source, _at) late:_late]);
    return known.doubleValue;
}

- (NSArray<NSString *> *)take:(NSUInteger)most random:(double (^)(void))random {
    return _weighs ? SGDJLeaned(_kept, self.stays, most, ^(NSString *song) { return [self worth:song]; }, random) : _kept;
}

- (NSArray<NSString *> *)again:(NSArray<NSString *> *)set odds:(NSString *)odds without:(NSSet<NSString *> *)out at:(double)now random:(double (^)(void))random {
    _opener = set[0];
    _openerOdds = odds;
    _kept = [@[_opener] arrayByAddingObjectsFromArray:[_kept filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"SELF != %@ AND NOT SELF IN %@", _opener, out]]];
    _at = now;
    _worth = nil;
    NSMutableDictionary<NSString *, NSNumber *> *lengths = [NSMutableDictionary dictionary];
    for (NSString *song in _kept) if (_facts[song].length) lengths[song] = @(_facts[song].length);
    return SGDJInOrder(SGDJSetOf([self take:SGDJSetMost random:random], lengths, NO, random), _facts, YES);
}

- (BOOL)knows:(NSString *)song { return _facts[song].artists.count > 0; }

- (NSDictionary<NSString *, NSString *> *)oddsOf:(NSArray<NSString *> *)set {
    NSArray<NSNumber *> *drawn = _byChance ? SGDJDrawn(_kept, self.stays, set.count, ^(NSString *song) { return [self worth:song]; }) : nil;
    double looked = _pool ? MIN(1, (_songs.count - (_first != nil)) / (double)_pool) : 0;
    NSMutableDictionary<NSString *, NSString *> *all = [NSMutableDictionary dictionary];
    for (NSString *song in set) {
        if ([song isEqualToString:_opener]) {
            all[song] = _openerOdds;
            continue;
        }
        BOOL opens = self.stays && [song isEqualToString:_first];
        double lets = (_lets[song] ?: @1).doubleValue;
        SGDJOdds *odds = [SGDJOdds new];
        if (_byChance && !(opens && _find)) {
            odds.ofSource = _chance;
            odds.sources = (NSInteger)_rivals;
            odds.ofSong = opens ? lets : looked * lets * drawn[[_kept indexOfObject:song]].doubleValue;
            odds.songs = (NSInteger)_pool;
        }
        odds.ends = [_taste chanceOf:SGDJCandidate(song, _facts[song], _source, _at)];
        odds.worth = [self worth:song];
        odds.rules = SGDJRules;
        odds.known = [self knows:song];
        all[song] = odds.text;
    }
    return all;
}

- (SGDJNote *)noteOf:(NSArray<NSString *> *)set {
    if (!_byChance) return nil;
    NSMutableArray<NSString *> *songs = [NSMutableArray array];
    for (NSString *song in _songs) {
        NSString *how = [song isEqualToString:_opener] ? @"*" : [set containsObject:song] ? @"+" : [_kept containsObject:song] ? @"." : _lets[song] ? @"?" : @"!";
        [songs addObject:[NSString stringWithFormat:@"%@%@%@", [song componentsSeparatedByString:@":"].lastObject, how, [self knows:song] ? [NSString stringWithFormat:@"%.0f", 100 * [self worth:song]] : @""]];
    }
    SGDJNote *note = [SGDJNote new];
    note.what = SGDJNoteChoice;
    note.at = _at;
    note.song = SGDJNoSong;
    note.source = _source.uri;
    note.kind = _source.kind;
    note.context = [NSString stringWithFormat:@"%d:%.3g:%lu:%lu;%@", SGDJRules, _chance, (unsigned long)_rivals, (unsigned long)_pool, [songs componentsJoinedByString:@","]];
    return note;
}
@end
