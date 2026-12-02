// RKNet.m — see RKNet.h.
#import "RKNet.h"
#import <sys/socket.h>
#import <netinet/in.h>
#import <arpa/inet.h>
#import <unistd.h>
#import <stdlib.h>

static NSString *const kPortsKey = @"RaketaLocalPorts";   // @[socks, mixed, tg, (unused since v0.21.0), hop]
static NSString *const kFixedKey = @"RaketaFixedPorts";   // YES: 10808 / 10809 / 10810 / 10811 / 10812
// Below macOS's ephemeral range (49152...), above the well-known and default-proxy ports.
static const unsigned kPortLo = 20000, kPortSpan = 29000;
static const NSUInteger kPortCount = 5;
static const NSUInteger kPortCountV18 = 4;   // v0.18.x stored four; the fifth (the hop's) is added, the rest stay

// Nothing listens on 127.0.0.1:port right now (a bind attempt; no connection is made).
static BOOL RKPortFree(int port) {
    int fd = socket(AF_INET, SOCK_STREAM, 0);
    if (fd < 0) return NO;
    struct sockaddr_in a; memset(&a, 0, sizeof a);
    a.sin_family = AF_INET; a.sin_port = htons((uint16_t)port); a.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    BOOL ok = bind(fd, (struct sockaddr *)&a, sizeof a) == 0;
    close(fd);
    return ok;
}

static BOOL RKPortsValid(NSArray *p) {
    if (![p isKindOfClass:[NSArray class]] || (p.count != kPortCount && p.count != kPortCountV18)) return NO;
    NSMutableSet *seen = [NSMutableSet set];
    for (id n in p) {
        if (![n isKindOfClass:[NSNumber class]]) return NO;
        NSInteger v = [n integerValue];
        if (v < (NSInteger)kPortLo || v >= (NSInteger)(kPortLo + kPortSpan) || [seen containsObject:n]) return NO;
        [seen addObject:n];
    }
    return YES;
}

static NSArray<NSNumber *> *RKPorts(void) {
    static NSArray<NSNumber *> *ports;
    @synchronized([RKNet class]) {
        if (ports) return ports;
        NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
        NSArray *pinned = @[@10808, @10809, @10810, @10811, @10812];
        if ([ud boolForKey:kFixedKey]) { ports = pinned; return ports; }
        NSArray *saved = [ud arrayForKey:kPortsKey];
        if (RKPortsValid(saved)) {
            if (saved.count == kPortCount) { ports = saved; return ports; }
            // A v0.18.x install: keep its four ports (Telegram's proxy setting stays valid), add the hop's.
            NSMutableArray *grown = [saved mutableCopy];
            for (int tries = 0; grown.count < kPortCount && tries < 500; tries++) {
                NSNumber *n = [NSNumber numberWithUnsignedInt:kPortLo + arc4random_uniform(kPortSpan)];
                if (![grown containsObject:n] && RKPortFree(n.intValue)) [grown addObject:n];
            }
            if (grown.count == kPortCount) {
                [ud setObject:grown forKey:kPortsKey];
                [ud synchronize];
                ports = grown;
                return ports;
            }
        }
        NSMutableArray *fresh = [NSMutableArray array];
        for (int tries = 0; fresh.count < kPortCount && tries < 500; tries++) {
            NSNumber *n = [NSNumber numberWithUnsignedInt:kPortLo + arc4random_uniform(kPortSpan)];
            if (![fresh containsObject:n] && RKPortFree(n.intValue)) [fresh addObject:n];
        }
        if (fresh.count < kPortCount) { ports = pinned; return ports; }   // cannot happen in practice
        [ud setObject:fresh forKey:kPortsKey];
        [ud synchronize];
        ports = fresh;
    }
    return ports;
}

@implementation RKNet

+ (void)loadPortsSocks:(NSInteger *)socks mixed:(NSInteger *)mixed tg:(NSInteger *)tg {
    NSArray<NSNumber *> *p = RKPorts();
    *socks = [[p objectAtIndex:0] integerValue];
    *mixed = [[p objectAtIndex:1] integerValue];
    *tg    = [[p objectAtIndex:2] integerValue];
}

