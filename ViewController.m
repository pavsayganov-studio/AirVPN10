#import "ViewController.h"
#import <SystemConfiguration/SystemConfiguration.h>
#import "DPIEngine.h"
#import "CoreUpdater.h"
#import "RKSubscription.h"
#import "RKRoot.h"
#import "MaintenanceEngine.h"
#import "RURouting.h"
#import "RKNet.h"

// ── Ports ─────────────────────────────────────────────────────────────────────
// v0.18.0: not constants any more. +initialize replaces these with ports picked at random once per install
// (RKNet.h says why); the numbers here are what a build sees only if that fails.
static NSInteger kSOCKSPort = 10808;
static NSInteger kMixedPort = 10809;
static NSInteger kTGPort    = 10810;
static NSString *const kTGSecret  = @"dd000000000000000000000000000000";
static NSString *const kSubKey    = @"RaketaSubscriptionURL";
static NSString *const kSubFile   = @"subscription.json";
// «RU» routing profile (v0.17.0): two ticks under the connect button, remembered between launches
static NSString *const kRUKey     = @"RaketaRUProfile";
static NSString *const kYandexKey = @"RaketaYandexDNS";
static NSString *const kSubInfoKey = @"RaketaSubscriptionInfo";   // "12 ГБ / 100 ГБ · до 01.12.2026"

// ── Layout (v0.11.0 GUI refresh) ───────────────────────────────────────────────
// This map is regenerated from scratch, not patched incrementally — previous
// versions accumulated small per-bug nudges (see v0.10.1/0.10.2 "GUI spacing
// pass" comments below, now removed) until the comment map and the actual
// NSMakeRect() numbers had drifted apart, and the gap before the bottom bar
// had shrunk to 1pt with no breathing room. Every section below keeps a
// >=14pt gap from its neighbor; nothing is flush against anything else.
// Hairline separators are gone by design (person's request) — sections are
// now distinguished by spacing alone, no drawn lines.
//
// Map (top-down, pt) — kept in sync with rx:top:w:h: calls below. If you
// change a number here, change the matching call, and vice versa.
//   0  – 32   header
//  32  – 46   gap (14pt)
//  46  – 59   ПОДПИСКА label (13pt)
//  59  – 67   gap (8pt)
//  67  – 95   [＋ Добавить ключи (224pt)] [↻ (28pt)]  h=28
//  95  –113   gap (18pt)
// 113  –126   СЕРВЕР label (13pt)
// 126  –134   gap (8pt)
// 134  –160   dropdown (26pt)
// 160  –174   gap (14pt)
// 174  –188   status row (dot + text, 14pt)
// 188  –202   gap (14pt)
// 202  –238   connect button (36pt, corner radius 18)
// 238  –248   gap (10pt)
// 248  –266   [☐ RU] [☐ Яндекс DNS]  h=18 (v0.17.0; the second is live only while the first is ticked)
// 266  –280   gap (14pt)
// 280  –308   [✦ Ускориться] full width, h=28 (v0.15.0; no label, like the connect button)
// 308  –322   gap (14pt)
// 322  –335   YOUTUBE label (13pt) + strategy caption on the right (v0.12.0)
// 335  –343   gap (8pt)
// 343  –371   [🔍 (28pt)] [▶ Смотреть YouTube (188pt)] [▾ (28pt)]  h=28
// 371  –387   gap (16pt) — was 1pt in v0.10.3; this was the reported bug
// 387  –447   bottom dock (v0.14.1): a rounded card 280×52, 10pt side / 8pt bottom margin;
//             inside, bar-relative: buttons y=23..44 (21pt), credit y=4..18
//             Логи | Ядра | credit | ✈ | Выход
// ── Layout metrics (v0.15.3) ────────────────────────────────────────────────────────────────
// Every size of the main column is derived top to bottom from the base units below, so changing one unit
// reflows the column and kH follows. Before this, kH (419) and the tops (46, 67, 113, ...) were typed
// numbers that had to be kept equal to each other by hand. They are ENUM constants on purpose: a
// `static const CGFloat` is not a compile-time constant in C, so it cannot initialise another one.
// v0.17.0 added one row (RKTopChk) under the connect button, so the tops below it moved down by 28:
// 46 67 113 134 174 202 | 248 280 322 343 387 | 447. Above the new row nothing moved.
enum {
    RKWidth = 300, RKPadX = 20, RKGapX = 8, RKRefW = 28, RKHTG = 170,
    RKUnit = 14,                                  // the rhythm: the gap between rows
    RKHdrH = 32, RKLblH = 13, RKLblGap = 8,       // header band; section label line; label -> its control
    RKCtlH = 28, RKFieldH = 26, RKStatH = 14, RKConnH = 36,
    RKSecGap = 18,                                // gap before the "Сервер" label (room for the add button)
    RKChkH = 18, RKChkGap = 10,                   // v0.17.0: the «RU» / «Яндекс DNS» tick row under the connect button
    RKDockH = 52, RKDockGap = 16, RKDockSide = 10, RKDockBot = 8,
    RKTopSub    = RKHdrH + RKUnit,                        //  46  "Подписка" label
    RKTopSubRow = RKTopSub + RKLblH + RKLblGap,           //  67
    RKTopSrv    = RKTopSubRow + RKCtlH + RKSecGap,        // 113  "Сервер" label
    RKTopSrvRow = RKTopSrv + RKLblH + RKLblGap,           // 134
    RKTopStat   = RKTopSrvRow + RKFieldH + RKUnit,        // 174
    RKTopConn   = RKTopStat + RKStatH + RKUnit,           // 202
    RKTopChk    = RKTopConn + RKConnH + RKChkGap,         // 248  (v0.17.0)
    RKTopSpeed  = RKTopChk + RKChkH + RKUnit,             // 280  (was 252)
    RKTopYT     = RKTopSpeed + RKCtlH + RKUnit,           // 322
    RKTopYTRow  = RKTopYT + RKLblH + RKLblGap,            // 343
    RKTopDock   = RKTopYTRow + RKCtlH + RKDockGap,        // 387
    RKHeight    = RKTopDock + RKDockH + RKDockBot,        // 447
    // small parts
    RKSubInfoW = 190, RKYTCapW = 160, RKSecLblW = 200,    // right-aligned captions; section label width
    RKDot = 7, RKDotGap = 6,                              // status dot and its gap to the text
    RKDockPad = 10, RKDockBtnY = 23, RKDockBtnH = 21,     // inside the dock card
    RKBtnLogW = 58, RKBtnCoresW = 52, RKBtnQuitW = 68, RKBtnTGW = 32, RKBtnGapA = 6, RKBtnGapB = 4,
    RKCreditY = 4, RKCreditH = 14
};
static const CGFloat kW        = RKWidth;
static const CGFloat kH        = RKHeight;
static const CGFloat kSpeedTop = RKTopSpeed;   // top of the «Ускориться» button
static const CGFloat kYTTop    = RKTopYT;      // top of the YouTube section label; its row is RKTopYTRow
static const CGFloat kHTG      = RKHTG;
static const CGFloat kPAD      = RKPadX;
static const CGFloat kRefW     = RKRefW;                                 // square ↻ / 🔍 / ▾ buttons
static const CGFloat kAddW     = RKWidth - RKPadX * 2 - RKGapX - RKRefW; // "Добавить ключи" = 224

// ── Soft corners (v0.14.1) ─────────────────────────────────────────────────────
// One place for the radii so the whole UI stays consistent. Controls are capsules
// (radius = height / 2); the bottom dock is a card.
static const CGFloat kRadCtl  = 14.0;   // 28pt controls: add keys, refresh, YouTube row
static const CGFloat kRadCard = 14.0;   // the bottom dock
// On macOS 10.15+ the corner curve becomes the continuous ("squircle") one system UI uses.
// KVC behind a respondsToSelector guard: cornerCurve does not exist on 10.13/10.14 and the
// symbol must not be linked against there.
static void RKRound(CALayer *l, CGFloat r) {
    l.cornerRadius = r;
    if ([l respondsToSelector:NSSelectorFromString(@"setCornerCurve:")])
        [l setValue:@"continuous" forKey:@"cornerCurve"];
}
// One device pixel in points: 0.5 on a 2x (Retina) display, 1.0 on a 1x one (v0.15.3). A typed 0.5 is half a
// pixel on a 1x screen, which AppKit smears into a grey 1 px line. Refreshed in viewWillAppear for the
// screen the popover really opens on (the menu-bar item may sit on a display with another scale).
static CGFloat rkHair = 0.5;
static CGFloat rkHairFor(NSScreen *s) {
    CGFloat sc = s ? s.backingScaleFactor : 2.0;
    return sc >= 1.0 ? 1.0 / sc : 1.0;
}

// ── Colors — palette tables, allocated in +initialize and on theme change ───
// Row order = enum order. Each row: light RGBA, then dark RGBA. The patch
// script asserts WCAG AA (4.5:1) for every text colour on every surface.
enum { RK_BG, RK_SURFACE, RK_CARD, RK_BORDER, RK_TEXT, RK_SUB, RK_ACCENT, RK_GREEN,
       RK_ORANGE, RK_RED, RK_BTN, RK_FIELD, RK_TINT_GREEN, RK_TINT_ACCENT, RK_COUNT };
static const CGFloat kRKPal[RK_COUNT][8] = {
    /* BG          */ {0.88, 0.93, 0.98, 1.00,   0.11, 0.13, 0.17, 1.00},
    /* SURFACE     */ {0.80, 0.89, 0.96, 1.00,   0.08, 0.10, 0.13, 1.00},
    /* CARD        */ {0.83, 0.91, 0.97, 1.00,   0.14, 0.17, 0.22, 1.00},
    /* BORDER      */ {0.62, 0.78, 0.92, 1.00,   0.25, 0.31, 0.40, 1.00},
    /* TEXT        */ {0.10, 0.10, 0.10, 1.00,   0.94, 0.94, 0.94, 1.00},
    /* SUB         */ {0.34, 0.34, 0.34, 1.00,   0.70, 0.70, 0.70, 1.00},
    /* ACCENT      */ {0.06, 0.33, 0.68, 1.00,   0.45, 0.70, 1.00, 1.00},
    /* GREEN       */ {0.03, 0.34, 0.12, 1.00,   0.40, 0.82, 0.50, 1.00},
    /* ORANGE      */ {0.55, 0.26, 0.02, 1.00,   0.98, 0.68, 0.28, 1.00},
    /* RED         */ {0.66, 0.06, 0.06, 1.00,   1.00, 0.50, 0.47, 1.00},
    /* BTN         */ {0.72, 0.84, 0.94, 1.00,   0.18, 0.23, 0.30, 1.00},
    /* FIELD       */ {1.00, 1.00, 1.00, 1.00,   0.16, 0.20, 0.26, 1.00},
    /* TINT_GREEN  */ {0.06, 0.45, 0.18, 0.15,   0.40, 0.82, 0.50, 0.10},
    /* TINT_ACCENT */ {0.10, 0.40, 0.78, 0.15,   0.45, 0.70, 1.00, 0.20},
};
static NSColor *rkBG, *rkSurface, *rkCard, *rkBorder,
               *rkText, *rkSub, *rkAccent, *rkGreen, *rkOrange, *rkRed, *rkBtn,
               *rkField, *rkTintGreen, *rkTintAccent;
static dispatch_queue_t sTaskQ;
static BOOL sDark;
static NSArray<NSColor *> *sPalPrev, *sPalCur;   // previous / current palette, for rkRecolor:

// Dark detection that works on every target OS:
//  * 10.14+: the app's effective appearance (also covers "Auto" switching);
//  * 10.13 and older: the global AppleInterfaceStyle flag ("dark menu bar").
// v0.15.2: bestMatchFromAppearancesWithNames: is 10.14+ (the CI warned about it every build) while
// effectiveAppearance exists on 10.9+, so the old guard let a system that lacks the selector call it. The guard
// now asks the appearance object itself; the pragma only silences the (now guarded) availability warning.
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wunguarded-availability-new"
static BOOL rkSystemIsDark(void) {
    if ([NSApp respondsToSelector:@selector(effectiveAppearance)] &&
        [[NSApp effectiveAppearance] respondsToSelector:@selector(bestMatchFromAppearancesWithNames:)]) {
        NSString *m = [[NSApp effectiveAppearance] bestMatchFromAppearancesWithNames:
                       @[@"NSAppearanceNameAqua", @"NSAppearanceNameDarkAqua"]];
        return [m isEqualToString:@"NSAppearanceNameDarkAqua"];
    }
    return [[[NSUserDefaults standardUserDefaults] stringForKey:@"AppleInterfaceStyle"]
            isEqualToString:@"Dark"];
}
#pragma clang diagnostic pop
// Appearance names as string literals: NSAppearanceNameDarkAqua does not exist
// on 10.13 and referencing the symbol would crash there. appearanceNamed: just
// returns nil for an unknown name, and we fall back to the vibrant-dark look.
static NSAppearance *rkAppearanceFor(BOOL dark) {
    if (!dark) return [NSAppearance appearanceNamed:NSAppearanceNameAqua];
    return [NSAppearance appearanceNamed:@"NSAppearanceNameDarkAqua"]
        ?: [NSAppearance appearanceNamed:NSAppearanceNameVibrantDark];
}
// Paper-plane icon of the Telegram button (v0.13.5), replacing the airplane character that read
// as "airplane mode". Same recipe as the menu-bar rocket: a drawing handler with the transform
// written out as a matrix ("translate(8 8) scale(15/20) translate(-12 -12)", 24-unit box, y down).
// Not a template image on purpose: the button is a layer-backed, unbordered custom button whose
// colours come from the palette, so the glyph is drawn in `color` and -rkRecolor: swaps the image
// on a theme change. The fold is cut out with the Clear operator, so it shows whatever is
// behind the button (normal or "panel open" tint).
static NSImage *RKPaperPlaneImage(NSColor *color) {
    NSColor *c = [color copy];
    return [NSImage imageWithSize:NSMakeSize(16, 16) flipped:YES
                   drawingHandler:^BOOL(NSRect dst) {
        NSAffineTransformStruct m = {0.750000, 0.000000, 0.000000, 0.750000, -1.000000, -1.000000};
        NSAffineTransform *t = [NSAffineTransform transform];
        [t setTransformStruct:m];
        [t concat];
        NSBezierPath *p = [NSBezierPath bezierPath];
        [p moveToPoint:NSMakePoint(22, 2)];
        [p lineToPoint:NSMakePoint(15, 22)];
        [p lineToPoint:NSMakePoint(11, 13)];
        [p lineToPoint:NSMakePoint(2, 9)];
        [p closePath];
        [c setFill];
        [p fill];
        NSBezierPath *fold = [NSBezierPath bezierPath];
        [fold moveToPoint:NSMakePoint(22, 2)];
        [fold lineToPoint:NSMakePoint(11, 13)];
        fold.lineWidth = 1.6;
        [NSGraphicsContext currentContext].compositingOperation = NSCompositingOperationClear;
        [fold stroke];
        return YES;
    }];
}
static void rkSetPalette(BOOL dark) {
    NSMutableArray *a = [NSMutableArray arrayWithCapacity:RK_COUNT];
    for (int i = 0; i < RK_COUNT; i++) {
        const CGFloat *p = kRKPal[i] + (dark ? 4 : 0);
        [a addObject:[NSColor colorWithRed:p[0] green:p[1] blue:p[2] alpha:p[3]]];
    }
    sPalPrev = sPalCur; sPalCur = a; sDark = dark;
    rkBG = a[RK_BG]; rkSurface = a[RK_SURFACE]; rkCard = a[RK_CARD]; rkBorder = a[RK_BORDER];
    rkText = a[RK_TEXT]; rkSub = a[RK_SUB]; rkAccent = a[RK_ACCENT]; rkGreen = a[RK_GREEN];
    rkOrange = a[RK_ORANGE]; rkRed = a[RK_RED]; rkBtn = a[RK_BTN]; rkField = a[RK_FIELD];
    rkTintGreen = a[RK_TINT_GREEN]; rkTintAccent = a[RK_TINT_ACCENT];
}
// Old-palette colour -> the matching new-palette colour (nil = not a palette colour).
static NSColor *rkMapCG(CGColorRef cg) {
    if (!cg || !sPalPrev) return nil;
    for (NSUInteger i = 0; i < sPalPrev.count; i++)
        if (CGColorEqualToColor(cg, sPalPrev[i].CGColor)) return sPalCur[i];
    return nil;
}
static BOOL rkSameRGBA(NSColor *a, NSColor *b) {
    NSColor *x = [a colorUsingColorSpace:[NSColorSpace sRGBColorSpace]];
    NSColor *y = [b colorUsingColorSpace:[NSColorSpace sRGBColorSpace]];
    if (!x || !y) return NO;
    return fabs(x.redComponent - y.redComponent) < 0.003 && fabs(x.greenComponent - y.greenComponent) < 0.003
        && fabs(x.blueComponent - y.blueComponent) < 0.003 && fabs(x.alphaComponent - y.alphaComponent) < 0.003;
}
static NSAttributedString *rkRemapAttr(NSAttributedString *src, BOOL *changed) {
    if (!src.length || !sPalPrev) return src;
    NSMutableAttributedString *m = [src mutableCopy];
    [src enumerateAttribute:NSForegroundColorAttributeName inRange:NSMakeRange(0, src.length) options:0
                 usingBlock:^(id val, NSRange r, BOOL *stop) {
        if (![val isKindOfClass:[NSColor class]]) return;
        for (NSUInteger i = 0; i < sPalPrev.count; i++)
            if (rkSameRGBA(val, sPalPrev[i])) {
                [m addAttribute:NSForegroundColorAttributeName value:sPalCur[i] range:r];
                *changed = YES; break;
            }
    }];
    return m;
}

