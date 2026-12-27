// See replay.m.
#import <Foundation/Foundation.h>
int DJReplay(NSString *history, NSString *songs);   // a history file, and its file of songs
int DJListeners(int count, int plays, NSArray<NSString *> *features, double scale);              // made-up listeners, who do and do not care about each feature
int DJWays(int count, int plays, NSArray<NSString *> *ways);
int DJOwnPlays(int count, int plays);                // whether the songs they play without the DJ help it
int DJRooms(int count, int plays);                   // who leave the room while the DJ plays on
void DJWriteListener(NSString *folder, NSString *cares, int plays);