+ (NSString *)preflightConfigAtPath:(NSString *)path core:(NSString *)corePath {
    if (![[NSFileManager defaultManager] isExecutableFileAtPath:corePath]) return nil;
    NSTask *t = [[NSTask alloc] init];
    t.launchPath = corePath;
    t.arguments = @[@"check", @"-c", path];
    NSPipe *pipe = [NSPipe pipe];
    t.standardOutput = pipe; t.standardError = pipe;
    @try { [t launch]; } @catch (NSException *e) { return nil; }
    NSData *data = [[pipe fileHandleForReading] readDataToEndOfFile];   // returns when the check exits
    [t waitUntilExit];
    if (t.terminationStatus == 0) return nil;

    NSString *text = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] ?: @"";
    NSRegularExpression *ansi = [NSRegularExpression regularExpressionWithPattern:@"\x1b\\[[0-9;]*m" options:0 error:nil];
    text = [ansi stringByReplacingMatchesInString:text options:0 range:NSMakeRange(0, text.length) withTemplate:@""];
    // The first ERROR / FATAL line says what is wrong (a later FATAL line often only repeats "stopped");
    // a core that prints something else gets its last line.
    NSString *last = @"", *first = nil;
    for (NSString *l in [text componentsSeparatedByString:@"\n"]) {
        NSString *s = [l stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if (!s.length) continue;
        last = s;
        if (!first && ([s hasPrefix:@"ERROR"] || [s hasPrefix:@"FATAL"])) first = s;
    }
    if (first) last = first;
    if (!last.length) last = [NSString stringWithFormat:@"код %d", t.terminationStatus];
    if ([last hasPrefix:@"FATAL"] || [last hasPrefix:@"ERROR"]) {
        NSRange r = [last rangeOfString:@"] "];
        if (r.location != NSNotFound) last = [last substringFromIndex:NSMaxRange(r)];
    }
    if (last.length > 110) last = [[last substringToIndex:107] stringByAppendingString:@"..."];
    return last;
}

// ---- DPI hop (v0.19.0) ----------------------------------------------------------------------------------------
static NSString *const kHopOffKey  = @"RaketaHopOff";   // YES: no hop (set by hand, or by the log check below)
static NSString *const kHopInTag   = @"raketa-hop-in";
static NSString *const kHopOutTag  = @"raketa-hop";
static NSString *const kHopFakeSNI = @"ya.ru";           // dpi-research.md section 12: S5 (ya.ru) beat google.com and max.ru
// v0.21.0: tunables, all optional and validated; a missing or invalid value means the default, and the default
// config is byte-for-byte the one of v0.20.0. `defaults write com.samurai.raketa <key> ...`; `defaults delete` undoes.
static NSString *const kHopDelayKey  = @"RaketaHopDelayMs";   // integer 5...500, default 40: the pause between pieces
static NSString *const kHopMethodKey = @"RaketaHopMethod";    // wrong-sequence (default) | wrong-checksum | wrong-ack | wrong-md5
static NSString *const kHopRecordKey = @"RaketaHopRecord";    // -bool YES: TLS-record fragments instead of TCP pieces
static NSString *const kHopFakeKey   = @"RaketaHopFake";      // the fake ClientHello's server name, default ya.ru

// WHY 5...500: sing-box treats 0 as "use the 500 ms default", and a value above the default only slows the dial.
static long RKHopDelayMs(void) {
    id v = [[NSUserDefaults standardUserDefaults] objectForKey:kHopDelayKey];
    long n = -1;
    if ([v isKindOfClass:[NSNumber class]]) n = [v longValue];
    else if ([v isKindOfClass:[NSString class]]) {          // `defaults write ... 20` without -int stores a string
        NSInteger i = 0; NSScanner *sc = [NSScanner scannerWithString:v];
        if ([sc scanInteger:&i] && [sc isAtEnd]) n = (long)i;
    }
    return (n >= 5 && n <= 500) ? n : 40;
}
// The four methods sing-box 1.14 can run on macOS (wrong-timestamp cannot: raw_darwin.go refuses it).
static NSString *RKHopMethod(void) {
    id v = [[NSUserDefaults standardUserDefaults] objectForKey:kHopMethodKey];
    NSArray *ok = [NSArray arrayWithObjects:@"wrong-sequence", @"wrong-checksum", @"wrong-ack", @"wrong-md5", nil];
    return ([v isKindOfClass:[NSString class]] && [ok containsObject:v]) ? v : @"wrong-sequence";
}
static NSString *RKHopFake(void) {
    id v = [[NSUserDefaults standardUserDefaults] objectForKey:kHopFakeKey];
    if (![v isKindOfClass:[NSString class]]) return kHopFakeSNI;
    NSString *s = [[v stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] lowercaseString];
    NSCharacterSet *bad = [[NSCharacterSet characterSetWithCharactersInString:@"abcdefghijklmnopqrstuvwxyz0123456789.-"] invertedSet];
    if (s.length < 3 || s.length > 253 || [s rangeOfCharacterFromSet:bad].location != NSNotFound ||
        [s hasPrefix:@"."] || [s hasSuffix:@"."] || [s rangeOfString:@"."].location == NSNotFound) return kHopFakeSNI;
    return s;
}