@interface ViewController ()
@property (strong) NSButton       *addKeysBtn;
@property (strong) NSButton       *refreshIconBtn;  // square ↻ button
@property (strong) NSTextField    *statusLabel;
@property (strong) NSView         *statusDot;
@property (strong) NSButton       *connectBtn;
@property (strong) NSPopUpButton  *dropdown;
@property (strong) NSView         *tgPanel;
@property (strong) NSButton       *tgIconBtn;
@property (assign) BOOL            tgOpen;
@property (strong) NSButton       *secretCopyBtn;
@property (strong) NSString       *configPath;
@property (strong) NSString       *logPath;
@property (strong) NSString       *subPath;
@property (strong) NSString       *cachedIface;
@property (strong) NSMutableArray *proxyTags;
@property (strong) NSMutableArray *proxyOutbounds;
@property (assign) BOOL            connected;
@property (assign) BOOL            stopping;
// BUGFIX: guards addKeys/refreshKeys against a double-fire — both call
// downloadURL: asynchronously, and with no lock, a second click while the
// first fetch is in flight starts a second NSURLSession task racing the
// first. Whichever completes second silently overwrites whatever the
// first one already wrote to kSubKey/config. This flag is the lock;
// both trigger buttons are disabled while it's true (see addKeys/
// refreshKeys/downloadURL below).
@property (assign) BOOL            fetchingKeys;
@property (assign) pid_t           corePID;
@property (strong) NSTimer        *watchdog;
// ── YouTube / DPI bypass (v0.12.0) ──
@property (strong) DPIEngine      *dpi;
@property (strong) NSButton       *ytSearchBtn;   // 🔍 update list + find strategies
@property (strong) NSButton       *ytBtn;         // ▶ Смотреть YouTube
@property (strong) NSButton       *ytListBtn;     // ▾ top-10 strategies menu
@property (strong) NSTextField    *ytCaption;     // "№7 · 16/19"
@property (copy)   NSString       *ytConfigPath;
@property (assign) BOOL            ytActive;      // YouTube mode running
@property (assign) BOOL            ytBusy;        // start/stop/switch in flight
@property (assign) BOOL            ytStartAfterSearch;
// ── One password per session + «Ускориться» (v0.15.0) ──
@property (strong) RKRoot            *root;       // root session helper: one password per app session
@property (strong) MaintenanceEngine *tune;       // created on first use (see -tuner)
@property (strong) NSButton          *speedBtn;   // ✦ Ускориться
@property (assign) BOOL               speedBusy;
// ── «RU» routing profile (v0.17.0) ──
@property (strong) NSButton          *ruBox;      // ☐ RU
@property (strong) NSButton          *ydnsBox;    // ☐ Яндекс DNS (only meaningful with RU)
// ── Cores & subscription (v0.14.0) ──
@property (strong) CoreUpdater    *cores;          // which sing-box to run, and the in-app updater
@property (strong) NSButton       *coresBtn;       // «Ядра» — updater menu
@property (strong) NSTextField    *subInfoLabel;   // traffic / expiry reported by the panel
@property (assign) NSUInteger      subSkipped;     // links sing-box has no transport for (see rawText:)
@property (copy)   NSString       *subSkipWhy;
@end

@implementation ViewController

+ (void)initialize {
    if (self != [ViewController class]) return;
    rkSetPalette(rkSystemIsDark());       // v0.13.0: light or dark, per the system
    rkHair = rkHairFor([NSScreen mainScreen]);
    sTaskQ    = dispatch_queue_create("com.samurai.raketa.tasks", DISPATCH_QUEUE_SERIAL);
    [RKNet loadPortsSocks:&kSOCKSPort mixed:&kMixedPort tg:&kTGPort];   // v0.18.0, before any view uses them
}

- (NSRect)rx:(CGFloat)x top:(CGFloat)t w:(CGFloat)w h:(CGFloat)h {
    return NSMakeRect(x, kH - t - h, w, h);
}

// =============================================================================
#pragma mark - loadView
// =============================================================================
- (void)loadView {
    if (rkSystemIsDark() != sDark) rkSetPalette(rkSystemIsDark());   // nothing built yet
    NSView *root = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, kW, kH)];
    root.appearance = rkAppearanceFor(sDark);   // system controls must match the palette
    root.wantsLayer = YES;
    root.layer.backgroundColor = rkBG.CGColor;

    // ── Header (0–32) ─────────────────────────────────────────────────────────
    NSView *hdr = [[NSView alloc] initWithFrame:NSMakeRect(0, kH-RKHdrH, kW, RKHdrH)];
    hdr.wantsLayer = YES;
    hdr.layer.backgroundColor = rkBG.CGColor;
    [root addSubview:hdr];
    [hdr addSubview:[self lbl:@"🚀  Raketa"
                          font:[NSFont systemFontOfSize:14 weight:NSFontWeightSemibold]
                         color:rkText frame:NSMakeRect(kPAD, 7, 180, 18)]];
    NSTextField *ver = [self lbl:[NSString stringWithFormat:@"v%@", [[NSBundle mainBundle]
                objectForInfoDictionaryKey:@"CFBundleShortVersionString"] ?: @"?"]
                            font:[NSFont systemFontOfSize:10]
                           color:rkSub frame:NSMakeRect(kW-50, 8, 36, 16)];
    ver.alignment = NSTextAlignmentRight;
    [hdr addSubview:ver];
    // No hairline separator here by design (v0.11.0). Since v0.14.1 the header has no band
    // either: the title sits on the window colour. Every other separator in this
    // method is gone for the same reason — sections are now told apart by
    // spacing alone, per the redesign brief.

    // ── ПОДПИСКА (46–95) — one row: wide add button + square refresh ──────────
    [root addSubview:[self sectionLbl:@"Подписка" top:RKTopSub]];
    // v0.14.0: traffic / expiry the panel reports (Subscription-Userinfo), right-aligned on the label row
    self.subInfoLabel = [self lbl:[[NSUserDefaults standardUserDefaults] stringForKey:kSubInfoKey] ?: @""
                             font:[NSFont systemFontOfSize:10] color:rkSub
                            frame:[self rx:kW-kPAD-RKSubInfoW top:RKTopSub w:RKSubInfoW h:RKLblH]];
    self.subInfoLabel.alignment = NSTextAlignmentRight;
    [self rkTail:self.subInfoLabel];
    [root addSubview:self.subInfoLabel];

    // "Добавить ключи" — primary, wide
    // BUGFIX: previously used the system NSBezelStyleRounded bezel. That
    // bezel draws its own highlight/shadow outside its nominal frame, which
    // made it look visually taller/heavier than the custom CALayer square
    // refresh button sitting right next to it on the same row — even
    // though both frames use identical top/height values. Converted to the
    // same CALayer approach as the refresh button so the pair reads as one
    // consistent row instead of two different visual languages. Kept the
    // fill white (not rkBtn's pale blue) so it still reads as the primary
    // action on the row — the refresh button stays secondary/pale blue.
    self.addKeysBtn = [[NSButton alloc]
                       initWithFrame:[self rx:kPAD top:RKTopSubRow w:kAddW h:RKCtlH]];
    self.addKeysBtn.attributedTitle = [[NSAttributedString alloc]
        initWithString:@"＋  Добавить ключи"
            attributes:@{
                NSFontAttributeName:            [NSFont systemFontOfSize:13],
                NSForegroundColorAttributeName: rkText
            }];
    self.addKeysBtn.bordered    = NO;
    self.addKeysBtn.wantsLayer  = YES;
    RKRound(self.addKeysBtn.layer, kRadCtl);
    self.addKeysBtn.layer.borderWidth     = rkHair;
    self.addKeysBtn.layer.borderColor     = rkBorder.CGColor;
    self.addKeysBtn.layer.backgroundColor = rkField.CGColor;
    self.addKeysBtn.target = self;
    self.addKeysBtn.action = @selector(addKeys);
    [root addSubview:self.addKeysBtn];

    // ↻ refresh button — square, icon only, right of add button
    // ↻ = U+21BB CLOCKWISE OPEN CIRCLE ARROW — clear refresh metaphor,
    // present in all macOS system fonts since 10.9
    CGFloat refX = kPAD + kAddW + RKGapX;
    self.refreshIconBtn = [[NSButton alloc]
                           initWithFrame:[self rx:refX top:RKTopSubRow w:kRefW h:RKCtlH]];
    // attributedTitle + bordered=NO: NSBezelStyleRounded clips/hides the ↻
    // glyph at small button sizes on macOS 10.13. This renders reliably.
    // Same recipe as every other icon button (ytSetTitle:, styleBtn:): a centered paragraph
    // style inside the attributed title. This was the only one without it (v0.13.3).
    NSMutableParagraphStyle *refPS = [[NSMutableParagraphStyle alloc] init];
    refPS.alignment = NSTextAlignmentCenter;
    NSDictionary *iconAttrs = @{
        NSFontAttributeName:            [NSFont systemFontOfSize:16
                                                         weight:NSFontWeightRegular],
        NSForegroundColorAttributeName: rkSub,
        NSParagraphStyleAttributeName:  refPS
    };
    self.refreshIconBtn.attributedTitle =
        [[NSAttributedString alloc] initWithString:@"↻" attributes:iconAttrs];
    self.refreshIconBtn.bordered    = NO;
    self.refreshIconBtn.alignment   = NSTextAlignmentCenter;
    self.refreshIconBtn.wantsLayer  = YES;
    RKRound(self.refreshIconBtn.layer, kRadCtl);
    self.refreshIconBtn.layer.borderWidth     = rkHair;
    self.refreshIconBtn.layer.borderColor     = rkBorder.CGColor;
    self.refreshIconBtn.layer.backgroundColor = rkBtn.CGColor;
    self.refreshIconBtn.toolTip    = @"Обновить ключи";
    self.refreshIconBtn.target     = self;
    self.refreshIconBtn.action     = @selector(refreshKeys);
    [root addSubview:self.refreshIconBtn];

    // ── СЕРВЕР (113–160) ───────────────────────────────────────────────────────
    [root addSubview:[self sectionLbl:@"Сервер" top:RKTopSrv]];
    // v0.14.1: the system popup bezel is a square-ish rounded rect that cannot be softened, so the
    // popup is borderless (title + arrows only) and sits in a capsule "field" drawn like the buttons.
    NSView *ddBox = [[NSView alloc] initWithFrame:[self rx:kPAD top:RKTopSrvRow w:kW-kPAD*2 h:RKFieldH]];
    ddBox.wantsLayer = YES;
    RKRound(ddBox.layer, RKFieldH / 2.0);
    ddBox.layer.borderWidth     = rkHair;
    ddBox.layer.borderColor     = rkBorder.CGColor;
    ddBox.layer.backgroundColor = rkField.CGColor;
    [root addSubview:ddBox];
    self.dropdown = [[NSPopUpButton alloc]
                     initWithFrame:NSMakeRect(RKGapX, 0, ddBox.frame.size.width - RKGapX*2, RKFieldH) pullsDown:NO];
    self.dropdown.bordered = NO;
    [(NSPopUpButtonCell *)self.dropdown.cell setArrowPosition:NSPopUpArrowAtCenter];
    [self.dropdown addItemWithTitle:@"— серверы не загружены —"];
    self.dropdown.enabled = NO;
    self.dropdown.font    = [NSFont systemFontOfSize:13];
    self.dropdown.target  = self;
    self.dropdown.action  = @selector(serverChanged);
    [ddBox addSubview:self.dropdown];

    // ── Status (174–188) ──────────────────────────────────────────────────────
    CGFloat dotY = kH - RKTopStat - RKDot;
    self.statusDot = [[NSView alloc] initWithFrame:NSMakeRect(kPAD, dotY+1, RKDot, RKDot)];
    self.statusDot.wantsLayer = YES;
    self.statusDot.layer.cornerRadius    = RKDot / 2.0;
    self.statusDot.layer.backgroundColor = rkSub.CGColor;
    [root addSubview:self.statusDot];
    self.statusLabel = [self lbl:@"Готов к работе"
                            font:[NSFont systemFontOfSize:11] color:rkSub
                           frame:NSMakeRect(kPAD+RKDot+RKDotGap, dotY-2, kW-kPAD*2-RKDot-RKDotGap, RKStatH)];
    [self rkTail:self.statusLabel];
    [root addSubview:self.statusLabel];

    // ── Connect button (202–238) — capsule-style rounded rect ────────────────
    // BUGFIX (v0.11.0): reported "button crowds the bottom bar" — the gap
    // below this button had eroded to 1pt over several point-fixes (see the
    // old top-of-file map, now replaced). Every other section in this
    // method keeps >=14pt from its neighbor; this one now gets 16pt too,
    // and there's no separator line immediately under it to crowd against.
    self.connectBtn = [[NSButton alloc]
                       initWithFrame:[self rx:kPAD top:RKTopConn w:kW-kPAD*2 h:RKConnH]];
    self.connectBtn.title    = @"";
    self.connectBtn.bordered = NO;
    self.connectBtn.wantsLayer = YES;
    RKRound(self.connectBtn.layer, RKConnH / 2.0);
    // Thinner border (was 1.0) — part of the "same colors, lighter touch"
    // refresh; the icon-refresh button already used 0.5 and looked right,
    // so the connect button now matches it exactly.
    self.connectBtn.layer.borderWidth     = rkHair;
    self.connectBtn.layer.borderColor     = rkBorder.CGColor;
    self.connectBtn.layer.backgroundColor = rkBtn.CGColor;
    self.connectBtn.target = self;
    self.connectBtn.action = @selector(toggle);
    [self setConnectTitle:@"○  ВЫКЛ" color:rkSub];
    [root addSubview:self.connectBtn];

    // ── YouTube / DPI row (252–301) — v0.12.0 ────────────────────────────────
    [self buildProfileRow:root];
    [self buildSpeedRow:root];
    [self buildYouTubeRow:root];

    // ── Bottom dock (387–447) — v0.14.1: a rounded card, 280×52 at (10, 8): Логи | Ядра | credit | ✈ | Выход ──
    // Child frames are dock-relative; x = absolute x - 10, so the buttons keep their old absolute x.
    NSView *bar = [[NSView alloc] initWithFrame:NSMakeRect(RKDockSide, RKDockBot, kW-RKDockSide*2, RKDockH)];
    bar.wantsLayer = YES;
    RKRound(bar.layer, kRadCard);
    bar.layer.backgroundColor = rkSurface.CGColor;
    [root addSubview:bar];

    NSButton *logBtn = [self btn:@"Логи"
                           frame:NSMakeRect(RKDockPad, RKDockBtnY, RKBtnLogW, RKDockBtnH)
                          action:@selector(openLogs) primary:NO];
    [self styleBtn:logBtn size:11 primary:NO];
    [bar addSubview:logBtn];

    // v0.14.0: core updater menu (active sing-box version, check for update, back to the bundled core)
    self.coresBtn = [self btn:@"Ядра"
                        frame:NSMakeRect(RKDockPad+RKBtnLogW+RKBtnGapA, RKDockBtnY, RKBtnCoresW, RKDockBtnH)
                       action:@selector(coresMenu) primary:NO];
    [self styleBtn:self.coresBtn size:11 primary:NO];
    [bar addSubview:self.coresBtn];

    NSButton *quitBtn = [self btn:@"Выход"
                            frame:NSMakeRect(kW-RKDockSide*2-RKDockPad-RKBtnQuitW, RKDockBtnY, RKBtnQuitW, RKDockBtnH)
                           action:@selector(quit) primary:NO];
    [self styleBtn:quitBtn size:11 primary:NO];
    [bar addSubview:quitBtn];

    // Paper-plane Telegram icon button — 32×21pt, left of Выход with 4pt gap (v0.13.5: a drawn
    // paper plane instead of the ✈ airplane character, which read as "airplane mode")
    self.tgIconBtn = [[NSButton alloc]
                      initWithFrame:NSMakeRect(kW-RKDockSide*2-RKDockPad-RKBtnQuitW-RKBtnGapB-RKBtnTGW, RKDockBtnY, RKBtnTGW, RKDockBtnH)];
    self.tgIconBtn.title      = @"";
    [self styleBtn:self.tgIconBtn size:14 primary:NO];
    self.tgIconBtn.image         = RKPaperPlaneImage(rkText);
    self.tgIconBtn.imagePosition = NSImageOnly;
    self.tgIconBtn.toolTip    = @"Настройка Telegram";
    self.tgIconBtn.target     = self;
    self.tgIconBtn.action     = @selector(toggleTG);
    [bar addSubview:self.tgIconBtn];

    // Credit — 9pt Mini, tracked, centred
    NSTextField *credit = [[NSTextField alloc] initWithFrame:NSMakeRect(0, RKCreditY, kW-RKDockSide*2, RKCreditH)];
    credit.bezeled = NO; credit.drawsBackground = NO;
    credit.editable = NO; credit.selectable = NO;
    credit.alignment = NSTextAlignmentCenter;
    credit.attributedStringValue = [[NSAttributedString alloc]
        initWithString:@"Ради вас старался Пашенька" attributes:@{
            NSFontAttributeName:            [NSFont fontWithName:@"HelveticaNeue-Light" size:9]
                                            ?: [NSFont systemFontOfSize:9],
            NSForegroundColorAttributeName: rkSub,
            NSKernAttributeName:            @(0.8)
        }];
    [bar addSubview:credit];

    // ── TG Panel ──────────────────────────────────────────────────────────────
    [self buildTGPanel:root];

    [self rkNoFocusRings:root];
    self.view = root; self.connected = NO; self.stopping = NO; self.fetchingKeys = NO;
    self.tgOpen = NO; self.corePID = 0;

    // ── Paths ─────────────────────────────────────────────────────────────────
    NSFileManager *fm = [NSFileManager defaultManager];
    NSURL *sup = [[[fm URLsForDirectory:NSApplicationSupportDirectory
                              inDomains:NSUserDomainMask] firstObject]
                  URLByAppendingPathComponent:@"Raketa"];
    [fm createDirectoryAtURL:sup withIntermediateDirectories:YES attributes:nil error:nil];
    self.configPath = [[sup URLByAppendingPathComponent:@"config.json"] path];
    self.logPath    = [[sup URLByAppendingPathComponent:@"raketa.log"]  path];
    self.subPath    = [[sup URLByAppendingPathComponent:kSubFile] path];
    self.ytConfigPath = [[sup URLByAppendingPathComponent:@"config-yt.json"] path];
    // v0.14.0: the sing-box to run is chosen here: the bundled one, or the one the in-app updater installed
    self.cores = [[CoreUpdater alloc] initWithSupportDir:sup.path
                     bundledPath:[[NSBundle mainBundle] pathForResource:@"sing-box" ofType:nil]];
    // v0.15.0: the root session helper. Nothing is started here - the one password prompt happens at
    // the first privileged step (see -rootRun:legacy:prompt:out:cancelled:).
    self.root = [[RKRoot alloc] initWithHelperScript:[[NSBundle mainBundle] pathForResource:@"rkhelper" ofType:@"sh"]
                                          supportDir:sup.path
                                        resourcesDir:[[NSBundle mainBundle] resourcePath]];

    // DPI engine (v0.12.0). A missing ciadpi only disables the YouTube row;
    // it can never affect the VPN.
    self.dpi = [[DPIEngine alloc]
        initWithBinary:[[NSBundle mainBundle] pathForResource:@"ciadpi" ofType:nil]
           resourceDir:[[NSBundle mainBundle] resourcePath]
            supportDir:sup.path];
    [self.dpi cleanupStaleProxy];          // orphan from a crashed session, if any
    __weak typeof(self) wself = self;
    self.dpi.onProxyGaveUp = ^{
        if (wself.ytActive)
            [wself setStatus:@"⚠  DPI-движок остановился — выключите YouTube" color:rkOrange];
    };
    // v0.14.2: the "S" strategies are run by sing-box (as root); the engine asks the app for it
    self.dpi.coreBinary = ^NSString *{ return [wself.cores activeCorePath]; };
    self.dpi.privStart  = ^(NSString *bin, NSString *cfg, NSString *log, void (^done)(int, NSString *)) {
        [wself dpiPrivilegedStart:bin config:cfg log:log completion:done];
    };
    self.dpi.privStop   = ^(int pid) { [wself dpiPrivilegedStop:pid]; };
    [self ytUIRender];

    self.cachedIface = [self detectIface];
    if ([self isProxyOn]) [self forceProxyOff];

    // Load persisted servers off main thread — never stall UI
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        NSData *d = [NSData dataWithContentsOfFile:self.subPath];
        if (!d) return;
        NSMutableDictionary *j = [NSJSONSerialization
            JSONObjectWithData:d options:NSJSONReadingMutableContainers error:nil];
        if (j) dispatch_async(dispatch_get_main_queue(), ^{ [self parsedJSON:j]; });
    });

    [[NSNotificationCenter defaultCenter] addObserver:self
        selector:@selector(onTerminate:)
            name:NSApplicationWillTerminateNotification object:nil];
    // v0.13.0: event-driven theme switch (no polling).
    [[NSDistributedNotificationCenter defaultCenter] addObserver:self
        selector:@selector(themeChanged:)
            name:@"AppleInterfaceThemeChangedNotification" object:nil];
}

