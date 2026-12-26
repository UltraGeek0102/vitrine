// A kept scene session can name SwiftUI's own scene delegate, seen on 2026-12-26 on a phone. Spotify is no SwiftUI app: such
// a scene stays black, and SwiftUI ends Spotify as the scene leaves the screen. UIKit keeps the session, so each launch
// after it does the same. UIKit asks the app delegate again for a session that another version of the app kept, and gives
// the scene and the session what it answers. This has it ask for that delegate too.
#import "Core/SGCore.h"

%hook UISceneSession
- (BOOL)_configurationNeedsReevalulation {
    Class wrong = NSClassFromString(@"SwiftUI.AppSceneDelegate");
    if (!wrong || self.configuration.delegateClass != wrong) return %orig;
    SGLog(@"scene: the kept session names SwiftUI's delegate, asking Spotify again");
    return YES;
}
%end

%ctor {
    %init;
}
