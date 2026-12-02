// RKNet — what the VPN leaves on the machine, and how it fails (v0.18.0; the hop v0.19.0).
//
// Foundation-only, like RURouting and CoreUpdater, so it can be built and tested outside the app.
//
//   1. Local listener ports. The ports of a local proxy (10808, 10809, ...) are the first thing a scan of
//      127.0.0.1 looks for; Russian regulators' VPN-detection guidance names local proxy ports
//      (habr.com/ru/articles/1023352, publish.obsidian.md/zapret/VLESS-SOCKS5-vulnerability: both
//      secondary sources, about Android; nothing macOS-specific was found). A sweep of all 65535 ports
//      still finds a listener; a check of the well-known ones no longer does. So the ports are picked once per
//      install, at random, and kept (Telegram's proxy setting then stays valid).
//   2. Preflight: `sing-box check` on the generated config before root is asked for.
//   3. The DPI hop: the dial to the VPN server goes through a local SOCKS inbound of the same sing-box whose
//      route rule applies tls_spoof (a fake ClientHello with a wrong TCP sequence) + tls_fragment and then
//      dials `direct`. sing-box refuses tls_spoof on a Reality outbound itself (common/tls/reality_client.go)
//      and applies the route-level options only to connections it dials as `direct`; the detour chain is the
//      way to give the VLESS handshake the same treatment (dpi-research.md sections 13-14).
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface RKNet : NSObject

// Random-per-install local ports: SOCKS, mixed (HTTP + SOCKS system proxy), Telegram. Written to the
// three out-parameters. `defaults write com.samurai.raketa RaketaFixedPorts -bool YES` brings back
// 10808 / 10809 / 10810 (10811 is unused since v0.21.0, 10812 is the hop's);
// `defaults delete com.samurai.raketa RaketaLocalPorts` picks new ones.
+ (void)loadPortsSocks:(NSInteger *)socks mixed:(NSInteger *)mixed tg:(NSInteger *)tg;
// Port of the hop's local SOCKS inbound (a fifth stored port; added to a v0.18.x install without
// touching its other four).
+ (int)hopPort;

// YES when the hop should be used on this connect. NO when `defaults write com.samurai.raketa RaketaHopOff
// -bool YES` is set, or when the previous run's log (the last 64 KB) holds a structural "tls_spoof setup"
// refusal (one line) or five of its per-connection "not found in pcblist_n" form: then RaketaHopOff is set
// for good and *autoDisabled is YES so the caller can say so.
// Optional tuning, validated: RaketaHopDelayMs (5...500, default 40), RaketaHopMethod (wrong-sequence |
// wrong-checksum | wrong-ack | wrong-md5), RaketaHopRecord (-bool YES: TLS-record fragments, no ACK waits),
// RaketaHopFake (the fake's server name, default ya.ru).
+ (BOOL)hopWantedAfterLog:(NSString *)logPath autoDisabled:(BOOL *)autoDisabled;

// Re-routes the dial to the server of the outbound `proxyTag` through the hop (a VLESS server over TLS only).
// YES = cfg changed; NO = not applicable, cfg untouched.
+ (BOOL)applyDPIHopToConfig:(NSMutableDictionary *)cfg proxyTag:(NSString *)proxyTag;

// `sing-box check -c path` run as the current user. nil = the config is fine (or the check could not run);
// otherwise the last line of its complaint, short enough for the status line.
+ (nullable NSString *)preflightConfigAtPath:(NSString *)path core:(NSString *)corePath;

@end

NS_ASSUME_NONNULL_END