// =============================================================================
#pragma mark - Subscription actions
// =============================================================================

// "Добавить ключи" — paste vless:// or subscription URL from clipboard
- (void)addKeys {
    if (self.fetchingKeys) return;   // BUGFIX: ignore clicks mid-fetch, see property comment
    NSString *text = [[[NSPasteboard generalPasteboard]
                        stringForType:NSPasteboardTypeString]
                       stringByTrimmingCharactersInSet:
                       [NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (!text.length) {
        // BUGFIX: this and the two messages below it were all plain orange
        // text with similar short phrasing ("Буфер... / Нет... / Сначала...")
        // — easy to mix up at a glance. Added the ⚠ prefix already used
        // elsewhere in this file for actionable-error states (see
        // uiConnected's crash messages) so all four read consistently as
        // "needs your attention" against neutral status lines like
        // "Готов к работе" / "Выбран: ...".
        [self setStatus:@"⚠  Буфер обмена пуст" color:rkOrange]; return;
    }
    BOOL isVless = [text hasPrefix:@"vless://"];
    BOOL isURL   = [text hasPrefix:@"http://"] || [text hasPrefix:@"https://"];
    if (!isVless && !isURL) {
        [self setStatus:@"⚠  Нет ссылки в буфере" color:rkOrange]; return;
    }
    [[NSUserDefaults standardUserDefaults] setObject:text forKey:kSubKey];
    [[NSUserDefaults standardUserDefaults] synchronize];
    [self flashButton:self.addKeysBtn title:@"✓  Получено"];
    if (isVless) [self rawText:text]; else [self downloadURL:text];
}

// ↻ "Обновить ключи" — re-fetch from saved source
- (void)refreshKeys {
    if (self.fetchingKeys) return;   // BUGFIX: ignore clicks mid-fetch, see property comment
    NSString *saved = [[NSUserDefaults standardUserDefaults] stringForKey:kSubKey];
    if (!saved.length) {
        [self setStatus:@"⚠  Сначала добавьте ключи" color:rkOrange]; return;
    }
    // Spin the icon while loading — simple visual feedback without animation overhead
    // Feedback via status line — avoids clobbering the icon's attributedTitle
    [self setStatus:@"Обновление серверов..." color:rkSub];
    if ([saved hasPrefix:@"http://"] || [saved hasPrefix:@"https://"]) {
        [self downloadURL:saved];
    } else if ([saved hasPrefix:@"vless://"]) {
        [self rawText:saved];
    } else {
        [self setStatus:@"⚠  Неизвестный формат" color:rkRed];
    }
}

- (void)flashButton:(NSButton *)btn title:(NSString *)newTitle {
    // v0.13.0: swap the text but keep font/colour attributes, so the label stays
    // readable (and themed) instead of falling back to a plain system title.
    NSAttributedString *orig = btn.attributedTitle;
    NSDictionary *at = orig.length ? [orig attributesAtIndex:0 effectiveRange:NULL] : @{};
    btn.attributedTitle = [[NSAttributedString alloc] initWithString:newTitle attributes:at];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.2 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{ btn.attributedTitle = orig; });
}

- (void)downloadURL:(NSString *)urlString {
    [self setStatus:@"Загрузка серверов..." color:rkSub];
    NSURL *url = [NSURL URLWithString:urlString];
    if (!url) { [self setStatus:@"Неверный URL" color:rkRed]; return; }

    // BUGFIX: lock + disable both trigger buttons for the duration of the
    // actual network round-trip only — rawText: (pasted vless:// keys) is
    // fully synchronous and never reaches this method, so it doesn't need
    // the lock. Cleared unconditionally as the first thing inside the
    // completion block, before any branching, so every exit path (timeout,
    // network error, bad JSON, bad vless) releases it the same way.
    self.fetchingKeys = YES;
    [self setSubscriptionControlsEnabled:NO];

    // FIX (roadmap.md #2.1): [NSURLSession sharedSession] defaults to a 60s
    // request timeout. This app's audience is on DPI-blocked / unstable
    // networks where an unreachable subscription server is a common case,
    // not an edge case — a silent 60s hang reads as a frozen app. Building
    // the request explicitly lets us cap it at 10s and tell a timeout apart
    // from other network failures.
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url];
    req.timeoutInterval = 10.0;
    // v0.14.0: say who we are (User-Agent + device headers, like INCY / Happ). Panels with a device
    // limit send nothing to a client without x-hwid; see RKSubscription.h.
    [RKSubscription decorateRequest:req
        appVersion:[[NSBundle mainBundle] objectForInfoDictionaryKey:@"CFBundleShortVersionString"]
        coreVersion:[self.cores activeVersion]];

    [[[NSURLSession sharedSession] dataTaskWithRequest:req
        completionHandler:^(NSData *data, NSURLResponse *r, NSError *e) {
        dispatch_async(dispatch_get_main_queue(), ^{
            self.fetchingKeys = NO;
            [self setSubscriptionControlsEnabled:YES];
            if (e || !data) {
                NSString *msg = (e.code == NSURLErrorTimedOut)
                    ? @"Сервер не отвечает"
                    : @"Ошибка сети";
                [self setStatus:msg color:rkRed];
                return;
            }
            // v0.14.0: a refused request says why (HTTP status, device limit) instead of "no servers"
            NSHTTPURLResponse *http = [r isKindOfClass:[NSHTTPURLResponse class]] ? (NSHTTPURLResponse *)r : nil;
            NSDictionary *hdr = http.allHeaderFields;
            NSString *problem = [RKSubscription problemForStatus:http.statusCode headers:hdr];
            if (problem && http.statusCode >= 400) { [self setStatus:problem color:rkRed]; return; }
            [self showSubInfo:[RKSubscription userinfoSummary:
                               [RKSubscription headerNamed:@"subscription-userinfo" in:hdr]]];
            NSMutableDictionary *j = [NSJSONSerialization
                JSONObjectWithData:data options:NSJSONReadingMutableContainers error:nil];
            if (j[@"outbounds"]) {
                [self parsedJSON:j];
            } else {
                NSString *t = [[NSString alloc] initWithData:data
                                                    encoding:NSUTF8StringEncoding];
                t ? [self rawText:t] : [self setStatus:@"Неверный формат" color:rkRed];
            }
            if (problem && !self.proxyTags.count) [self setStatus:problem color:rkRed];   // 200 + x-hwid-limit
        });
    }] resume];
}

