// One log line per scene that connects: its role, its session and the class of its delegate. On 2026-12-26 Spotify's scene
// had SwiftUI's own delegate in four launches in a row, and SwiftUI ends an app that is not its own as such a scene leaves
// the screen ("Missing AppGraph"). For that delegate the line also says where the configuration came from. UIKit takes the
// one kept with the session (Library/Saved Application State) without asking anybody. Only for a new session, or one kept
// by another version of the app, does it look for a configuration the launch requested, then ask the app delegate.
#import "Core/SGCore.h"

static NSString *const kSwiftUIDelegate = @"SwiftUI.AppSceneDelegate";

// Of the scene that is connecting. UIKit connects scenes one at a time, on the main thread.
static NSString *sg_requested, *sg_answered;

static NSString *delegateClass(UISceneConfiguration *configuration) {
    return [NSString stringWithFormat:@"%@", configuration.delegateClass];
}

static NSString *origin(void) {
    if (sg_requested) return [@"requested by the launch: " stringByAppendingString:sg_requested];
    if (sg_answered) return [@"set after the app delegate answered " stringByAppendingString:sg_answered];
    return @"kept with the session, the app delegate was not asked";
}

%hook _UISceneConnectionOptionsContext
- (NSArray<UISceneConfiguration *> *)requestedSceneConfigurations {
    NSArray<UISceneConfiguration *> *requested = %orig;
    if (requested.count) sg_requested = delegateClass(requested.firstObject);
    return requested;
}
%end

%hook _TtC24MusicApp_ContainerWiring18SpotifyAppDelegate
- (UISceneConfiguration *)application:(UIApplication *)application configurationForConnectingSceneSession:(UISceneSession *)session options:(UISceneConnectionOptions *)options {
    UISceneConfiguration *answer = %orig;
    sg_answered = delegateClass(answer);
    return answer;
}
%end

%ctor {
    %init;
    [NSNotificationCenter.defaultCenter addObserverForName:UISceneWillConnectNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
        UIScene *scene = note.object;
        NSString *delegate = [NSString stringWithFormat:@"%@", [scene.delegate class]];
        NSString *session = scene.session.persistentIdentifier;
        SGLog(@"scene: %@ connects, session %@, delegate %@%@", scene.session.role, [session substringToIndex:MIN(8, session.length)], delegate,
              [delegate isEqualToString:kSwiftUIDelegate] ? [NSString stringWithFormat:@" (%@)", origin()] : @"");
        sg_requested = sg_answered = nil;
    }];
}
