// A color of its own for the glass tab bar (iOS 26 and later), picked on the Tab bar page: the accent, one of a few
// colors or any other. The tint goes into the glass UIKit gave the bar's platter, which SGGlassSetLook does not reach.
// The tabs are then all black or all white, whichever reads better on the color, since the accent could vanish on it;
// the open tab keeps UIKit's bubble and its filled glyph.
#import <UIKit/UIKit.h>

#define SGRKeyTabBarColor @"spotifyglass.redesign.tabbar.color"   // as SGRGlassColorRow stores it, none until picked
#define SGRKeyTabBarColorCustom @"spotifyglass.redesign.tabbar.color.custom"

// Darken over bright pages: the dark of SGRBarTint, on until switched off. Off, the bars without a color keep the clear
// glass of the system whatever is behind them, so they look alike.
#define SGRKeyBarDim @"spotifyglass.redesign.tabbar.dim"

// The color, nil for none picked. An app look draws a plate of its own over the bar, so with one there is none.
UIColor *SGRTabBarColor(void);
// Black or white on that color, nil without one.
UIColor *SGRTabBarInk(void);
// That color, dark enough for small text, for the glass of what floats at the foot of the screen with the bar, whose text
// is always white: nil for a color that takes black tabs, and for none picked.
UIColor *SGRBarColor(void);
// The appearance the bar and pictures of it are drawn in: light under black tabs, else dark as Spotify is. It is the
// only thing that colors the tabs that are not open: iOS 27's glass bar ignores unselectedItemTintColor and the item
// colors of a UITabBarAppearance.
UIUserInterfaceStyle SGRTabBarStyle(void);
// Gives the bar's tabs that ink, else the accent for the open one and UIKit's own color for the rest.
void SGRInkTabBar(UITabBar *bar);
// The dark put in the glass of what floats at the foot of the screen (the now playing bar, its Jam strip, the search
// fields and circles beside the tab bar) while something bright is behind it, over the tint every glass of the redesign may
// carry. System glass over a white cover is a light gray, on which a white name does not read. Nil below iOS 26, where
// SGRDarkenGlass does it, and under an app look's own plate.
UIColor *SGRBarTint(void);
// Whether the panes with white text take that dark at all: not with SGRBarColor in them, nor with SGRKeyBarDim off. What is
// behind them is then not measured.
BOOL SGRBarDims(void);
// Puts SGRBarColor in a pane of SGGlassFor's, whatever is behind it. Without one, puts that dark in or takes it out, by
// what is behind the pane (Core/SGBackdropLuma.h), or leaves it clear (SGRKeyBarDim). Cheap when nothing changed: it runs on
// layout passes.
void SGRTintBarGlass(UIView *pane);
// What the tab bar's glass on `platter` is tinted with: the color picked for it, else the same dark while bright behind,
// else nil. Tint glass leaves it alone.
UIColor *SGRTabBarGlassTint(UIView *platter);
// The view of UIKit's that holds a bar's glass and its tabs.
UIView *SGRTabBarPlatter(UIView *bar);
// Tints the glass of a platter, or takes the tint off again. Cheap when nothing changed: it runs on the bar's layout passes.
void SGRTintTabBarPlatter(UIView *platter);
// Called when a platter's glass has changed for what is behind it, outside a layout pass. Set while another platter shows
// the same glass.
extern void (^SGRPlatterTinted)(void);