// =============================================================================
#pragma mark - TG Panel
// =============================================================================
- (void)buildTGPanel:(NSView *)root {
    self.tgPanel = [[NSView alloc] initWithFrame:NSMakeRect(0, -kHTG, kW, kHTG)];
    self.tgPanel.wantsLayer = YES;
    self.tgPanel.layer.backgroundColor = rkCard.CGColor;

    NSView *topLine = [[NSView alloc] initWithFrame:NSMakeRect(0, kHTG-1, kW, 1)];
    topLine.wantsLayer = YES;
    topLine.layer.backgroundColor = rkBorder.CGColor;
    [self.tgPanel addSubview:topLine];

    [self.tgPanel addSubview:
     [self lbl:@"TELEGRAM — ПРОКСИ"
          font:[NSFont systemFontOfSize:9 weight:NSFontWeightSemibold]
         color:rkAccent frame:NSMakeRect(kPAD, kHTG-19, kW-kPAD*2, 13)]];

    // Method 1: MTProxy
    [self.tgPanel addSubview:
     [self lbl:@"Способ 1 — MTProxy"
          font:[NSFont systemFontOfSize:11 weight:NSFontWeightSemibold]
         color:rkText frame:NSMakeRect(kPAD, kHTG-34, 126, 13)]];
    [self.tgPanel addSubview:
     [self lbl:@"рекомендовано" font:[NSFont systemFontOfSize:9]
         color:rkAccent frame:NSMakeRect(kPAD+130, kHTG-33, 100, 12)]];
    [self.tgPanel addSubview:
     [self monoLbl:[NSString stringWithFormat:@"Сервер: 127.0.0.1   Порт: %ld",
                    (long)kTGPort]
              frame:NSMakeRect(kPAD, kHTG-49, kW-kPAD*2, 13)]];
    [self.tgPanel addSubview:
     [self monoLbl:[NSString stringWithFormat:@"Секрет: %@", kTGSecret]
              frame:NSMakeRect(kPAD, kHTG-63, kW-kPAD*2, 13)]];

    NSButton *openMT = [self btn:@"⚡  Добавить в Telegram"
                           frame:NSMakeRect(kPAD, kHTG-87, 148, 21)
                          action:@selector(openMTLink) primary:YES];
    [self styleBtn:openMT size:11 primary:YES];
    [self.tgPanel addSubview:openMT];

    self.secretCopyBtn = [self btn:@"Копировать секрет"
                             frame:NSMakeRect(kPAD+154, kHTG-87, kW-kPAD*2-154, 21)
                            action:@selector(copySecret) primary:NO];
    [self styleBtn:self.secretCopyBtn size:11 primary:NO];
    [self.tgPanel addSubview:self.secretCopyBtn];

    [self.tgPanel addSubview:[self sep:NSMakeRect(kPAD, kHTG-97, kW-kPAD*2, 1)]];

    // Method 2: SOCKS5
    [self.tgPanel addSubview:
     [self lbl:@"Способ 2 — SOCKS5"
          font:[NSFont systemFontOfSize:11 weight:NSFontWeightSemibold]
         color:rkText frame:NSMakeRect(kPAD, kHTG-112, 126, 13)]];
    [self.tgPanel addSubview:
     [self lbl:@"запасной" font:[NSFont systemFontOfSize:9]
         color:rkSub frame:NSMakeRect(kPAD+130, kHTG-111, 70, 12)]];
    [self.tgPanel addSubview:
     [self monoLbl:[NSString stringWithFormat:
                    @"Сервер: 127.0.0.1   Порт: %ld   Тип: SOCKS5", (long)kSOCKSPort]
              frame:NSMakeRect(kPAD, kHTG-127, kW-kPAD*2, 13)]];

    NSButton *openSK = [self btn:@"⚡  Добавить SOCKS5 в Telegram"
                           frame:NSMakeRect(kPAD, kHTG-151, kW-kPAD*2, 21)
                          action:@selector(openSOCKSLink) primary:NO];
    [self styleBtn:openSK size:11 primary:NO];
    [self.tgPanel addSubview:openSK];

    [root addSubview:self.tgPanel];
}

- (void)toggleTG {
    self.tgOpen = !self.tgOpen;
    if (self.tgOpen) {
        self.tgPanel.frame = NSMakeRect(0, 0, kW, kHTG);
        for (NSView *v in self.view.subviews)
            if (v != self.tgPanel)
                v.frame = NSMakeRect(v.frame.origin.x, v.frame.origin.y + kHTG,
                                     v.frame.size.width, v.frame.size.height);
        self.tgIconBtn.wantsLayer = YES;
        self.tgIconBtn.layer.backgroundColor =
            rkTintAccent.CGColor;
    } else {
        for (NSView *v in self.view.subviews)
            if (v != self.tgPanel)
                v.frame = NSMakeRect(v.frame.origin.x, v.frame.origin.y - kHTG,
                                     v.frame.size.width, v.frame.size.height);
        self.tgPanel.frame = NSMakeRect(0, -kHTG, kW, kHTG);
        self.tgIconBtn.layer.backgroundColor = rkBtn.CGColor;
    }
    self.preferredContentSize = NSMakeSize(kW, self.tgOpen ? kH + kHTG : kH);
}

- (void)openMTLink {
    NSString *u = [NSString stringWithFormat:
                   @"tg://proxy?server=127.0.0.1&port=%ld&secret=%@",
                   (long)kTGPort, kTGSecret];
    [[NSWorkspace sharedWorkspace] openURL:[NSURL URLWithString:u]];
}
- (void)openSOCKSLink {
    NSString *u = [NSString stringWithFormat:
                   @"tg://socks?server=127.0.0.1&port=%ld", (long)kSOCKSPort];
    [[NSWorkspace sharedWorkspace] openURL:[NSURL URLWithString:u]];
}
- (void)copySecret {
    [[NSPasteboard generalPasteboard] clearContents];
    [[NSPasteboard generalPasteboard] setString:kTGSecret forType:NSPasteboardTypeString];
    [self flashButton:self.secretCopyBtn title:@"✓ Скопировано"];
}

// =============================================================================
#pragma mark - VPN Core
// =============================================================================
- (void)toggle {
    if (self.ytBusy) return;                 // never interleave with a YouTube start/stop
    // v0.12.0: YouTube mode owns the system proxy; hand it over cleanly.
    // NO = password prompt cancelled -> keep YouTube mode, do not start the VPN.
    if (!self.connected && self.ytActive && ![self ytStopSync]) return;
    self.connected ? [self stopVPN] : [self startVPN];
}

- (void)startVPN {
    if (!self.proxyTags.count) {
        [self setStatus:@"⚠  Сначала добавьте ключи" color:rkOrange]; return;
    }
    NSString *tag = self.dropdown.titleOfSelectedItem ?: @"";
    NSDictionary *outbound = nil;
    for (NSDictionary *o in self.proxyOutbounds)
        if ([o[@"tag"] isEqualToString:tag]) { outbound = o; break; }
    if (!outbound) return;

    // FIX (roadmap.md #2.2): neither parseVless: nor parsedJSON: guarantee
    // a usable server/server_port — a malformed vless:// link can leave
    // server as an empty string, and a raw JSON subscription isn't
    // validated beyond having a type/tag at all. Without this check, a bad
    // outbound still reaches config.json and the privileged sing-box
    // launch, wasting an admin password prompt on a config that was
    // always going to fail. isKindOfClass: checks guard against a
    // malformed subscription putting an unexpected JSON type (e.g. an
    // array) in server_port's slot, which would crash on intValue.
    NSString *server = [outbound[@"server"] isKindOfClass:[NSString class]]
        ? [outbound[@"server"] stringByTrimmingCharactersInSet:
           [NSCharacterSet whitespaceAndNewlineCharacterSet]]
        : nil;
    id portRaw = outbound[@"server_port"];
    BOOL portTypeOK = [portRaw isKindOfClass:[NSNumber class]]
                    || [portRaw isKindOfClass:[NSString class]];
    NSInteger port = portTypeOK ? [portRaw integerValue] : 0;

    if (!server.length || port < 1 || port > 65535) {
        [self setStatus:@"Некорректные данные сервера" color:rkRed];
        return;
    }

    // FIX (roadmap.md #2.6): see note above OLD_STARTVPN_HEAD in the patch
    // script for why this check exists and what it prevents.
    NSString *singBoxBin = [self.cores activeCorePath];   // v0.14.0: bundled, or the updated core
    if (!singBoxBin || ![[NSFileManager defaultManager] fileExistsAtPath:singBoxBin]) {
        [self setStatus:@"sing-box не найден в приложении" color:rkRed];
        return;
    }

    // v0.17.0: the RU profile reads its rule sets from the app bundle (build.yml puts them in Resources/ru).
    // A build without them must say so, not start a VPN that cannot route.
    BOOL ruProfile = [self ruOn];
    NSString *ruDir = [RURouting bundledRulesDirectory];
    if (ruProfile && [RURouting missingRuleFileInDirectory:ruDir]) {
        [self setStatus:@"⚠  Правила RU не найдены в приложении — снимите галочку RU" color:rkRed];
        return;
    }

    [self setStatus:@"Запуск..." color:rkSub];

    NSDictionary *cfg = @{
        @"log": @{@"level": @"warn"},
        @"inbounds": @[
            @{@"type":@"mixed",@"tag":@"mixed",
              @"listen":@"127.0.0.1",@"listen_port":@(kMixedPort)},
            @{@"type":@"socks",@"tag":@"socks",
              @"listen":@"127.0.0.1",@"listen_port":@(kSOCKSPort)},
            @{@"type":@"socks",@"tag":@"tg",
              @"listen":@"127.0.0.1",@"listen_port":@(kTGPort)}
        ],
        @"outbounds": @[outbound, @{@"type":@"direct",@"tag":@"direct"}],
        @"route": @{
            @"rules": @[
                @{@"ip_cidr":       @[@"127.0.0.0/8",@"192.168.0.0/16",
                                      @"10.0.0.0/8",@"172.16.0.0/12"],
                  @"outbound":@"direct"},
                @{@"domain_suffix": @[@"apple.com",@"icloud.com"],
                  @"outbound":@"direct"},
                @{@"domain_suffix": @[@".ru",@".рф"],
                  @"outbound":@"direct"}
            ],
            @"final": tag
        }
    };

    // v0.17.0: the RU profile changes the routing and the DNS block; v0.19.0: the dial to the VPN server goes
    // through the DPI hop (RKNet). The config is written (and checked by sing-box itself unless it is the
    // plain one) before root is asked for. Inbounds, ports and the log level above are the same for every
    // profile.
    NSString *bad = nil, *hopNote = nil;
    BOOL hopOff = NO;
    BOOL hop = [RKNet hopWantedAfterLog:self.logPath autoDisabled:&hopOff];
    if (hopOff) hopNote = @"обход DPI выключен: подмена пакетов не удалась (см. Логи)";
    if (![self prepareConfig:cfg tag:tag core:singBoxBin ru:ruProfile ruDir:ruDir hop:hop note:&hopNote error:&bad]) {
        [self setStatus:[NSString stringWithFormat:@"⚠  Конфиг не прошёл проверку: %@", bad ?: @"ошибка"] color:rkRed];
        return;
    }

    if (hopNote.length) [self setStatus:[@"Запуск... · " stringByAppendingString:hopNote] color:rkOrange];

    // FIX (roadmap.md #2.3): config.json holds the VLESS UUID and Reality
    // key material for every saved server. writeToFile:atomically: creates
    // a fresh temp file under the hood and rename()s it into place — its
    // permissions come from the process umask (typically 644, world-
    // readable), not from any prior version of this file. Since this write
    // happens on every connect, not just once, the permissions would
    // reset to the umask default every time without this. sing-box itself
    // reads this file as root (via the privileged shell call below), and
    // root bypasses POSIX permission checks entirely — 0600 only blocks
    // *other local user accounts* on a shared Mac from reading it.
    [[NSFileManager defaultManager] setAttributes:@{NSFilePosixPermissions: @0600}
                                      ofItemAtPath:self.configPath
                                             error:nil];

    NSString *bin   = singBoxBin;  // already resolved & validated above
    NSString *iface = self.cachedIface;

    // FIX (macOS 10.13 + 12.x): removed `nohup`.
    // nohup on macOS 12 fails with ENOTTY when there is no controlling terminal
    // (AppleScript's "do shell script" provides none). The `&` operator alone is
    // sufficient — sing-box is reparented to launchd when the parent shell exits.
    NSString *sh = [NSString stringWithFormat:
        @"killall -9 sing-box 2>/dev/null||true;"
        @"sleep 0.3;"
        @"networksetup -setwebproxy '%@' 127.0.0.1 %ld;"
        @"networksetup -setsecurewebproxy '%@' 127.0.0.1 %ld;"
        @"networksetup -setsocksfirewallproxy '%@' 127.0.0.1 %ld;"
        @"'%@' run -c '%@' > '%@' 2>&1 & echo $!",
        [self esc:iface],(long)kMixedPort,
        [self esc:iface],(long)kMixedPort,
        [self esc:iface],(long)kSOCKSPort,
        [self esc:bin],[self esc:self.configPath],[self esc:self.logPath]];

    // v0.15.0: the config and the proxy/launch recipe above are unchanged; only HOW root is obtained
    // changed (session helper first, the old per-step prompt as the fallback).
    NSString *pidStr = nil; BOOL cancelled = NO;
    BOOL ran = [self rootRun:@[@"core-start", iface ?: @"", [@(kMixedPort) stringValue], [@(kSOCKSPort) stringValue],
                               bin, self.configPath, self.logPath]
                      legacy:sh prompt:@"Raketa: запуск VPN" out:&pidStr cancelled:&cancelled];
    if (!ran) {
        [self setStatus:@"Отменено" color:rkSub];
        // A cancelled prompt ran nothing, so there is nothing to reset; resetting would only ask for the
        // password a second time (ytLaunchCore has always skipped it).
        if (!cancelled) [self forceProxyOff];
        return;
    }

    self.corePID = (pid_t)[pidStr intValue];

    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        if ([self coreAlive]) { [self uiConnected:YES]; [self startWatchdog]; }
        else { [self setStatus:@"⚠  Ядро не запустилось — Логи" color:rkRed];
               [self forceProxyOff]; }
    });
}

- (BOOL)stopVPN {
    if (self.stopping) return YES;
    self.stopping = YES;
    [self.watchdog invalidate]; self.watchdog = nil; self.corePID = 0;
    NSString *iface = self.cachedIface;
    NSString *sh = [NSString stringWithFormat:
        @"killall -9 sing-box 2>/dev/null||true;"
        @"networksetup -setwebproxystate '%@' off;"
        @"networksetup -setsecurewebproxystate '%@' off;"
        @"networksetup -setsocksfirewallproxystate '%@' off",
        [self esc:iface],[self esc:iface],[self esc:iface]];
    BOOL ran = [self rootRun:@[@"core-stop", iface ?: @""] legacy:sh prompt:@"Raketa: отключение"
                         out:nil cancelled:NULL];
    self.stopping = NO;
    if (!ran) { [self setStatus:@"Ошибка сброса" color:rkRed]; return NO; }
    [self uiConnected:NO]; return YES;
}

- (void)forceProxyOff {
    NSString *iface = self.cachedIface ?: [self detectIface];
    NSString *sh = [NSString stringWithFormat:
        @"networksetup -setwebproxystate '%@' off;"
        @"networksetup -setsecurewebproxystate '%@' off;"
        @"networksetup -setsocksfirewallproxystate '%@' off",
        [self esc:iface],[self esc:iface],[self esc:iface]];
    [self rootRun:@[@"proxy-off", iface ?: @""] legacy:sh prompt:@"Raketa: сброс прокси"
              out:nil cancelled:NULL];
}

// =============================================================================
#pragma mark - One password per session (v0.15.0)
// =============================================================================
// Every privileged step goes through here. First choice: the root session helper (RKRoot, the bundled
// rkhelper.sh), which asks for the password ONCE per app session; afterwards switching VPN <-> YouTube,
// disconnecting and quitting are silent. If the session cannot be used (turned off with
// `defaults write com.samurai.raketa RKSessionAuth -bool NO`, helper missing or it refused the arguments)
// the very same step runs exactly as in v0.14.2: its own `do shell script ... with administrator
// privileges`. `verb` is the helper's wire form of the step, `sh` the legacy shell recipe for it.
// Returns YES if the step ran; NO if it did not (`*cancelled` separates a cancelled prompt from a failure).
- (BOOL)rootRun:(NSArray<NSString *> *)verb legacy:(NSString *)sh prompt:(NSString *)prompt
            out:(NSString **)out cancelled:(BOOL *)cancelled {
    if (out) *out = nil;
    if (cancelled) *cancelled = NO;
    NSString *reply = nil;
    RKRootStatus st = [self.root run:verb reply:&reply];
    if (st == RKRootOK)        { if (out) *out = reply; return YES; }
    if (st == RKRootCancelled) { if (cancelled) *cancelled = YES; return NO; }

    NSString *scpt = [NSString stringWithFormat:@"do shell script \"%@\" with administrator privileges%@",
        [sh stringByReplacingOccurrencesOfString:@"\"" withString:@"\\\""],
        prompt.length ? [NSString stringWithFormat:@" with prompt \"%@\"", prompt] : @""];
    NSDictionary *err = nil;
    NSAppleEventDescriptor *res = [[[NSAppleScript alloc] initWithSource:scpt] executeAndReturnError:&err];
    if (err) { if (cancelled) *cancelled = ([err[NSAppleScriptErrorNumber] integerValue] == -128); return NO; }
    if (out) *out = [res stringValue];
    return YES;
}