+ (int)hopPort { return [[RKPorts() objectAtIndex:4] intValue]; }

+ (BOOL)hopWantedAfterLog:(NSString *)logPath autoDisabled:(BOOL *)autoDisabled {
    if (autoDisabled) *autoDisabled = NO;
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    if ([ud boolForKey:kHopOffKey]) return NO;
    // The previous run's log (it is rewritten at every start). sing-box prefixes every refusal to prepare the fake
    // with "tls_spoof setup". Two kinds exist (route/conn.go, common/tlsspoof/raw_darwin.go, 1.14.5-1.14.7):
    //  * structural - no raw socket, the sysctl failed, an unsupported method, a bad address family: the Mac cannot
    //    do the fake and EVERY connection that asks for it dies, so ONE such line switches the hop off for good;
    //  * "connection ... not found in pcblist_n" - the PCB lookup of ONE connection (it had already closed, or the
    //    kernel table layout differs). One of them is a race and says nothing about the Mac; a layout mismatch
    //    repeats on every connection, so five in the last 64 KB switch the hop off as well.
    // A transient network error never carries the prefix. (v0.19.0 switched off on a single line of either kind.)
    NSFileHandle *fh = logPath.length ? [NSFileHandle fileHandleForReadingAtPath:logPath] : nil;
    if (!fh) return YES;
    unsigned long long size = [fh seekToEndOfFile];
    [fh seekToFileOffset:size > 65536 ? size - 65536 : 0];
    NSData *tail = [fh readDataToEndOfFile];
    [fh closeFile];
    // Latin-1 never fails on a tail that starts in the middle of a UTF-8 character.
    NSString *s = tail.length ? [[NSString alloc] initWithData:tail encoding:NSISOLatin1StringEncoding] : nil;
    NSUInteger structural = 0, race = 0;
    if (s) {
        for (NSString *l in [s componentsSeparatedByString:@"\n"]) {
            if ([l rangeOfString:@"tls_spoof setup"].location == NSNotFound) continue;
            if ([l rangeOfString:@"not found in pcblist_n"].location != NSNotFound) race++; else structural++;
        }
    }
    if (structural >= 1 || race >= 5) {
        [ud setBool:YES forKey:kHopOffKey];
        [ud synchronize];
        if (autoDisabled) *autoDisabled = YES;
        return NO;
    }
    return YES;
}