// =============================================================================
#pragma mark - Theme (v0.13.0): light / dark follows the system
// =============================================================================
// Why a recolor pass instead of dynamic colors: layer colors are CGColor
// snapshots, and NSColor dynamic providers need macOS 10.15 while the primary
// target is 10.13. So the palette is two plain tables; on a system theme change
// every view that still carries an *old palette* color is mapped to the
// matching *new palette* color (rkRecolor:). Nothing polls: the only trigger
// is the system's AppleInterfaceThemeChangedNotification (plus a cheap check
// in viewWillAppear as a safety net).
//
// Why root.appearance is set explicitly: bordered system controls (the
// server dropdown) take their look from the view's appearance. Without this a
// light palette on a dark system got white text on a light button — the
// "transparent font" in the bottom row. Now palette and appearance always agree.

+ (BOOL)systemIsDark { return rkSystemIsDark(); }
+ (NSAppearance *)appearanceForDark:(BOOL)dark { return rkAppearanceFor(dark); }

- (void)themeChanged:(NSNotification *)n {
    // The system flips its flags a moment after posting the notification.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{ [self applyThemeNow]; });
}

- (void)viewWillAppear {
    [super viewWillAppear];
    [self applyThemeNow];
    [self applyHairlineFor:self.view.window.screen];
}

// v0.15.3: 1 device pixel for the screen the popover opens on; only layers that already carry a hairline
// (borderWidth 0...1) are touched.
- (void)applyHairlineFor:(NSScreen *)screen {
    CGFloat hv = rkHairFor(screen ?: [NSScreen mainScreen]);
    if (fabs(hv - rkHair) < 0.001) return;
    rkHair = hv;
    [self rkHairlines:self.view];
}
- (void)rkHairlines:(NSView *)view {
    CALayer *l = view.layer;
    if (l && l.borderWidth > 0 && l.borderWidth <= 1.0) l.borderWidth = rkHair;
    for (NSView *s in view.subviews) [self rkHairlines:s];
}

// v0.15.3: the custom buttons are layer-drawn capsules. The system focus ring is a RECTANGLE in the
// system accent colour (green for a person who picked a green accent) drawn around the frame, not the
// capsule - the "wrongly highlighted button". They are mouse-driven; no ring.
- (void)rkNoFocusRings:(NSView *)view {
    if ([view isKindOfClass:[NSButton class]]) view.focusRingType = NSFocusRingTypeNone;
    for (NSView *s in view.subviews) [self rkNoFocusRings:s];
}

- (void)applyThemeNow {
    BOOL dark = rkSystemIsDark();
    if (dark == sDark) return;
    rkSetPalette(dark);
    if (!self.isViewLoaded) return;
    self.view.appearance = rkAppearanceFor(dark);
    [self rkRecolor:self.view];
    [self renderConnectButton];
    [self.view setNeedsDisplay:YES];
}

- (void)rkRecolor:(NSView *)v {
    CALayer *l = v.layer;
    if (l) {
        NSColor *m = rkMapCG(l.backgroundColor); if (m) l.backgroundColor = m.CGColor;
        m = rkMapCG(l.borderColor);              if (m) l.borderColor     = m.CGColor;
    }
    if ([v isKindOfClass:[NSTextField class]]) {
        NSTextField *t = (NSTextField *)v;
        BOOL ch = NO;
        NSAttributedString *a = rkRemapAttr(t.attributedStringValue, &ch);
        if (ch) {
            NSTextAlignment al = t.alignment;         // the attributed-string setter resets it
            t.attributedStringValue = a;
            t.alignment = al;
        }
    } else if ([v isKindOfClass:[NSButton class]] && ![v isKindOfClass:[NSPopUpButton class]]) {
        NSButton *b = (NSButton *)v;
        BOOL ch = NO;
        NSAttributedString *a = rkRemapAttr(b.attributedTitle, &ch);
        if (ch) b.attributedTitle = a;
        // The paper plane is an image with the colour baked in: redraw it in the new palette.
        if (b == self.tgIconBtn) b.image = RKPaperPlaneImage(rkText);
    }
    for (NSView *s in v.subviews) [self rkRecolor:s];
}

// Bottom-row / Telegram-panel buttons. Same recipe as ↻ and «Добавить ключи»
// (gotcha #9: bordered=NO + CALayer + attributedTitle), so they look the same
// on every macOS and in both themes. System bezels took their text colour from
// the appearance and could end up invisible on the palette background.
- (void)styleBtn:(NSButton *)b size:(CGFloat)sz primary:(BOOL)p {
    NSString *t = b.attributedTitle.length ? b.attributedTitle.string : b.title;
    NSMutableParagraphStyle *ps = [[NSMutableParagraphStyle alloc] init];
    ps.alignment = NSTextAlignmentCenter;
    b.attributedTitle = [[NSAttributedString alloc] initWithString:t ?: @"" attributes:@{
        NSFontAttributeName:            [NSFont systemFontOfSize:sz weight:NSFontWeightMedium],
        NSForegroundColorAttributeName: rkText,
        NSParagraphStyleAttributeName:  ps }];
    b.bordered   = NO;
    b.wantsLayer = YES;
    RKRound(b.layer, b.frame.size.height / 2.0);      // v0.14.1: capsule, whatever the height
    b.layer.borderWidth     = rkHair;
    b.layer.borderColor     = (p ? rkAccent : rkBorder).CGColor;
    b.layer.backgroundColor = (p ? rkTintAccent : rkBtn).CGColor;
}

// =============================================================================
#pragma mark - Quick actions (right-click menu of the menu-bar item, v0.13.0)
// =============================================================================
// Used by AppDelegate. None of these touch the VPN code path: they call the
// same toggle / ytToggle entry points the buttons use.

- (BOOL)vpnOn           { return self.isViewLoaded && self.connected; }
- (BOOL)youtubeOn       { return self.isViewLoaded && self.ytActive; }
- (BOOL)quickBusy       { return self.isViewLoaded && (self.ytBusy || self.dpi.searching); }
- (BOOL)youtubeAvailable{ return self.isViewLoaded ? self.dpi.available : YES; }
- (BOOL)hasServers      { return self.isViewLoaded && self.proxyTags.count > 0; }

// `needsPerson` runs when the action cannot proceed without the person (no keys yet),
// so the caller can open the window instead of failing silently. If the UI was never
// opened, loading it also starts the asynchronous read of the saved servers; wait a
// moment for that before deciding.
- (void)quickConnectVPNWithFallback:(void (^)(void))needsPerson {
    BOOL wasLoaded = self.isViewLoaded;
    (void)self.view;                                 // load the UI + state if needed
    void (^go)(void) = ^{
        if (self.connected) return;
        if (self.ytBusy || self.proxyTags.count == 0) { if (needsPerson) needsPerson(); return; }
        [self toggle];
    };
    if (wasLoaded) go();
    else dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.7 * NSEC_PER_SEC)),
                        dispatch_get_main_queue(), go);
}
- (void)quickDisconnectVPN {
    if (self.isViewLoaded && self.connected) [self toggle];
}
- (void)quickToggleYouTube {
    (void)self.view;
    [self ytToggle];
}
- (void)quickSpeedUp {                          // v0.15.0
    (void)self.view;
    [self speedUp];
}
- (void)quickRestoreAnimations {               // v0.15.0
    (void)self.view;
    [self setStatus:[self.tuner restoreAnimations]
                        ? @"Анимации возвращены (Finder — после перезапуска)" : @"Анимации и так не менялись"
              color:rkSub];
}
- (void)quickQuit {
    if (self.isViewLoaded) [self quit]; else [NSApp terminate:nil];
}

// =============================================================================
#pragma mark - «RU» routing profile (v0.17.0)
// =============================================================================
// Two ticks under the connect button. «RU» swaps the VPN's routing and DNS (RURouting.m builds both);
// «Яндекс DNS» picks who resolves the names that go direct and is live only while «RU» is ticked.
// Both are read at connect time (startVPN), so a change while the VPN is on reconnects it the same way a
// server change does (the root helper keeps the password for the session, so there is no new prompt).
- (BOOL)ruOn       { return [[NSUserDefaults standardUserDefaults] boolForKey:kRUKey]; }
- (BOOL)yandexDNSOn{ return [[NSUserDefaults standardUserDefaults] boolForKey:kYandexKey]; }

- (NSButton *)profileBox:(NSString *)title on:(BOOL)on frame:(NSRect)f action:(SEL)a tip:(NSString *)tip {
    NSButton *b = [[NSButton alloc] initWithFrame:f];
    [b setButtonType:NSButtonTypeSwitch];
    // gotcha #8: a title colour on 10.13 is only reliable through attributedTitle (rkRecolor: remaps it on a theme change)
    b.attributedTitle = [[NSAttributedString alloc] initWithString:title attributes:@{
        NSFontAttributeName:            [NSFont systemFontOfSize:12 weight:NSFontWeightMedium],
        NSForegroundColorAttributeName: rkText }];
    b.state   = on ? NSOnState : NSOffState;
    b.target  = self;
    b.action  = a;
    b.toolTip = tip;
    return b;
}

- (void)buildProfileRow:(NSView *)root {
    self.ruBox = [self profileBox:@"RU" on:[self ruOn]
                            frame:[self rx:kPAD top:RKTopChk w:56 h:RKChkH]
                           action:@selector(ruToggled:)
                              tip:@"Российские банки и сервисы — напрямую, остальное — через VPN. "
                                  @"Реклама и торренты блокируются. Списки RoscomVPN встроены в приложение."];
    [root addSubview:self.ruBox];
    self.ydnsBox = [self profileBox:@"Яндекс DNS" on:[self yandexDNSOn]
                              frame:[self rx:kPAD + 56 top:RKTopChk w:112 h:RKChkH]
                             action:@selector(ydnsToggled:)
                                tip:@"Российские адреса и сам VPN-сервер ищет Яндекс DNS (DoH, напрямую). "
                                    @"Без галочки — системный DNS. Только вместе с «RU»."];
    [root addSubview:self.ydnsBox];
    [self profileUIRender];
}
- (void)profileUIRender {
    if (!self.ydnsBox) return;
    BOOL ru = self.ruBox.state == NSOnState;
    self.ydnsBox.enabled    = ru;
    self.ydnsBox.alphaValue = ru ? 1.0 : 0.45;
}
- (void)ruToggled:(id)sender {
    BOOL on = self.ruBox.state == NSOnState;
    [[NSUserDefaults standardUserDefaults] setBool:on forKey:kRUKey];
    [[NSUserDefaults standardUserDefaults] synchronize];
    [self profileUIRender];
    [self profileChanged:on ? @"Профиль RU включён" : @"Профиль RU выключен"];
}
- (void)ydnsToggled:(id)sender {
    BOOL on = self.ydnsBox.state == NSOnState;
    [[NSUserDefaults standardUserDefaults] setBool:on forKey:kYandexKey];
    [[NSUserDefaults standardUserDefaults] synchronize];
    [self profileChanged:on ? @"Яндекс DNS включён" : @"Яндекс DNS выключен"];
}
// Disconnected: only say what changed (the next connect uses it). Connected: reconnect, like serverChanged.
// Yandex DNS without RU changes nothing, so it does not reconnect.
- (void)profileChanged:(NSString *)msg {
    if (!self.connected) { [self setStatus:msg color:rkSub]; return; }
    if (self.ruBox.state != NSOnState && [msg hasPrefix:@"Яндекс"]) return;
    if ([self stopVPN])
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.4*NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{ [self startVPN]; });
}

// Builds this connect's config from the plain one: the RU profile swaps in its route + dns; the DPI hop (RKNet,
// v0.19.0) sends the dial to the VPN server through a local inbound that fakes and fragments the first TLS
// hello; then the config is written. Whenever it is not the plain config, sing-box checks it (as the user) before
// root is asked for, so a bad rule set or an option the core does not know shows up as a status line instead of a
// launch that was going to fail after the password. A core that refuses the hop's options (an older, updated core)
// gets the config again without the hop: the hop must never be the reason the VPN does not start.
- (BOOL)prepareConfig:(NSDictionary *)cfg tag:(NSString *)tag core:(NSString *)core ru:(BOOL)ru ruDir:(NSString *)ruDir
                  hop:(BOOL)hop note:(NSString **)note error:(NSString **)err {
    BOOL wantHop = hop;
    for (int pass = 0; pass < 2; pass++) {
        NSMutableDictionary *m = [cfg mutableCopy];
        if (ru) {
            m[@"route"] = [RURouting routeForProxyTag:tag rulesDirectory:ruDir];
            m[@"dns"]   = [RURouting dnsForProxyTag:tag yandex:[self yandexDNSOn]];
        }
        BOOL used = wantHop && [RKNet applyDPIHopToConfig:m proxyTag:tag];
        NSData *data = [NSJSONSerialization dataWithJSONObject:m options:0 error:nil];
        if (!data) { *err = @"не удалось собрать конфиг"; return NO; }
        [data writeToFile:self.configPath atomically:YES];

        NSString *refused = (ru || used) ? [RKNet preflightConfigAtPath:self.configPath core:core] : nil;
        if (refused && used) {
            if (note) *note = @"ядро не принимает обход DPI, запуск без него";
            wantHop = NO;
            continue;
        }
        if (refused) { *err = refused; return NO; }
        return YES;
    }
    return NO;
}

// =============================================================================
#pragma mark - «Ускориться» (v0.15.0)
// =============================================================================
// One button above the YouTube row. Nothing here needs root, so it never asks for the password.
// What it does is MaintenanceEngine's job (old caches/logs -> Trash, own Trash folders purged after a
// week, animations turned down); this section is only the button, the one-time consent and the report.
// No timer: the work starts on the click and ends with a status line.
- (MaintenanceEngine *)tuner {                  // created on first use: the menu may ask before the UI is loaded
    if (!self.tune) self.tune = [[MaintenanceEngine alloc] init];
    return self.tune;
}
- (BOOL)animationsTweaked { return self.tuner.animationsTweaked; }

- (void)buildSpeedRow:(NSView *)root {
    self.speedBtn = [[NSButton alloc] initWithFrame:[self rx:kPAD top:kSpeedTop w:kW-kPAD*2 h:RKCtlH]];
    self.speedBtn.bordered   = NO;
    self.speedBtn.wantsLayer = YES;
    RKRound(self.speedBtn.layer, kRadCtl);
    self.speedBtn.layer.borderWidth = rkHair;
    self.speedBtn.target = self;
    self.speedBtn.action = @selector(speedUp);
    [root addSubview:self.speedBtn];
    [self speedUIRender];
}
- (void)speedUIRender {
    if (!self.speedBtn) return;
    BOOL busy = self.speedBusy;
    [self ytSetTitle:(busy ? @"…  Ускоряю" : @"✦  Ускориться") on:self.speedBtn size:13 color:rkText];
    self.speedBtn.layer.borderColor     = rkBorder.CGColor;
    self.speedBtn.layer.backgroundColor = rkBtn.CGColor;
    self.speedBtn.enabled    = !busy;
    self.speedBtn.alphaValue = busy ? 0.45 : 1.0;
    self.speedBtn.toolTip = @"Кэши старше 30 дней и логи старше 90 дней — в Корзину, анимации macOS приглушить. "
                            @"Пароль не нужен.";
}

- (void)speedUp {
    if (self.speedBusy) return;
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    if (![ud boolForKey:@"RKSpeedConsent"]) {
        // Shown once: the first click moves files, so the person says yes to exactly what happens.
        NSAlert *a = [[NSAlert alloc] init];
        a.messageText = @"Ускориться";
        a.informativeText =
            @"Raketa перенесёт в Корзину старые кэши (старше 30 дней) и логи (старше 90 дней) из папки "
            @"«Библиотека» вашего пользователя — их можно вернуть из Корзины. Через неделю Raketa удалит "
            @"из Корзины только свои папки (MacMaintenance-…), остальное в Корзине она не трогает. "
            @"Ещё приглушит анимации окон, Dock и Finder — на старом Mac это заметно; вернуть можно "
            @"правым кликом по значку ракеты. Пароль не нужен.";
        [a addButtonWithTitle:@"Ускориться"];
        [a addButtonWithTitle:@"Отмена"];
        [NSApp activateIgnoringOtherApps:YES];
        if ([a runModal] != NSAlertFirstButtonReturn) return;
        [ud setBool:YES forKey:@"RKSpeedConsent"];
    }
    self.speedBusy = YES;
    [self speedUIRender];
    [self setStatus:@"Ускоряю: чищу кэши и логи..." color:rkSub];
    [self.tuner runWithCompletion:^(RKTuneReport *r) {
        self.speedBusy = NO;
        [self speedUIRender];
        if (r.trashFailed) {
            [self setStatus:@"⚠  Корзина недоступна — файлы лежат в папке Raketa" color:rkOrange];
            return;
        }
        NSString *(^sz)(unsigned long long) = ^NSString *(unsigned long long b) {
            return [NSByteCountFormatter stringFromByteCount:(long long)b
                                                  countStyle:NSByteCountFormatterCountStyleFile];
        };
        NSMutableArray *parts = [NSMutableArray array];
        // The label shows ~40 characters (the tooltip has the whole line), so the most useful part goes first.
        if (r.movedFiles > 0)     [parts addObject:[NSString stringWithFormat:@"в Корзине %@", sz(r.movedBytes)]];
        if (r.animationsChanged)  [parts addObject:@"анимации выкл."];
        if (r.purgedBytes > 0)    [parts addObject:[NSString stringWithFormat:@"освобождено %@", sz(r.purgedBytes)]];
        NSString *msg;
        if (parts.count) msg = [@"Готово · " stringByAppendingString:[parts componentsJoinedByString:@" · "]];
        else if (r.freeBytes >= 0)
            msg = [NSString stringWithFormat:@"Уже чисто · свободно %@", sz((unsigned long long)r.freeBytes)];
        else msg = @"Уже чисто — делать нечего";
        [self setStatus:msg color:rkGreen];
    }];
}

// =============================================================================
#pragma mark - YouTube / DPI bypass  (v0.12.0)
// =============================================================================
// Design rules for this section:
//  * The VPN code path (startVPN / stopVPN / config generation) is NOT modified.
//    This section only *reuses* stopVPN as the privileged teardown (kill the
//    core + system proxy off) and the existing watchdog.
//  * YouTube mode and VPN are mutually exclusive at the system-proxy level:
//    only one sing-box owns ports 10808/10809 at a time. toggle() tears YouTube
//    mode down first when the person presses ВКЛ.
//  * Switching strategy while YouTube mode is on restarts only ciadpi (a
//    user-level process) — no sing-box restart, no password prompt.
//  * No timers added here. Search runs only when the person asks for it.

- (NSButton *)ytIconBtn:(NSString *)glyph tip:(NSString *)tip action:(SEL)a frame:(NSRect)r {
    NSButton *b = [[NSButton alloc] initWithFrame:r];
    // Same recipe as refreshIconBtn: attributedTitle + bordered=NO renders the
    // glyph reliably at small sizes on macOS 10.13.
    [self ytSetTitle:glyph on:b size:15 color:rkSub];
    b.bordered   = NO;
    b.wantsLayer = YES;
    RKRound(b.layer, r.size.height / 2.0);            // v0.14.1: capsule (a circle for the square icons)
    b.layer.borderWidth     = rkHair;
    b.layer.borderColor     = rkBorder.CGColor;
    b.layer.backgroundColor = rkBtn.CGColor;
    b.toolTip = tip;
    b.target  = self;
    b.action  = a;
    return b;
}

- (void)ytSetTitle:(NSString *)t on:(NSButton *)b size:(CGFloat)sz color:(NSColor *)c {
    NSMutableParagraphStyle *ps = [[NSMutableParagraphStyle alloc] init];
    ps.alignment = NSTextAlignmentCenter;
    b.attributedTitle = [[NSAttributedString alloc] initWithString:t attributes:@{
        NSFontAttributeName:            [NSFont systemFontOfSize:sz weight:NSFontWeightMedium],
        NSForegroundColorAttributeName: c,
        NSParagraphStyleAttributeName:  ps }];
}

// Row (RKTopYTRow = 315–343): [🔍 (28)] [▶ Смотреть YouTube (188)] [▾ (28)]
- (void)buildYouTubeRow:(NSView *)root {
    [root addSubview:[self sectionLbl:@"YouTube" top:kYTTop]];
    self.ytCaption = [self lbl:@"" font:[NSFont systemFontOfSize:11] color:rkSub
                         frame:[self rx:kW-kPAD-RKYTCapW top:kYTTop w:RKYTCapW h:RKLblH]];
    self.ytCaption.alignment = NSTextAlignmentRight;
    [self rkTail:self.ytCaption];
    [root addSubview:self.ytCaption];

    CGFloat midX = kPAD + kRefW + RKGapX;
    CGFloat midW = kW - kPAD*2 - kRefW*2 - RKGapX*2;

    self.ytSearchBtn = [self ytIconBtn:@"🔍" tip:@"Обновить список стратегий и найти лучшие для этой сети"
                                action:@selector(ytSearchClicked)
                                 frame:[self rx:kPAD top:RKTopYTRow w:kRefW h:RKCtlH]];
    [root addSubview:self.ytSearchBtn];

    self.ytBtn = [[NSButton alloc] initWithFrame:[self rx:midX top:RKTopYTRow w:midW h:RKCtlH]];
    self.ytBtn.bordered   = NO;
    self.ytBtn.wantsLayer = YES;
    RKRound(self.ytBtn.layer, kRadCtl);
    self.ytBtn.layer.borderWidth  = rkHair;
    self.ytBtn.target = self;
    self.ytBtn.action = @selector(ytToggle);
    [root addSubview:self.ytBtn];

    self.ytListBtn = [self ytIconBtn:@"▾" tip:@"Стратегии для YouTube: лучшие и выбор вручную"
                              action:@selector(ytShowMenu)
                               frame:[self rx:kW-kPAD-kRefW top:RKTopYTRow w:kRefW h:RKCtlH]];
    [root addSubview:self.ytListBtn];
}

// Single place that decides what the three controls look like and whether
// they are enabled. Safe to call at any time (no-ops before the row exists).
- (void)ytUIRender {
    if (!self.ytBtn) return;
    BOOL avail  = self.dpi.available;
    BOOL search = self.dpi.searching;
    BOOL busy   = self.ytBusy;
    BOOL on     = self.ytActive;
    NSString *sel = self.dpi.selectedStrategy;
    NSInteger num = sel.length ? [self.dpi numberForStrategy:sel] : 0;
    DPIResult *res = num > 0 ? [self.dpi resultForStrategy:sel] : nil;
    // "M3": the candidate's label (v0.13.4: every candidate is a stream-cutting line for macOS)
    NSString *lab = num > 0 ? [self.dpi labelForStrategy:sel] : @"";

    NSString *cap;
    if (!avail)        cap = @"движок не найден";
    else if (num > 0)  cap = (res && res.total > 0)
                             ? [NSString stringWithFormat:@"№%@ · %ld/%ld", lab, (long)res.ok, (long)res.total]
                             : [NSString stringWithFormat:@"№%@", lab];
    else               cap = @"стратегия не выбрана";
    self.ytCaption.stringValue = cap;

    [self ytSetTitle:(on ? [NSString stringWithFormat:@"●  YouTube · №%@", lab]
                         : @"▶  Смотреть YouTube")
                  on:self.ytBtn size:13 color:(on ? rkGreen : rkText)];
    self.ytBtn.layer.borderColor = on ? rkGreen.CGColor : rkBorder.CGColor;
    self.ytBtn.layer.backgroundColor = on
        ? rkTintGreen.CGColor
        : rkBtn.CGColor;

    [self ytSetTitle:(search ? @"✕" : @"🔍") on:self.ytSearchBtn size:15 color:rkSub];

    self.ytBtn.enabled       = avail && !self.connected && !busy && !search;
    self.ytSearchBtn.enabled = avail && !busy;
    self.ytListBtn.enabled   = avail && !busy && !search;
    self.ytBtn.alphaValue       = self.ytBtn.enabled       ? 1.0 : 0.45;
    self.ytSearchBtn.alphaValue = self.ytSearchBtn.enabled ? 1.0 : 0.45;
    self.ytListBtn.alphaValue   = self.ytListBtn.enabled   ? 1.0 : 0.45;
    self.ytSearchBtn.toolTip = search ? @"Остановить поиск"
                                      : @"Обновить список стратегий и найти лучшие для этой сети";
    self.ytBtn.toolTip = self.connected
        ? @"Выключите VPN: при включённом VPN YouTube уже идёт через него"
        : (on ? @"Выключить обход DPI для YouTube" : @"Включить обход DPI для YouTube");
}

- (void)ytToggle {
    if (self.ytBusy || self.dpi.searching) return;
    if (self.ytActive) [self ytStop]; else [self ytStart];
}

- (void)ytStart {
    if (self.connected) {
        [self setStatus:@"⚠  Выключите VPN — YouTube уже идёт через него" color:rkOrange]; return;
    }
    if (!self.dpi.available) { [self setStatus:@"DPI-движок не найден в приложении" color:rkRed]; return; }

    // Use the person's choice if it is still in the list; otherwise the best
    // result of the last search.
    NSString *s = self.dpi.selectedStrategy;
    if (!s.length || [self.dpi numberForStrategy:s] == 0) {
        s = [[self.dpi topResults:1] firstObject].strategy;
        if (s.length) self.dpi.selectedStrategy = s;
    }
    if (!s.length) {
        // Never searched on this machine: search first, then start by itself.
        self.ytStartAfterSearch = YES;
        [self ytRunSearch];
        return;
    }
    self.ytBusy = YES;
    [self ytUIRender];
    [self setStatus:@"Запуск обхода DPI..." color:rkSub];
    [self.dpi startProxyWithStrategy:s completion:^(BOOL ok, NSString *err) {
        if (!ok) {
            self.ytBusy = NO;
            [self setStatus:[NSString stringWithFormat:@"⚠  %@", err ?: @"ошибка запуска"] color:rkRed];
            [self ytUIRender];
            return;
        }
        [self ytLaunchCore];
    }];
}

// Second half of the start: sing-box with the YouTube-only config. Mirrors the
// privileged launch block of startVPN (same shell recipe, same prompt flow) but
// is kept separate on purpose so startVPN stays byte-for-byte untouched.
- (void)ytLaunchCore {
    NSString *bin = [self.cores activeCorePath];          // v0.14.0: bundled, or the updated core
    if (!bin || ![[NSFileManager defaultManager] fileExistsAtPath:bin]) {
        [self.dpi stopProxy]; self.ytBusy = NO;
        [self setStatus:@"sing-box не найден в приложении" color:rkRed]; [self ytUIRender]; return;
    }
    NSDictionary *cfg = [self.dpi youtubeOnlyConfigWithInbounds:@[
        @{@"type":@"mixed",@"tag":@"mixed",
          @"listen":@"127.0.0.1",@"listen_port":@(kMixedPort)},
        @{@"type":@"socks",@"tag":@"socks",
          @"listen":@"127.0.0.1",@"listen_port":@(kSOCKSPort)}]];
    NSData *cfgData = [NSJSONSerialization dataWithJSONObject:cfg options:0 error:nil];
    if (!cfgData || ![cfgData writeToFile:self.ytConfigPath atomically:YES]) {
        [self.dpi stopProxy]; self.ytBusy = NO;
        [self setStatus:@"Ошибка конфига" color:rkRed]; [self ytUIRender]; return;
    }

    NSString *iface = self.cachedIface;
    NSString *sh = [NSString stringWithFormat:
        @"killall -9 sing-box 2>/dev/null||true;"
        @"sleep 0.3;"
        @"networksetup -setwebproxy '%@' 127.0.0.1 %ld;"
        @"networksetup -setsecurewebproxy '%@' 127.0.0.1 %ld;"
        @"networksetup -setsocksfirewallproxy '%@' 127.0.0.1 %ld;"
        @"'%@' run -c '%@' > '%@' 2>&1 & echo $!",
        [self esc:iface],(long)kMixedPort,
        [self esc:iface],(long)kMixedPort,
        [self esc:iface],(long)kSOCKSPort,
        [self esc:bin],[self esc:self.ytConfigPath],[self esc:self.logPath]];
    NSString *pidStr = nil; BOOL cancelled = NO;
    BOOL ran = [self rootRun:@[@"core-start", iface ?: @"", [@(kMixedPort) stringValue], [@(kSOCKSPort) stringValue],
                               bin, self.ytConfigPath, self.logPath]
                      legacy:sh prompt:@"Raketa: запуск YouTube" out:&pidStr cancelled:&cancelled];
    if (!ran) {
        [self.dpi stopProxy]; self.ytBusy = NO;
        [self setStatus:@"Отменено" color:rkSub];
        // A cancelled password prompt ran nothing, so there is nothing to reset (and a second
        // prompt would just be noise).
        if (!cancelled) [self forceProxyOff];
        [self ytUIRender];
        return;
    }
    self.corePID = (pid_t)[pidStr intValue];

    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        self.ytBusy = NO;
        if ([self coreAlive]) {
            self.ytActive = YES;
            [self startWatchdog];
            [self setStatus:[NSString stringWithFormat:@"YouTube · обход DPI · №%@",
                [self.dpi labelForStrategy:self.dpi.selectedStrategy ?: @""]] color:rkGreen];
        } else {
            [self.dpi stopProxy];
            [self setStatus:@"⚠  Ядро не запустилось — Логи" color:rkRed];
            [self forceProxyOff];
        }
        [self ytUIRender];
    });
}

- (void)ytStop {
    self.ytBusy = YES; [self ytUIRender];
    [self ytStopSync];                 // on failure stopVPN already set the status
    self.ytBusy = NO;  [self ytUIRender];
}

// Privileged teardown (reuses stopVPN: kill core, system proxy off) + stop ciadpi.
// NO if the person cancelled the password prompt — YouTube mode then stays as it was.
- (BOOL)ytStopSync {
    if (![self stopVPN]) return NO;
    [self.dpi stopProxy];
    self.ytActive = NO;
    [self ytUIRender];
    return YES;
}

// ── Root sing-box for the DPI search (v0.14.2) ───────────────────────────────────────────────
// The "S" strategies inject raw packets, so the search needs ONE root sing-box with an inbound per
// candidate. DPIEngine is Foundation-only, so the password prompt is here, with the same AppleScript
// recipe as ytLaunchCore. No `killall`: a VPN or YouTube session may be running its own core. The
// process destroys itself after 10 minutes (only if that pid is still a sing-box) so an app that
// quits mid-search cannot leave a root SOCKS listener behind.
- (void)dpiPrivilegedStart:(NSString *)bin config:(NSString *)cfg log:(NSString *)log
                completion:(void (^)(int pid, NSString *err))cb {
    NSString *sh = [NSString stringWithFormat:
        @"'%@' run -c '%@' > '%@' 2>&1 & P=$!;"
        @"(sleep 600; case \"$(ps -p $P -o comm= 2>/dev/null)\" in *sing-box) kill $P;; esac) >/dev/null 2>&1 & echo $P",
        [self esc:bin], [self esc:cfg], [self esc:log]];
    // v0.15.0: through the session helper (verb search-start: same recipe, same 10-minute self-destruct);
    // `sh` above is the legacy fallback.
    dispatch_async(dispatch_get_main_queue(), ^{
        NSString *pidStr = nil; BOOL cancelled = NO;
        BOOL ran = [self rootRun:@[@"search-start", bin, cfg, log] legacy:sh
                          prompt:@"Raketa: проверка стратегий обхода DPI" out:&pidStr cancelled:&cancelled];
        if (!ran) {
            cb(0, cancelled ? @"password prompt cancelled" : @"root start failed");
            return;
        }
        int pid = [pidStr intValue];
        cb(pid, pid > 0 ? nil : @"no pid");
    });
}