+ (BOOL)applyDPIHopToConfig:(NSMutableDictionary *)cfg proxyTag:(NSString *)proxyTag {
    NSArray *outs = [cfg objectForKey:@"outbounds"], *ins = [cfg objectForKey:@"inbounds"];
    NSDictionary *route = [cfg objectForKey:@"route"];
    if (![outs isKindOfClass:[NSArray class]] || ![ins isKindOfClass:[NSArray class]] ||
        ![route isKindOfClass:[NSDictionary class]] ||
        ![[route objectForKey:@"rules"] isKindOfClass:[NSArray class]]) return NO;

    NSUInteger idx = NSNotFound;
    for (NSUInteger i = 0; i < outs.count; i++) {
        NSDictionary *c = [outs objectAtIndex:i];
        if ([c isKindOfClass:[NSDictionary class]] && [[c objectForKey:@"tag"] isEqual:proxyTag]) { idx = i; break; }
    }
    if (idx == NSNotFound) return NO;
    NSDictionary *o = [outs objectAtIndex:idx];

    // Only a VLESS server reached over TLS (Reality or plain) whose first bytes are a ClientHello on TCP. Anything
    // else (UDP transports, other protocols, a server that already has a detour) keeps its own dial.
    NSDictionary *tls = [o objectForKey:@"tls"], *transport = [o objectForKey:@"transport"];
    NSString *host = [o objectForKey:@"server"];
    if (![[o objectForKey:@"type"] isEqual:@"vless"] || [o objectForKey:@"detour"]) return NO;
    if (![tls isKindOfClass:[NSDictionary class]] || ![[tls objectForKey:@"enabled"] boolValue]) return NO;
    if ([transport isKindOfClass:[NSDictionary class]] && [[transport objectForKey:@"type"] isEqual:@"quic"]) return NO;
    if (![host isKindOfClass:[NSString class]]) return NO;
    host = [host stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (host.length > 2 && [host hasPrefix:@"["] && [host hasSuffix:@"]"]) host = [host substringWithRange:NSMakeRange(1, host.length - 2)];
    if (!host.length) return NO;

    // The hop may dial the VPN server and nothing else (it is a local listener that goes `direct`): the rule names
    // the server by address, or by name in both spellings (the match is on the name as the SOCKS client sent it).
    struct in_addr a4; struct in6_addr a6;
    NSString *key; NSArray *val;
    if (inet_pton(AF_INET, [host UTF8String], &a4) == 1)       { key = @"ip_cidr"; val = @[[host stringByAppendingString:@"/32"]]; }
    else if (inet_pton(AF_INET6, [host UTF8String], &a6) == 1) { key = @"ip_cidr"; val = @[[host stringByAppendingString:@"/128"]]; }
    else { key = @"domain"; NSString *low = [host lowercaseString]; val = [host isEqualToString:low] ? @[host] : @[host, low]; }

    NSString *real = [tls objectForKey:@"server_name"];
    NSString *want = RKHopFake();
    NSString *fake = ([real isKindOfClass:[NSString class]] && [real caseInsensitiveCompare:want] == NSOrderedSame)
                   ? @"www.google.com" : want;   // a fake that equals the real name fools nothing
    int port = [self hopPort];
    NSNumber *portNum = [NSNumber numberWithInt:port];
    NSArray *hopIn = @[kHopInTag];

    NSMutableDictionary *allow = [NSMutableDictionary dictionary];
    [allow setObject:hopIn forKey:@"inbound"];
    [allow setObject:val forKey:key];
    [allow setObject:@"route" forKey:@"action"];
    [allow setObject:@"direct" forKey:@"outbound"];
    // The same combination S3 / S5 opened hosts with (dpi-research.md sections 9, 12): a fake ClientHello that
    // the server drops (wrong TCP sequence), then the real one in pieces. The fallback delay caps the pause between
    // pieces when the ACK comes back within 20 ms (a near server): sing-box would wait its 500 ms default.
    // RaketaHopRecord swaps the TCP pieces for TLS-record fragments: one write, no ACK wait, the cheaper mode the
    // sing-box docs name first. The two options exclude each other (`sing-box check` refuses both).
    NSMutableDictionary *opts = [NSMutableDictionary dictionary];
    [opts setObject:hopIn forKey:@"inbound"];
    [opts setObject:@"route-options" forKey:@"action"];
    [opts setObject:fake forKey:@"tls_spoof"];
    [opts setObject:RKHopMethod() forKey:@"tls_spoof_method"];
    if ([[NSUserDefaults standardUserDefaults] boolForKey:kHopRecordKey]) {
        [opts setObject:[NSNumber numberWithBool:YES] forKey:@"tls_record_fragment"];
    } else {
        [opts setObject:[NSNumber numberWithBool:YES] forKey:@"tls_fragment"];
        [opts setObject:[NSString stringWithFormat:@"%ldms", RKHopDelayMs()] forKey:@"tls_fragment_fallback_delay"];
    }
    NSMutableArray *rules = [NSMutableArray arrayWithObjects:
        opts,
        allow,
        @{@"inbound": hopIn, @"action": @"reject"},
        nil];
    [rules addObjectsFromArray:[route objectForKey:@"rules"]];

    NSMutableDictionary *vless = [o mutableCopy];
    [vless setObject:kHopOutTag forKey:@"detour"];
    NSMutableArray *newOuts = [outs mutableCopy];
    [newOuts replaceObjectAtIndex:idx withObject:vless];
    [newOuts addObject:@{@"type": @"socks", @"tag": kHopOutTag, @"server": @"127.0.0.1", @"server_port": portNum}];
    NSMutableArray *newIns = [ins mutableCopy];
    [newIns addObject:@{@"type": @"socks", @"tag": kHopInTag, @"listen": @"127.0.0.1", @"listen_port": portNum}];
    NSMutableDictionary *newRoute = [route mutableCopy];
    [newRoute setObject:rules forKey:@"rules"];

    [cfg setObject:newOuts forKey:@"outbounds"];
    [cfg setObject:newIns forKey:@"inbounds"];
    [cfg setObject:newRoute forKey:@"route"];
    return YES;
}

@end