- (void)dpiPrivilegedStop:(int)pid {
    if (pid <= 1) return;
    NSString *sh = [NSString stringWithFormat:
        @"case \"$(ps -p %d -o comm= 2>/dev/null)\" in *sing-box) kill %d;; esac", pid, pid];
    dispatch_async(dispatch_get_main_queue(), ^{
        [self rootRun:@[@"search-stop", [@(pid) stringValue]] legacy:sh prompt:nil out:nil cancelled:NULL];
    });
}

- (void)ytSearchClicked {
    if (self.dpi.searching) { [self.dpi cancelSearch]; return; }
    if (self.ytBusy) return;
    self.ytStartAfterSearch = NO;
    [self ytRunSearch];
}

// Order is fixed by design: (1) check the strategy repo for updates,
// (2) test every strategy on the current network, (3) pick the best.
- (void)ytRunSearch {
    if (!self.dpi.available || self.dpi.searching || self.ytBusy) return;
    [self setStatus:@"Проверяю обновления стратегий..." color:rkSub];
    [self.dpi searchWithProgress:^(NSString *stage, NSInteger done, NSInteger total, NSInteger best) {
        if ([stage isEqualToString:@"update"])
            [self setStatus:@"Проверяю обновления стратегий..." color:rkSub];
        else
            [self setStatus:[NSString stringWithFormat:@"Поиск стратегии · %ld/%ld · лучшая %ld",
                             (long)done, (long)total, (long)best] color:rkSub];
    } done:^(BOOL ok, NSString *summary) {
        if (ok) {
            DPIResult *best = [[self.dpi topResults:1] firstObject];
            if (best) self.dpi.selectedStrategy = best.strategy;
            [self setStatus:summary color:rkGreen];
        } else {
            [self setStatus:[NSString stringWithFormat:@"⚠  %@", summary] color:rkOrange];
        }
        BOOL again = self.ytStartAfterSearch;
        self.ytStartAfterSearch = NO;
        [self ytUIRender];
        if (again && ok) [self ytStart];
    }];
    [self ytUIRender];
}

- (NSMenuItem *)ytMenuNote:(NSString *)t {
    NSMenuItem *it = [[NSMenuItem alloc] initWithTitle:t action:NULL keyEquivalent:@""];
    it.enabled = NO;
    return it;
}

- (void)ytShowMenu {
    if (!self.dpi.available || self.ytBusy || self.dpi.searching) return;
    NSMenu *m = [[NSMenu alloc] initWithTitle:@""];
    m.autoenablesItems = NO;
    [m addItem:[self ytMenuNote:[self.dpi resultsSummary]]];
    NSString *cov = [self.dpi coverageNote];
    if (cov.length) [m addItem:[self ytMenuNote:cov]];
    NSString *dg = [self.dpi diagnosisNote];       // what the two control runs saw (v0.13.2)
    if (dg.length) [m addItem:[self ytMenuNote:dg]];
    [m addItem:[NSMenuItem separatorItem]];

    NSArray<DPIResult *> *top = [self.dpi topResults:10];
    NSString *cur = self.dpi.selectedStrategy;
    if (!top.count) [m addItem:[self ytMenuNote:@"Нет подтверждённых — выберите вручную ниже"]];
    for (DPIResult *r in top) {
        NSString *title = [NSString stringWithFormat:@"№%@    %ld/%ld    %.1f с",
                           r.label, (long)r.ok, (long)r.total, r.avgTime];
        NSMenuItem *it = [[NSMenuItem alloc] initWithTitle:title action:@selector(ytPick:) keyEquivalent:@""];
        it.target = self;
        it.representedObject = r.strategy;
        it.toolTip = r.strategy;
        it.state = [r.strategy isEqualToString:cur] ? NSOnState : NSOffState;
        [m addItem:it];
    }

    // v0.13.2: EVERY candidate can be picked by hand, tested or not. A network where
    // the search finds nothing must not be a dead end: the person tries them in the
    // browser. "—" = not tested, "0/19" = tested and failed. "M" = candidate (see DPIEngine.m).
    NSArray<DPIResult *> *all = [self.dpi allCandidates];
    [m addItem:[NSMenuItem separatorItem]];
    NSMenuItem *allIt = [[NSMenuItem alloc]
        initWithTitle:[NSString stringWithFormat:@"Все стратегии (%lu)", (unsigned long)all.count]
               action:NULL keyEquivalent:@""];
    NSMenu *sub = [[NSMenu alloc] initWithTitle:@""];
    sub.autoenablesItems = NO;
    NSString *grp = nil;                       // v0.14.2: S (sing-box) and M (ciadpi) are shown as two groups
    for (DPIResult *r in all) {
        NSString *g = [r.label hasPrefix:@"S"] ? @"Подделка ClientHello — sing-box (S)"
                                                : @"Разрезание потока — ciadpi (M)";
        if (![g isEqualToString:grp]) {
            grp = g;
            if (sub.numberOfItems) [sub addItem:[NSMenuItem separatorItem]];
            [sub addItem:[self ytMenuNote:g]];
        }
        NSString *stat = r.total > 0 ? [NSString stringWithFormat:@"%ld/%ld", (long)r.ok, (long)r.total] : @"—";
        NSMenuItem *it = [[NSMenuItem alloc]
            initWithTitle:[NSString stringWithFormat:@"№%@    %@", r.label, stat]
                   action:@selector(ytPick:) keyEquivalent:@""];
        it.target = self;
        it.representedObject = r.strategy;
        it.toolTip = r.strategy;
        it.state = [r.strategy isEqualToString:cur] ? NSOnState : NSOffState;
        [sub addItem:it];
    }
    allIt.submenu = sub;
    [m addItem:allIt];
    NSMenuItem *logIt = [[NSMenuItem alloc] initWithTitle:@"Журнал поиска…"
                                                   action:@selector(ytOpenLog:) keyEquivalent:@""];
    logIt.target = self;
    [m addItem:logIt];
    [m popUpMenuPositioningItem:nil atLocation:NSMakePoint(0, 0) inView:self.ytListBtn];

}

// Opens dpi_search.log (Console.app by default): the evidence for why a network gave no result.
- (void)ytOpenLog:(id)sender {
    NSString *p = [self.dpi searchLogPath];
    if ([[NSFileManager defaultManager] fileExistsAtPath:p]) [[NSWorkspace sharedWorkspace] openFile:p];
    else [self setStatus:@"Журнала ещё нет — запустите поиск 🔍" color:rkSub];
}

- (void)ytPick:(NSMenuItem *)it {
    NSString *s = it.representedObject;
    if (![s isKindOfClass:[NSString class]] || !s.length) return;
    NSString *oldSel = self.dpi.selectedStrategy;
    self.dpi.selectedStrategy = s;
    NSString *lab = [self.dpi labelForStrategy:s];
    [self ytUIRender];
    if (!self.ytActive) {
        [self setStatus:[NSString stringWithFormat:@"Выбрана №%@ · нажмите «Смотреть YouTube»", lab] color:rkSub];
        return;
    }
    // v0.14.2: an "S" strategy lives in sing-box's own config (route options), so going to or from
    // one restarts sing-box: stop + start, two root prompts (cached by macOS for a few minutes).
    if ([DPIEngine isSingBoxStrategy:oldSel] || [DPIEngine isSingBoxStrategy:s]) {
        [self setStatus:@"Перезапуск YouTube под эту стратегию..." color:rkSub];
        if ([self ytStopSync]) [self ytStart];
        else self.dpi.selectedStrategy = oldSel;          // the prompt was cancelled: nothing changed
        [self ytUIRender];
        return;
    }
    // Active: swap only ciadpi. sing-box keeps pointing at the same local port.
    self.ytBusy = YES; [self ytUIRender];
    [self setStatus:@"Переключаю стратегию..." color:rkSub];
    [self.dpi startProxyWithStrategy:s completion:^(BOOL ok, NSString *err) {
        self.ytBusy = NO;
        if (ok) [self setStatus:[NSString stringWithFormat:@"YouTube · обход DPI · №%@", lab] color:rkGreen];
        else    [self setStatus:[NSString stringWithFormat:@"⚠  %@", err ?: @"ошибка"] color:rkRed];
        [self ytUIRender];
    }];
}

// =============================================================================
#pragma mark - Watchdog  (kill(pid,0) — near-zero CPU cost)
// =============================================================================
- (void)startWatchdog {
    [self.watchdog invalidate];
    self.watchdog = [NSTimer scheduledTimerWithTimeInterval:12.0
        target:self selector:@selector(watchTick) userInfo:nil repeats:YES];
}
- (void)watchTick {
    dispatch_async(sTaskQ, ^{
        if ([self coreAlive]) return;
        dispatch_async(dispatch_get_main_queue(), ^{
            [self.watchdog invalidate]; self.watchdog = nil;
            self.connected = NO; [self uiConnected:NO];
            BOOL wasYT = self.ytActive;      // v0.12.0
            if (wasYT) { [self.dpi stopProxy]; self.ytActive = NO; [self ytUIRender]; }
            [self setStatus:(wasYT ? @"⚠  Ядро упало — YouTube выключен"
                                   : @"⚠  Ядро упало — нажми ВКЛ") color:rkOrange];
            if ([self isProxyOn]) [self forceProxyOff];
        });
    });
}
- (BOOL)coreAlive {
    if (self.corePID > 0) {
        if (kill(self.corePID, 0) == 0) return YES;
        self.corePID = 0;
    }
    NSTask *t = [[NSTask alloc] init];
    t.launchPath = @"/bin/sh"; t.arguments = @[@"-c", @"pgrep -x sing-box"];
    NSPipe *p = [NSPipe pipe]; t.standardOutput = p;
    [t launch]; [t waitUntilExit];
    NSString *o = [[NSString alloc]
                   initWithData:[[p fileHandleForReading] readDataToEndOfFile]
                       encoding:NSUTF8StringEncoding];
    if (o.length > 0) { self.corePID = (pid_t)[o intValue]; return YES; }
    return NO;
}

// =============================================================================
#pragma mark - Network utils
// =============================================================================
- (BOOL)isProxyOn {
    NSDictionary *px = (__bridge_transfer NSDictionary *)SCDynamicStoreCopyProxies(NULL);
    return [px[@"HTTPEnable"] boolValue]
        || [px[@"HTTPSEnable"] boolValue]
        || [px[@"SOCKSEnable"] boolValue];
}
- (NSString *)detectIface {
    NSTask *t = [[NSTask alloc] init];
    t.launchPath = @"/usr/sbin/networksetup";
    t.arguments  = @[@"-listnetworkserviceorder"];
    NSPipe *p = [NSPipe pipe]; t.standardOutput = p;
    [t launch]; [t waitUntilExit];
    NSString *o = [[NSString alloc]
                   initWithData:[[p fileHandleForReading] readDataToEndOfFile]
                       encoding:NSUTF8StringEncoding];
    for (NSString *n in @[@"Wi-Fi",@"Ethernet",@"USB 10/100 LAN",
                           @"Thunderbolt Ethernet",@"iPhone USB",@"Bluetooth PAN"])
        if ([o containsString:n]) return n;
    return @"Wi-Fi";
}
- (NSString *)esc:(NSString *)s {
    return [s stringByReplacingOccurrencesOfString:@"'" withString:@"'\\''"];
}

// =============================================================================
#pragma mark - Config parsing
// =============================================================================
- (void)rawText:(NSString *)txt {
    NSString *s = [txt stringByTrimmingCharactersInSet:
                   [NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSData *dec = [[NSData alloc] initWithBase64EncodedString:s
                    options:NSDataBase64DecodingIgnoreUnknownCharacters];
    if (dec) {
        NSString *ds = [[NSString alloc] initWithData:dec encoding:NSUTF8StringEncoding];
        if (ds) s = ds;
    }
    NSMutableArray *arr = [NSMutableArray array];
    // v0.14.0: a link sing-box has no transport for (XHTTP, VLESS Encryption) is counted and
    // reported, not silently dropped - this is the usual reason INCY works where Raketa does not.
    NSUInteger skipped = 0;
    NSString *why = nil;
    for (NSString *line in [s componentsSeparatedByCharactersInSet:
                             [NSCharacterSet newlineCharacterSet]])
        if ([line hasPrefix:@"vless://"]) {
            NSString *bad = [RKSubscription unsupportedReasonForVless:line];
            if (bad) { skipped++; why = bad; continue; }
            NSDictionary *o = [self parseVless:line]; if (o) [arr addObject:o];
        }
    if (!arr.count) {
        [self setStatus:skipped
            ? [NSString stringWithFormat:@"⚠  %@ не поддерживается (%lu)", why, (unsigned long)skipped]
            : @"Серверы не найдены" color:rkOrange];
        return;
    }
    self.subSkipped = skipped; self.subSkipWhy = why;
    [self parsedJSON:[@{@"outbounds": arr} mutableCopy]];
}

- (void)parsedJSON:(NSMutableDictionary *)j {
    NSUInteger skipped = self.subSkipped;              // set by rawText:, consumed here
    NSString *why = self.subSkipWhy;
    self.subSkipped = 0; self.subSkipWhy = nil;
    self.proxyTags = [NSMutableArray array];
    self.proxyOutbounds = [NSMutableArray array];
    NSArray *srv = @[@"vless",@"vmess",@"trojan",@"shadowsocks",
                     @"hysteria2",@"tuic",@"trojan-go"];
    NSArray *grp = @[@"selector",@"urltest",@"dns",@"direct",@"block",@"dns-out"];
    for (NSDictionary *o in j[@"outbounds"]) {
        NSString *type = o[@"type"], *tag = o[@"tag"];
        if (!type || !tag) continue;
        if ([srv containsObject:type] && ![grp containsObject:type]) {
            [self.proxyTags addObject:tag]; [self.proxyOutbounds addObject:o];
        }
    }
    [self.dropdown removeAllItems];
    if (self.proxyTags.count) {
        [self.dropdown addItemsWithTitles:self.proxyTags];
        [self.dropdown setEnabled:YES];
        NSString *st = [NSString stringWithFormat:@"Серверов: %lu", (unsigned long)self.proxyTags.count];
        if (skipped)
            st = [st stringByAppendingFormat:@" · пропущено %lu (%@)", (unsigned long)skipped, why ?: @""];
        [self setStatus:st color:skipped ? rkOrange : rkGreen];
        [self persistOutbounds:self.proxyOutbounds];
    } else {
        [self setStatus:@"Серверы не найдены" color:rkOrange];
    }
}

- (void)persistOutbounds:(NSArray *)outbounds {
    NSDictionary *payload = @{@"outbounds": outbounds};
    NSData *data = [NSJSONSerialization dataWithJSONObject:payload options:0 error:nil];
    if (!data) return;
    NSString *path = self.subPath;
    dispatch_async(sTaskQ, ^{ [data writeToFile:path atomically:YES]; });
}

- (NSDictionary *)parseVless:(NSString *)link {
    NSURLComponents *c = [NSURLComponents componentsWithString:
        [link stringByTrimmingCharactersInSet:
         [NSCharacterSet whitespaceAndNewlineCharacterSet]]];
    if (!c || ![c.scheme isEqualToString:@"vless"]) return nil;
    NSString *tag = c.fragment.length
        ? [c.fragment stringByRemovingPercentEncoding] : c.host;
    NSMutableDictionary *out = [@{
        @"type":@"vless", @"tag":tag?:@"server",
        @"server":c.host?:@"", @"server_port":c.port?:@443,
        @"uuid":c.user?:@"", @"packet_encoding":@"xudp"
    } mutableCopy];
    NSMutableDictionary *tls = [NSMutableDictionary dictionary];
    NSMutableDictionary *tr  = [NSMutableDictionary dictionary];
    for (NSURLQueryItem *q in c.queryItems) {
        if ([q.name isEqualToString:@"security"]
            && [@[@"tls",@"reality"] containsObject:q.value]) {
            tls[@"enabled"] = @YES;
            if ([q.value isEqualToString:@"reality"]) {
                if (!tls[@"reality"]) tls[@"reality"] = [NSMutableDictionary dictionary];
                tls[@"reality"][@"enabled"] = @YES;
            }
        }
        if ([q.name isEqualToString:@"sni"]  && q.value.length) tls[@"server_name"]=q.value;
        if ([q.name isEqualToString:@"fp"]   && q.value.length)
            tls[@"utls"]=@{@"enabled":@YES,@"fingerprint":q.value};
        if ([q.name isEqualToString:@"pbk"]  && q.value.length) {
            if (!tls[@"reality"]) tls[@"reality"]=[NSMutableDictionary dictionary];
            tls[@"reality"][@"public_key"]=q.value;
        }
        if ([q.name isEqualToString:@"sid"]  && q.value.length) {
            if (!tls[@"reality"]) tls[@"reality"]=[NSMutableDictionary dictionary];
            tls[@"reality"][@"short_id"]=q.value;
        }
        if ([q.name isEqualToString:@"flow"] && q.value.length) out[@"flow"]=q.value;
        if ([q.name isEqualToString:@"type"] && q.value.length
            && ![q.value isEqualToString:@"tcp"]) tr[@"type"]=q.value;
        if ([q.name isEqualToString:@"path"] && q.value.length) tr[@"path"]=q.value;
        if ([q.name isEqualToString:@"serviceName"] && q.value.length)
            tr[@"service_name"]=q.value;
        if ([q.name isEqualToString:@"host"] && q.value.length)
            tr[@"headers"]=@{@"Host":q.value};
    }
    if (tls[@"enabled"] && !tls[@"utls"])
        tls[@"utls"]=@{@"enabled":@YES,@"fingerprint":@"chrome"};
    if (tls.count) out[@"tls"]=tls;
    if (tr.count)  out[@"transport"]=tr;
    return out;
}

// =============================================================================
#pragma mark - UI State
// =============================================================================
- (void)serverChanged {
    // BUGFIX: previously this method did nothing at all while disconnected —
    // picking a server in the dropdown gave zero feedback beyond the popup
    // closing. Status line now always reflects the current selection.
    if (!self.connected) {
        [self setStatus:[NSString stringWithFormat:@"Выбран: %@",
                          self.dropdown.titleOfSelectedItem ?: @""] color:rkSub];
        return;
    }
    if ([self stopVPN])
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.4*NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{ [self startVPN]; });
}
- (void)uiConnected:(BOOL)on {
    self.connected = on;
    NSString *lbl = on ? [NSString stringWithFormat:@"Подключено · %@%@",
                           (self.dropdown.titleOfSelectedItem ?: @""), [self ruOn] ? @" · RU" : @""]
                       : @"Готов к работе";
    [self setStatus:lbl color:on ? rkGreen : rkSub];
    [self renderConnectButton];
    [self ytUIRender];                       // v0.12.0
}
// v0.15.3: the whole look of ВКЛ/ВЫКЛ is derived from self.connected here and nowhere else (it used to be set
// in the initial build and again in uiConnected:, and a theme switch could only remap the colours it found).
- (void)renderConnectButton {
    BOOL on = self.connected;
    [self setConnectTitle:(on ? @"●  ВКЛ" : @"○  ВЫКЛ") color:(on ? rkGreen : rkSub)];
    self.connectBtn.layer.borderColor     = (on ? rkGreen : rkBorder).CGColor;
    self.connectBtn.layer.backgroundColor = (on ? rkTintGreen : rkBtn).CGColor;
}
- (void)setStatus:(NSString *)text color:(NSColor *)color {
    self.statusLabel.stringValue         = text;
    self.statusLabel.toolTip             = text;     // v0.14.0: long messages are cut off in the label
    self.statusLabel.textColor           = color;
    self.statusDot.layer.backgroundColor = color.CGColor;
}
// BUGFIX: addKeysBtn and refreshIconBtn are both `bordered = NO` custom
// CALayer buttons (as of this pass — addKeysBtn used to be a system
// NSBezelStyleRounded button, which dims automatically on `.enabled = NO`;
// bordered=NO buttons don't reliably get that for free, since the dimming
// is tied to the system bezel/image rendering this button no longer uses).
// Setting `.enabled` alone would silently stop taking clicks without
// showing it — this keeps the two in sync explicitly.
- (void)setSubscriptionControlsEnabled:(BOOL)enabled {
    self.addKeysBtn.enabled = enabled;
    self.refreshIconBtn.enabled = enabled;
    self.addKeysBtn.layer.opacity = enabled ? 1.0 : 0.4;
    self.refreshIconBtn.layer.opacity = enabled ? 1.0 : 0.4;
}
- (void)setConnectTitle:(NSString *)title color:(NSColor *)color {
    NSMutableParagraphStyle *ps = [[NSMutableParagraphStyle alloc] init];
    ps.alignment = NSTextAlignmentCenter;
    self.connectBtn.attributedTitle = [[NSAttributedString alloc]
        initWithString:title attributes:@{
            NSFontAttributeName:            [NSFont systemFontOfSize:13
                                                             weight:NSFontWeightMedium],
            NSForegroundColorAttributeName: color,
            NSParagraphStyleAttributeName:  ps
        }];
}
// =============================================================================
#pragma mark - Cores (v0.14.0)
// =============================================================================
- (void)showSubInfo:(NSString *)s {
    self.subInfoLabel.stringValue = s ?: @"";
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    if (s.length) [d setObject:s forKey:kSubInfoKey]; else [d removeObjectForKey:kSubInfoKey];
}

- (void)coresMenu {
    if (self.cores.busy) return;
    NSMenu *m = [[NSMenu alloc] initWithTitle:@""];
    m.autoenablesItems = NO;
    NSString *v = [self.cores activeVersion];
    [m addItem:[self ytMenuNote:[NSString stringWithFormat:@"sing-box %@ · %@", v.length ? v : @"?",
                                 self.cores.usingUpdatedCore ? @"обновлённое" : @"встроенное"]]];
    NSMenuItem *up = [[NSMenuItem alloc] initWithTitle:@"Проверить обновление"
                                                action:@selector(coresUpdate) keyEquivalent:@""];
    up.target = self;
    [m addItem:up];
    // v0.20.0: which sing-box to run - the bundled one, an installed one, or another stable release.
    NSMenuItem *pick = [[NSMenuItem alloc] initWithTitle:@"Версия ядра" action:nil keyEquivalent:@""];
    NSMenu *sub = [[NSMenu alloc] initWithTitle:@""];
    sub.autoenablesItems = NO;
    for (NSDictionary *c in [self.cores installedCores]) {
        NSMenuItem *it = [[NSMenuItem alloc]
            initWithTitle:[NSString stringWithFormat:@"%@ · %@", c[@"version"],
                           [c[@"bundled"] boolValue] ? @"встроенное" : @"установленное"]
                   action:@selector(coresPick:) keyEquivalent:@""];
        it.target = self;
        it.representedObject = c[@"version"];
        it.state = [c[@"active"] boolValue] ? NSOnState : NSOffState;
        [sub addItem:it];
    }
    [sub addItem:[NSMenuItem separatorItem]];
    NSMenuItem *more = [[NSMenuItem alloc] initWithTitle:@"Другие версии с GitHub…"
                                                  action:@selector(coresMoreVersions) keyEquivalent:@""];
    more.target = self;
    [sub addItem:more];
    pick.submenu = sub;
    [m addItem:pick];
    if (self.cores.usingUpdatedCore) {
        NSMenuItem *rs = [[NSMenuItem alloc] initWithTitle:@"Вернуть встроенное ядро"
                                                    action:@selector(coresReset) keyEquivalent:@""];
        rs.target = self;
        [m addItem:rs];
    }
    [m addItem:[NSMenuItem separatorItem]];
    [m addItem:[self ytMenuNote:@"ciadpi (DPI) — обновляется вместе с приложением"]];
    [m popUpMenuPositioningItem:nil atLocation:NSMakePoint(0, 0) inView:self.coresBtn];
}

// The new core is installed beside the old one and only after it started and accepted the app's
// own configs (see CoreUpdater). A running core is never touched: the new one is used from the
// next connect.
- (void)coresUpdate {
    if (self.cores.busy) return;
    [self setStatus:@"Проверка обновлений ядра…" color:rkSub];
    self.coresBtn.enabled = NO;
    [self.cores checkAndUpdateWithConfigPaths:@[self.configPath ?: @"", self.ytConfigPath ?: @""]
        status:^(NSString *t) { [self setStatus:t color:rkSub]; }
        completion:^(BOOL ok, NSString *summary) {
            self.coresBtn.enabled = YES;
            if (!ok) { [self setStatus:[@"⚠  " stringByAppendingString:summary] color:rkRed]; return; }
            BOOL installed = [summary containsString:@"установлен"];
            BOOL running = self.connected || self.ytActive;
            [self setStatus:(installed && running)
                ? [NSString stringWithFormat:@"sing-box %@ — со следующего подключения", [self.cores activeVersion]]
                : summary
                      color:rkGreen];
        }];
}

// «Версия ядра» -> a version. An installed (or the bundled) one is switched to after it started and took the
// configs; any other stable release is downloaded first, with the updater's own checks. A running core is never
// touched: the choice is used from the next connect.
- (void)coresPick:(NSMenuItem *)sender {
    NSString *ver = sender.representedObject;
    if (![ver isKindOfClass:[NSString class]] || self.cores.busy) return;
    [self setStatus:[NSString stringWithFormat:@"Ядро %@…", ver] color:rkSub];
    self.coresBtn.enabled = NO;
    [self.cores selectVersion:ver configPaths:@[self.configPath ?: @"", self.ytConfigPath ?: @""]
        status:^(NSString *t) { [self setStatus:t color:rkSub]; }
        completion:^(BOOL ok, NSString *summary) {
            self.coresBtn.enabled = YES;
            if (!ok) { [self setStatus:[@"⚠  " stringByAppendingString:summary] color:rkRed]; return; }
            BOOL running = self.connected || self.ytActive;
            [self setStatus:running
                ? [NSString stringWithFormat:@"sing-box %@ — со следующего подключения", [self.cores activeVersion]]
                : summary
                      color:rkGreen];
        }];
}

// «Другие версии с GitHub…»: the list is fetched on a click (no polling), shown as a second menu at the button.
- (void)coresMoreVersions {
    if (self.cores.busy) return;
    [self setStatus:@"Список версий sing-box…" color:rkSub];
    self.coresBtn.enabled = NO;
    [self.cores fetchReleaseVersions:^(NSArray<NSString *> *versions, NSString *error) {
        self.coresBtn.enabled = YES;
        if (!versions.count) {
            [self setStatus:[@"⚠  " stringByAppendingString:error ?: @"Нет подходящих версий"] color:rkRed];
            return;
        }
        [self setStatus:@"Выберите версию ядра" color:rkSub];
        NSString *active = [self.cores activeVersion];
        NSMenu *m = [[NSMenu alloc] initWithTitle:@""];
        m.autoenablesItems = NO;
        for (NSString *v in versions) {
            NSMenuItem *it = [[NSMenuItem alloc] initWithTitle:v action:@selector(coresPick:) keyEquivalent:@""];
            it.target = self;
            it.representedObject = v;
            it.state = [v isEqualToString:active] ? NSOnState : NSOffState;
            [m addItem:it];
        }
        [m popUpMenuPositioningItem:nil atLocation:NSMakePoint(0, 0) inView:self.coresBtn];
    }];
}

- (void)coresReset {
    [self.cores resetToBundled];
    [self setStatus:[NSString stringWithFormat:@"Встроенное ядро %@%@", [self.cores activeVersion],
                     (self.connected || self.ytActive) ? @" — со следующего подключения" : @""]
              color:rkGreen];
}

- (void)openLogs {
    if ([[NSFileManager defaultManager] fileExistsAtPath:self.logPath])
        [[NSWorkspace sharedWorkspace] openFile:self.logPath withApplication:@"Console"];
    else [self setStatus:@"Логов нет" color:rkSub];
}
- (void)quit {
    if (self.connected) [self stopVPN];
    else if (self.ytActive) [self ytStopSync];   // v0.12.0
    [NSApp terminate:nil];
}
- (void)onTerminate:(NSNotification *)n {
    [self.watchdog invalidate];
    if (self.connected && !self.stopping) [self stopVPN];
    else if (self.ytActive && !self.stopping) [self ytStopSync];   // v0.12.0
    [self.dpi shutdown];                     // ciadpi + any test processes
    [self.root shutdown];                    // v0.15.0: the root helper leaves with the app (after the stop above)
}

// =============================================================================
#pragma mark - UI Factory
// =============================================================================
- (NSTextField *)lbl:(NSString *)s font:(NSFont *)f color:(NSColor *)c frame:(NSRect)r {
    NSTextField *v = [[NSTextField alloc] initWithFrame:r];
    v.stringValue=s; v.font=f; v.textColor=c;
    v.bezeled=NO; v.drawsBackground=NO; v.editable=NO; v.selectable=NO;
    return v;
}
// Text that comes from outside (status messages, the panel's traffic line, a strategy caption) must end in
// an ellipsis, not be cut mid-glyph at the frame edge (v0.15.3). The full text stays in the tooltip.
- (void)rkTail:(NSTextField *)t {
    [(NSTextFieldCell *)t.cell setLineBreakMode:NSLineBreakByTruncatingTail];
    [(NSTextFieldCell *)t.cell setUsesSingleLineMode:YES];
}
- (NSTextField *)sectionLbl:(NSString *)s top:(CGFloat)t {
    return [self lbl:s font:[NSFont systemFontOfSize:11 weight:NSFontWeightMedium]
               color:rkSub frame:[self rx:kPAD top:t w:RKSecLblW h:RKLblH]];
}
- (NSTextField *)monoLbl:(NSString *)s frame:(NSRect)r {
    NSTextField *v = [[NSTextField alloc] initWithFrame:r];
    v.stringValue=s;
    v.font=[NSFont fontWithName:@"Menlo" size:10] ?: [NSFont systemFontOfSize:10];
    v.textColor=rkAccent; v.bezeled=NO; v.drawsBackground=NO;
    v.editable=NO; v.selectable=YES;
    return v;
}
- (NSView *)sep:(NSRect)r {
    NSView *v=[[NSView alloc] initWithFrame:r];
    v.wantsLayer=YES; v.layer.backgroundColor=rkBorder.CGColor; return v;
}
- (NSButton *)btn:(NSString *)t frame:(NSRect)r action:(SEL)a primary:(BOOL)p {
    NSButton *b=[[NSButton alloc] initWithFrame:r];
    b.title=t; b.target=self; b.action=a;
    [self styleBtn:b size:13 primary:p];      // v0.13.0: callers re-style with their own size
    return b;
}
@end
