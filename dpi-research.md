# DPI research digest — Raketa (state of 2026-10-26)

Purpose: everything learned about YouTube DPI bypass on macOS so that no later conversation
has to research it again. Read this before any DPI work; research only what is newer than the
date above. Confidence labels: **[measured]** seen in the person's own log, **[source]** read in
primary code/docs this session, **[summary]** from a secondary summary (re-read the original
before quoting), **[inferred]** my reasoning.

## 1. Where things stand

- App v0.13.4 (patch applied by the person together with the "context pack"). The DPI route
  uses a user-level `ciadpi` (ByeDPI, pinned commit `ba53229`, 2026-03-26 = still upstream HEAD
  on 2026-10-10) as local SOCKS5; sing-box routes only YouTube domains to it (System Proxy, not TUN).
- **[measured] Log 2026-10-09 (v0.13.3, 68 candidates):** system resolver answers a Google
  address; DoH 1.1.1.1 no answer, DoH 8.8.4.4 answers; `direct, system DNS` 3/19 (15 x curl 28,
  1 x curl 6); `direct, DoH addresses` 3/19; `proxy, no desync` 3/19; every candidate
  `probe fail 28x2`. Conclusions: the DNS hypothesis of v0.13.3 was wrong on this network; the
  filter is on the wire; the harness is fine (the same 3 hosts pass through ciadpi with no
  desync); no candidate can be told from the control.
- **Not yet known:** *where* on the wire (SNI-based vs IP/route block) — the v0.13.4 search log
  answers it with `wire:` / `wire verdict:` lines. **Read that verdict first in the next log.**
  Which 3 of the 19 hosts pass is not recorded.

## 2. Why plain cuts are dead (and fakes are not available)

- **[source] ciadpi on macOS has no fake packets.** `FAKE_SUPPORT` is `__linux__ || _WIN32`.
  Linux sends the fake with `vmsplice(SPLICE_F_GIFT)` + `splice`, then rewrites the page so the
  retransmit carries the real bytes; Windows uses `TransmitFile` from a temp file. Both rely on
  zero-copy; XNU `sendfile()` is unverified and probably copies into mbufs (then the fake would
  stay in the send buffer and corrupt the stream). The README documents no `-Z`/`-W`; they are
  hidden options added for non-Linux (wait after each part / ms between parts). `--md5sig`,
  `-Y` (drop SACK), `--fake`, `-t` (TTL of the fake) are Linux-only too.
- **[source] The maintained zapret community list agrees.** Flowseal/zapret-discord-youtube
  (528 commits, last 2026-10-01): 21 TCP/443 rules for the YouTube host list across 21 of 22
  `general*.bat`; **every one** has `fake`, `seqovl` (TCP sequence overlap) or `hostfakesplit`;
  none is a plain split/disorder; all but one set `--ip-id=zero`. Catalogue (count x rule):
  - 3 x `hostfakesplit` + `fooling=ts` + `hostfakesplit-mod=host=www.google.com` (+1 without ip-id, +1 repeats=4)
  - 2 x `fake` repeats=6 `fooling=ts` `fake-tls=tls_clienthello_www_google_com.bin`
  - 2 x `multisplit` `seqovl=681` `split-pos=1` `seqovl-pattern=tls_clienthello_www_google_com.bin` (the default `general.bat`)
  - 1 each: `fake,fakedsplit` ts; `fake,multisplit` seqovl681 ts repeats=8; `multisplit` seqovl652 pos=2;
    `multisplit` seqovl679 pos=2,sniext+1; `fake,hostfakesplit` fake-tls-mod=rnd,dupsid,sni=www.google.com altorder=1;
    `fake,multisplit` badseq(+1000) repeats=6; `fake` badseq(+2) repeats=6 (with and without the google .bin);
    `fake,fakedsplit` badseq(+2) pos=1 repeats=8; `fake,multisplit` seqovl681 badseq(+10000000) repeats=8;
    `fake,multidisorder` pos=1,midsld repeats=11 badseq.
  - **Inject-only strategies** (need no suppression of the real packet, so a raw injector can do
    them): `fake` + `ts`/`badseq`, `hostfakesplit`-like fake host segment. `seqovl` and
    `multisplit` replace the real packet and need packet *interception* — not available on macOS
    (no divert sockets; pf has no divert-packet).
  - Payloads: `bin/tls_clienthello_www_google_com.bin` (fake ClientHello, SNI www.google.com),
    `quic_initial_www_google_com.bin`. YouTube list: `lists/list-google.txt` (youtube.com,
    googlevideo.com, ytimg.com, ggpht via yt3/yt4, googleapis jnn-pa/youtubei, youtu.be, ...).
- **[summary] TSPU reassembles TCP now.** FOCI 2025 (Niere et al., ECH in censorship
  circumvention): TCP segmentation alone or TLS-record fragmentation alone no longer beat the
  ECH block, both combined still did. Iran, June 2026 (net4people report): DPI reassembles and
  defeats 10-30 B fragments with 10-20 ms pauses. GFW 2026 lab tests: 1-5 B fragments still
  work there. (An address that is blocked by IP/route is beyond any ClientHello trick - [inferred].)
- **[inferred]** So all 68 v0.13.3 lines and the 10 v0.13.4 lines are tripwires, not a plan.

## 3. What actually works on macOS: SpoofDPI's way

- **[source] xvzc/SpoofDPI v1.5.4 (`eb07db9`, 2026-09-28).** `internal/desync/tls.go`
  `sendFakePackets`: for `FakeCount` rounds, writes the fake ClientHello (split into segments)
  with `WriteCraftedPacket(ctx, conn.LocalAddr(), conn.RemoteAddr(), oTTL, payload)`.
  `internal/packet/tcp_writer.go`: builds IP+TCP with gopacket, **random `Seq` and random `Ack`**,
  PSH|ACK, TTL = argument, checksums recomputed, written through **pcap (BPF) — needs root**.
  `internal/packet/tcp_sniffer.go`: learns hop count from the TTL of the SYN-ACK
  (`estimateHops`, GoodbyeDPI logic); `GetOptimalTTL = max(hops, 2) - 1`, default TTL 64 when
  unknown. Then the real hello is sent with per-byte SNI splits and TTL=1 "lazy" pieces.
  Go 1.2x: cannot run on macOS 10.13, so it can be a model, not a dependency.
- **[inferred] A fake with random seq/ack is accepted by the filter and ignored by the server**
  (out of window). Zapret's `badseq` is the same idea but *near* the real seq (+2, +1000,
  +10000000); `ts` lowers the TCP timestamp so the server's PAWS rejects it. Whether TSPU
  places a near-seq fake into its reassembly buffer but drops a random-seq one is the main open
  question for the experiment.

## 4. DNS (what the sources say)

- **[source/summary]** Since 2026-02 YouTube names are gone from Russia's national DNS and
  YouTube is blocked (Wikipedia "Blocking of YouTube in Russia", Mediazona 2026-04-07);
  foreign public resolvers stayed reachable then. On 2026-07-03 8.8.8.8 stopped answering over
  TCP (DoH/DoT/TCP 53) while 8.8.4.4 kept working (zapret wiki note
  "google-dns-8888-block-july-2026"). **[measured]** 1.1.1.1 DoH gave no answer on the
  person's network.
- **Policy in v0.13.4:** system resolver first; DoH (8.8.4.4, 1.0.0.1, 9.9.9.9, 1.1.1.1, 8.8.8.8
  by literal IP, so no SNI to match) only when the system answer is unusable. No resolver
  bypasses an SNI filter. [summary] One 2026 Iran study found encrypted-DNS censorship ineffective.

## 5. Path A (SUPERSEDED on 2026-10-14 by section 8: sing-box 1.14 already contains it)

Gate: the v0.13.4 log's `wire verdict:`
- `SNI filter` -> proceed (the filter reads the name; only fakes can help).
- `address or route blocked` -> path A is pointless: go to path B (below) after asking.
- `YouTube address answers` -> nothing to bypass on that network right now; ask for another log.
- `fails for both names` -> inconclusive; the lab below separates the cases, proceed.

**Step 1 — standalone lab, outside the app and outside ciadpi** (`tools/rkfake-lab.c`, macOS C99,
`clang -O2 -mmacosx-version-min=10.13`, built as a CI artifact, run by the person with `sudo`):
1. `getaddrinfo` the YouTube address (or `-i IP`), `-n NAME` for the SNI (default www.youtube.com).
2. For each variant: new TCP socket, `connect()`, **inject fake(s) with a raw socket
   (`IP_HDRINCL`) before the real hello**, send the real ClientHello (built from the embedded
   google .bin template with SNI and 5 length fields patched), wait <=4 s for the first server
   bytes. Result per variant: `ServerHello` (0x16 0x03) / `RST` / `timeout` / `connect-fail`.
3. Variants: baseline (no fake, expect timeout); random seq+ack with TTL in {2,3,4,5,6,8,10,12};
   random seq no TTL limit; bad TCP checksum; repeats 1 and 6; fake SNI google vs random; real
   hello whole vs split at SNI (TCP_NODELAY, 10 ms pause). Seq-near variants (+2, +1000,
   +10000000, `ts`) need the real seq/ack: options (a) parse `sysctl net.inet.tcp.pcblist64`
   (`xtcpcb64`: snd_nxt/rcv_nxt; layout differs between 10.13 and 12), (b) sniff own SYN/SYN-ACK
   with libpcap, (c) skip. Start with random-seq variants, add (a) or (b) only if needed.
4. macOS raw-socket quirk to test, not assume: on BSD/XNU `ip_len`/`ip_off` in a hand-built
   `struct ip` are in **host** byte order; checksum of TCP is ours. Needs root. The person
   returns the printed table; no app change until it shows `ServerHello` for some variant.

**Step 2 — only if the lab shows a working variant:** root helper `rkinject` (the lab's core),
started in the same administrator-privileges script that already starts sing-box in `ytStart`
(no extra password prompt for the YouTube mode); a small patch to ciadpi `desync.c` for
`__APPLE__` that makes `send_fake()` ask the helper over 127.0.0.1 UDP (4-tuple, mode, TTL,
repeats) and then send the real bytes normally; CI applies `dpi/ciadpi-macos-fake.patch` and
falls back to vanilla ciadpi if the patched build fails; candidates in `DPICuratedLines()` get
`-f` lines. Open problem: the search harness spawns a throw-away ciadpi per strategy — it needs
the helper up too (one prompt per search, or a long-lived helper). Constraints: CPU first (no
timers/polling), no TUN, macOS 10.13 must work, VLESS/Reality untouched.

**Path B (fallback, needs the person's explicit OK because it touches routing):** in the YouTube
mode config, route the YouTube domain list to the existing VLESS outbound instead of ciadpi
(`domain_suffix` rule in `youtubeOnlyConfig`). Works wherever the VPN works; costs VPN
traffic; is not DPI bypass.

## 6. Do not

- Re-propose the ByeByeDPI list, "adapted" lines, Xray-style tiny fragments, or DoH as a fix.
- Suggest TUN, or touch VLESS/Reality/routing, unasked.
- Claim a fake works on macOS before the lab table says so.
- Treat summaries from corpus.lantern.io as primary sources (they are LLM-extracted).
- Add more ciadpi stream-cutting lines or re-propose them: every one is recorded as non-working on
  macOS (section 8). Build the `rkfake-lab.c` / `rkinject` helper of section 5: sing-box does it.

## 7. Refresh commands (when something may have changed)

```
git clone --depth 30 https://github.com/Flowseal/zapret-discord-youtube /tmp/zdy
grep -a -h -o -- '--filter-tcp=443 --hostlist="%LISTS%list-google.txt"[^^]*' /tmp/zdy/general*.bat | sort | uniq -c | sort -rn
git clone --depth 1 https://github.com/hufrea/byedpi /tmp/byedpi && git -C /tmp/byedpi log -1 --format='%h %ad' --date=short
git clone --depth 1 https://github.com/xvzc/SpoofDPI /tmp/spoofdpi   # internal/desync/tls.go, internal/packet/
```


## 8. Update 2026-10-14 (v0.14.2): what is recorded as not working, and what replaces it

- **Recorded as NOT working on macOS: every ciadpi stream-cutting strategy ("M").** **[measured]** 0 of 68
  (v0.13.3 log, both controls 3/19 = the same as no bypass), the v0.13.4/0.13.5 candidates (10 lines, one
  per mechanism) did not help either according to the person (no new log was sent with this sprint);
  ciadpi has no fake packets on macOS (section 2). The M lines stay only as tripwires / manual choice.
  Section 2's finding that the maintained zapret lists contain no plain cut for YouTube is the same fact.
- **Upstream unchanged since 2026-10-10 [measured with `git ls-remote` on 2026-10-14]:** ByeDPI HEAD is
  still `ba53229` (2026-03-26; the last tag v0.17.3 is `7efde1b` from 2025), SpoofDPI v1.5.4 has no commit
  after its release. Nothing new to port from either.
- **NEW [source: docs/configuration/route/rule_action.md, shared/tls.md and common/tlsspoof/*.go,
  route/conn.go in SagerNet/sing-box v1.14.3]:** sing-box 1.14.0 added `tls_spoof` + `tls_spoof_method`
  (route-options action) - "inject a forged TLS ClientHello carrying this SNI before the real one", Linux,
  macOS and Windows, **root required** - and the pre-existing `tls_fragment` / `tls_record_fragment`
  (mutually exclusive: `sing-box check` refuses both, **[measured]**). Methods on macOS: `wrong-sequence`
  (default), `wrong-checksum`, `wrong-ack`, `wrong-md5`; `wrong-timestamp` is not available on macOS.
  Implementation on macOS = exactly the lab of section 5: IPv4 raw socket with `IP_HDRINCL` (fields in host
  byte order), the connection's sequence/ack read from the kernel's `net.inet.tcp.pcblist_n` (the
  `xtcpcb_n` size is assumed 384 bytes for Darwin < 22 and 408 from Darwin 22), the fake sent on the first
  Write of the real ClientHello. `ConnectionManager` wraps the dialed direct TCP connection: fragmentation
  first, spoof outside it. So the YouTube traffic must go `direct` with the options - not through ciadpi.
- **Candidates built from it (DPIEngine.m, labels S1-S8):** S1 fake www.google.com wrong-sequence
  (~ zapret `fake` + `badseq`); S2 = S1 + TLS-record fragmentation; S3 = S1 + TCP fragmentation;
  S4 wrong-md5 (~ `md5sig`); S5 wrong-checksum (~ `badsum`); S6 wrong-ack (~ `badack`); S7 S1 with the fake
  name ya.ru (an allowed name for whitelist-style filters - **[inferred]**, a probe); S8 TCP fragmentation
  only. `ts` fooling (the most common one in the zapret list) has no macOS method in sing-box. The
  `seqovl`/`multisplit` family needs packet interception and stays out of reach.
- **How they are tested:** the search starts ONE root sing-box (one password prompt) with a SOCKS inbound per
  candidate, each with its own route-options rule, and runs the same probes / battery / success rule as for
  ciadpi; afterwards the log gets a `sb log:` block with the spoof/error lines of that sing-box. In YouTube
  mode an S strategy is one rule (`domain_suffix` + route-options) and traffic stays `direct`.
- **Not known yet / risks:** whether TSPU accepts these fakes (the whole point of the experiment);
  whether the `pcblist_n` offsets are right on macOS 10.13 (Darwin 17 - unverified; a failure shows as a
  `tls_spoof` error line in the `sb log:` block and as failing S candidates, never as a silent success);
  whether any S passes. Gate for the next step: read the `#S1..#S8` lines and the `sb log:` block of the
  next `dpi_search.log`. All S fail with spoof errors -> the 10.13 offsets are the suspect; all S fail
  without errors -> the fakes do not fool this filter, go to path B (needs the person's OK).


## 9. Update 2026-10-25 (v0.15.3): the first candidate that opened anything

- **[measured] Log of 2026-10-25 (v0.15.2, 18 candidates, 19 hosts).** Controls: direct 3/19 (curl 28 x16), ciadpi
  with no desync 3/19. The wire probe asked ONE address (142.251.153.4) with both names: no TCP handshake for
  either -> the old verdict "address or route blocked, no ClientHello trick can help". Then **S3** (sing-box
  `tls_spoof` www.google.com `wrong-sequence` + `tls_fragment`) opened **6/19** (curl 28 x13). Every other S line
  (the fake alone with wrong-sequence / md5 / checksum / ack / name ya.ru, fragments alone, fake + TLS-record
  fragments) and all ten M lines: probe fail (curl 28 on www.youtube.com and i.ytimg.com). Not recorded: which
  3 hosts pass directly, which 6 pass through S3, and their times - `mean-s` printed 0.00 for six passed hosts,
  which a real TLS page load cannot give. [inferred] either the time is not parsed for these requests or the
  successes are not full page loads; v0.15.3 logs `passed: host http/bytes/secs` to settle it.
- **[inferred] What the log shows and what it does not.** One system address gets no TCP handshake (an IP or
  route drop is one explanation); it is not the only YouTube address (S3 opened others), so a verdict over one
  address was a wrong generalisation. The fake alone and the fragments alone fail while the two together open
  something: the filter needs both, which is the shape of every maintained zapret rule (section 2). It does NOT
  show that video plays - only that some of 19 hosts answered. Playback in YouTube mode is the next test.
- **[source] sing-box v1.14.4 (2026-10-23) vs v1.14.3 (`git diff`):** in `common/tlsspoof` only `raw_linux.go`
  changed (routing inheritance); the macOS spoofer and `tlsfragment` are unchanged -> no core bump for this.
- **[source] How sing-box fragments on macOS:** `common/tlsfragment/conn.go` cuts the first write at a random point
  inside each SNI label except the public suffix (www.youtube.com -> 2 cuts, 3 segments). Between segments
  `wait_darwin.go` waits for the ACK (`SO_NWRITE`) and sleeps the fixed `tls_fragment_fallback_delay` (default
  500 ms) only when the ACK came within 20 ms (a near cache or a transparent proxy).
- **[source] zapret catalogue re-read** (Flowseal/zapret-discord-youtube HEAD `176f56d`, 2026-10-20, 23 .bat): the
  google-list TCP/443 rules are the families of section 2 (hostfakesplit x4 with `ts` + `host=www.google.com`,
  fake+multisplit seqovl681 `ts`, fake `ts`/`badseq`, fake+fakedsplit, fake+multidisorder); none is a plain
  split. [source: Discussion #251, comments of 2026-05-30 and 2026-06-03] after the 2026-05-28 TSPU update users
  moved `googlevideo.com` out of the google list into its own rule: `hostfakesplit` + `ts` +
  `host=www.google.com`, repeats=4. ByeDPI HEAD is still `ba53229`; SpoofDPI HEAD is `0b49eaf` (it was `eb07db9` at
  v1.5.4; the difference was not read).
- **[summary] User reports, October 2026 (not primary, single comments):** Zapret-Manager #1169 (2026-10-21) - seven
  googlevideo CDN hosts "are cut over TCP without a VPN, zapret does not break through"; Discussion #251
  (2026-10-22) - a comment advises excluding 142.250.0.0/15 from any VPN/proxy (the snippet does not say why;
  read the thread before using it - it is NOT evidence of an IP drop); zapret-wiki articles of 2026-10-20
  (`ttk-youtube-ggc-october-2026`, `googlevideo-pcap-analysis-ttk-october-2026`, `ggc-googlevideo-how-it-works`)
  - titles only, NOT read (the wiki is blocked from Russian networks since 2026-10-19; re-read before quoting).
  The 142.251.153.4 of the log lies inside that /15 - a coincidence worth one line, no more.
- **[summary] How the TSPU follows a flow** (Habr 1009560 "the first 16 KB", Habr 1047442 and zapret wiki
  `dpi-tls-june-2026`; single-author observations that differ per operator): IP drop before the handshake -> SNI
  and ClientHello in the first packets -> behavioural rules (a freeze after ~16 KB / ~25 packets "tcp 16-20",
  connection rate, subnet + fingerprint combinations). Hypotheses for this network. A handshake that completes
  and then stalls is a different failure from "no handshake"; the success rule already fails a chunked body that
  stops under 32 KB.
- **What v0.15.3 does.** (1) The wire probe asks up to 4 addresses; when every system address is dropped at TCP it
  asks DoH for others and, if one answers, uses DoH names for the run and at runtime (`_sysAddrBlocked`).
  (2) S list rebuilt around the working combination - S1 = google/badseq/frag [measured 6/19]; S2 checksum;
  S3 md5; S4 ack; S5 fake name ya.ru; S6 max.ru; S7 S1 with a 40 ms pause [inferred]. The old S1, S2, S4-S8 are
  removed as measured dead; the old S3 line is the new S1. (3) `passed:` and `vs no bypass:` in the log.
- **Gate for the next step (read the next `dpi_search.log`):** (a) the `wire:` rows per address and the DoH rows -
  is any address reachable; (b) the `passed:` line of S1 - http codes, bytes, seconds: real page loads (hundreds
  of ms, kilobytes) or artefacts (0.00 s); (c) which of S2-S7 open hosts too. S1 real -> choose it and test
  playback in YouTube mode (googlevideo is the part users report as cut). Every address dropped at TCP, DoH
  addresses included -> path B (needs the person's OK).
- **Do not (added):** conclude "no trick can help" from one address; treat a count of hosts as playback; re-add
  the fake-only or fragments-only S lines.


## 10. Update 2026-10-26 (v0.15.4): three suggestions, checked

The person suggested: disable IPv6 completely; "fragmentation with noises"; Google / Cloudflare DNS over DoT and DoH
only. Each was checked against sources and, for configs, against a real `sing-box check` / `sing-box run` 1.14.3
(Linux build, same option code as the macOS one). Result: one applied as a test, one not applicable, one applied as
a measurement.

- **IPv6 - tested per family, not switched off.** [source] sing-box's macOS spoofer supports IPv6
  (`common/tlsspoof/raw_darwin.go`: the kernel builds the IPv6 header on a raw AF_INET6 socket), so there is no
  technical reason for the fake to fail on v6. [source] ciadpi already runs with `-X` (IPv4 only). [measured gap]
  the 2026-10-25 run could not say which family S3 used: sing-box resolves A and AAAA, the wire probe and curl
  asked IPv4 only. No source found says whether the TSPU filters IPv6 differently; one blog line "zapret works only
  with IPv4" is wrong in general and is not evidence. System-wide `networksetup -setv6off` was rejected: it changes
  the person's network settings, needs admin rights, hits every app, and is unnecessary when the family can be
  pinned per dial. **Applied:** S8 = S1 + `ip=4`, S9 = S1 + `ip=6` (outbound `direct` with `domain_resolver`
  `{server, strategy: ipv4_only|ipv6_only}`, rule action `route` - which carries the same `tls_*` fields); the log
  gets `wire6:` rows (the first AAAA, both names) and a `wire6 verdict:`. [measured here, Linux] the v4 inbound
  reached github.com (HTTP 200), the v6 one failed with `lookup github.com: empty result` - the strategy steers
  the dial; `tls_fragment_fallback_delay: "40ms"` is a valid duration (a bare "40" is rejected).
  [caveat] `sing-box check` silently ignores unknown keys; key names were taken from `option/rule_action.go`.
- **"Fragmentation with noise" - not applicable to TCP/443.** [source] Xray `freedom`: `fragment` slices the TCP
  stream / the TLS hello, `noises` is **UDP** noise sent before a UDP connection (Xray-docs-next, freedom). Raketa
  proxies TCP only (the HTTP/SOCKS system proxy carries no UDP; browsers fall back from QUIC to TCP). The TCP
  analogue of noise is the fake ClientHello - which is S1-S9. sing-box exposes no repeat count for it (zapret's
  `repeats=6`). No change.
- **DNS over DoT/DoH only - DoH stays; DoT is measured.** [measured, 2026-10-09] DoH 8.8.4.4 answers, DoH 1.1.1.1
  does not; [source, zapret wiki per section 4] 8.8.8.8 stopped answering over TCP on 2026-07-03. DNS is not where the
  filter is (log 2026-10-09: DoH addresses 3/19 = system 3/19). 0.15.3 already switches the run and the YouTube mode
  to DoH when no system address completes a TCP handshake. "Encrypted DNS only" as a standing policy was not applied:
  it adds a dependency on resolvers that are being blocked one by one, for no measured gain. DoT was never measured, so
  v0.15.4 logs `dns: tcp/853 (DoT)` and `dns: tcp/443 (DoH)` connect times for every resolver. If DoH is dead and 853
  alive, a DoT server (`type: tls`, `server_port: 853` - validated by `sing-box check`) is a small runtime change.
- **Gate for the next step:** the `wire6 verdict` line; `dns: tcp/853` next to `tcp/443`; S8 vs S9 vs S1 in the
  results (and their `passed:` lines). If S9 opens hosts S8 does not, IPv6 is the path; if S1 = S8, the family
  was IPv4 all along.


## 11. Update 2026-10-27 (v0.16.0 log analysed; v0.16.1)

- **[measured] What the person sent was the TAIL of `dpi_search.log`** (S7-S9, M1-M10, the sb log); the head (controls,
  `wire:` / `wire6:` / `dns:` rows, S1-S6) was not sent, so nothing below says anything about them.
  S7 8/19 and S8 7/19 (control 3/19, `vs no bypass: +5 / +4`); S9 `probe fail 7x2` and the sb log shows `dial tcp
  [2a00:1450:...]:443: connect: no route to host` and the same for `[2001:4860:...]` on outbound `d8` (= S9, 0-based):
  **this Mac has no IPv6 route**, IPv6 is closed as a direction. The 10 M lines are `probe fail 28x2` as before.
- **[measured] S7 opened: googleapis.com, googleusercontent.com, i.ytimg.com, i9.ytimg.com, jnn-pa.googleapis.com,
  youtubei.googleapis.com, yt3.googleusercontent.com, yt4.ggpht.com** - all HTTP 400/404/405, 1.1-1.6 KB bodies (Google's
  error page for `/`): a completed TLS exchange, not a page. By elimination from the 19-host list the 11 that fail are
  youtu.be, youtube.com, signaler-pa.youtube.com, yt3.ggpht.com, manifest.googlevideo.com and the six googlevideo nodes.
  S8's set is the same minus youtubei.googleapis.com (one 5 s timeout flips: noise exists). **Not one youtube.com,
  youtu.be or googlevideo host opened in any of the three candidates seen.** yt3.ggpht.com fails while yt4.ggpht.com
  opens under the same candidate (one pair, one run): not explained by a name rule alone.
- **[source: code] Why the app said "found".** `found` = candidates with at least one host open; no key host was
  required. Fixed in v0.16.1 (handoff section 25). The log's last line said `5 working of 19 tested`; "8" is S7's host count.
- **[open] `mean-s 0.00` on every pass.** Either a parse artefact (a decimal comma; the app is started by launchd, so a
  C locale is the expectation, not a fact) or real answers from a near edge (a few ms of RTT). v0.16.1 logs the raw tokens.
- **[summary] zapret wiki, read in full:** `wiki2.zapret.moe/DPI/ggc-googlevideo-how-it-works` and
  `.../ttk-youtube-ggc-october-2026` (both of 2026-10-20; community articles with the authors' own measurements - one
  Moscow host, one Netherlands server - single source, not independent). (a) The player gets googlevideo node names from
  the YouTube page/API according to the client's address (ISP Google Global Cache nodes, e.g. inside Transtelecom);
  sending only `*.googlevideo.com` through a VPN is described as futile when the page was fetched directly and handed
  Russian nodes - page and nodes should leave through the same exit. (b) From abroad to a Russian node, a ClientHello with
  a lowercase `...googlevideo.com` SNI is silently dropped while `...googlevideo.COM`, `googlevideo.net`, `ya.ru`,
  `www.youtube.com` pass; splitting the hello into 2-3 segments does not help (the box reassembles). That is the
  opposite direction to ours and says nothing about subscribers; [inferred] a proxy cannot use it anyway - the TLS Finished
  covers the ClientHello bytes, so a rewritten SNI breaks the handshake. (c) Nodes accept any SNI from Moscow, so a stall
  that depends on the name lies on the path. (d) Plain UDP DNS to 8.8.8.8/8.8.4.4/1.1.1.1/1.0.0.1 is answered by RIPN
  resolvers in some networks, DoH to Google/Cloudflare works (consistent with section 4). (e) A green handshake test does
  not prove video - the same flaw our success rule had. The `Runnin4ik/ggc-russia` repository came up in search: snippet
  only, NOT read.
- **[inferred] What this leaves.** On this network the fake + fragments combination opens non-YouTube Google names and not
  the three blocked ones. Two explanations stay open and v0.16.1 separates them: the three names are blocked by name
  behind something stronger than our fake (then zapret's `hostfakesplit` + `ts`, unavailable on macOS - sections 2 and 8 -
  is what is missing), or their ADDRESSES are the problem (then pinning another Google address in the YouTube mode would
  open them without any trick). Gate: the `hostwire:` and `swap:` rows of the next full log. Fails everywhere -> path B.
- **Do not (added):** offer a candidate as "working" when only non-key hosts opened; read `0.00s` as a result in either
  direction; conclude anything about S1-S6 or the controls from a log tail.


## 12. Update 2026-10-28 (v0.16.1 full log; v0.16.2)

- **[measured] The full log (head included this time).** `wire verdict: SNI filter` - all 4 system addresses of
  www.youtube.com complete TLS for SNI www.google.com and stall (TCP up, no ServerHello) for SNI
  www.youtube.com. `wire6 verdict:` the same over the host's only IPv6 address - filtered identically, not an
  IPv4-only effect. `hostwire:` direct, per key host: youtu.be, youtube.com, signaler-pa.youtube.com and
  manifest.googlevideo.com all stall on their own name and complete for www.google.com at the SAME address;
  two googlevideo rr-nodes got `curl 60` (cert mismatch) for the www.google.com probe - a probe artefact, not
  a finding - but still stall on their own name.
- **[measured] `swap:` - the decisive experiment.** www.youtube.com, SNI unchanged, pinned to its own address,
  to i.ytimg.com's address and to googleapis.com's address - **fails everywhere, direct AND through S1**
  (curl exit 28 in all six cells). Same for a googlevideo node. **The block does not move with the address.**
  Combined with `hostwire:`, this closes the "maybe it's the address" branch of section 11's open question for
  www.youtube.com specifically: it is blocked by its SNI content, full stop, at every address tried, under the
  one fake (google.com) the swap test used.
- **[measured] Fake identity changes the outcome.** Of the 19 hosts, S1/S7/S8 (fake=www.google.com,
  wrong-sequence+frag) opened 8/7/8 total hosts but **0 key hosts** every time (only ytimg/googleapis/
  googleusercontent/ggpht/youtubei - error pages, not youtube.com/youtu.be/googlevideo). S6 (fake=max.ru)
  opened 1 key host (one googlevideo rr-node). **S5 (fake=ya.ru) opened 4 key hosts** - all googlevideo
  CDN nodes (rr1---sn-4axm-n8vs, rr1---sn-ug5onuxaxjvh-n8v6, rr1---sn-ug5onuxaxjvh-p3ul,
  rr10---sn-gvnuxaxjvh-304z) - **still never youtube.com, youtu.be, signaler-pa.youtube.com or
  manifest.googlevideo.com**, under any of the three fakes tried. First time any key host opened at all.
- **[source] Flowseal/zapret-discord-youtube, re-read 2026-10-28 (HEAD `176f56d`, 2026-10-20 commits).**
  `bin/` now ships `tls_clienthello_www_sferum_ru.bin`; the google-hostlist catalogue (same 21-rule shape as
  section 2) uses it in **73** of the TCP/443 google-list rules versus **62** for `www_google_com.bin` - the
  2026-10-20 commit message is literally "replaced onetrust fake". A `www.sferum.ru`/`max.ru`/`ya.ru`-shaped
  fake (a short, domestically-reachable Russian site) is now the community's majority choice over
  www.google.com for this exact hostlist. This is independent of our own S5 > S6 > S1 ordering but points the
  same way. [source] `nfqws` docs (bol-van/zapret `readme.en.md`): `rndsni`/`sni=<sni>` fake mods exist
  precisely because a fixed, well-known fake identity can itself become a detection signature over time -
  consistent with google.com fading as the community's default.
- **[inferred, open] Why S2-S4 (wrong-checksum/md5/ack) show `probe fail 28x2` - every host, not a partial
  result.** Two explanations stayed open after the 2026-10-27 tail; the full log does not settle it either,
  because every S line but the ip=4/ip=6 pair shared the generic "direct" outbound and sing-box's own
  connection-error log names only the outbound tag (`route/conn.go: "... using outbound/" + type + "[" + tag +
  "]"`), never the inbound - an ERROR line could not be attributed to a candidate. zapret's own docs (section
  "Fakes" of readme.en.md) document a closely analogous failure for `badsum`: dropped by any NAT/firewall that
  validates checksums (`net.netfilter.nf_conntrack_checksum`), which would explain wrong-checksum but not
  wrong-md5/wrong-ack by the same mechanism - a single environmental explanation for all three is not yet
  justified. v0.16.2 gives every candidate its own outbound tag so the next log carries the actual ERROR line.
- **What v0.16.2 does** (handoff.md section 26): S10 = fake www.sferum.ru (same wrong-sequence+frag
  combination); every S candidate gets its own outbound (attributable errors); `sb candidate errors:` block
  for any S line whose probe failed on every host; `keyHostDiagnostics:`/`swap:` now run through the
  highest-scoring candidate of the run (S5 on 2026-10-28) instead of always S1.
- **Gate for the next step:** the `sb candidate errors:` lines (why S2-S4 die); S10's key-host count against
  S5's 4; the new `swap:` rows (now through S5-or-better) for www.youtube.com and a googlevideo node - if
  youtube.com still fails at every address through the best fake found, every identity tried (google.com,
  ya.ru, max.ru, sferum.ru) is beaten by name for that specific domain, and the open directions become
  `hostfakesplit`-style host segment faking (needs packet interception, unavailable on macOS - sections 2, 8)
  or path B (needs the person's OK).
- **Do not (added):** assume wrong-checksum/md5/ack fail for the same reason as each other without the error
  line; run `keyHostDiagnostics`/`swap` through a fixed candidate again now that the best one is picked live;
  treat S1's 0-key-host result as representative of "fakes don't work" - S5 already disproves that for
  googlevideo nodes.

## 13. Update 2026-11-25 (v0.18.1): igareck (two repos), 2dust/v2rayN, sing-box source

Asked: look at 2dust/v2rayN and igareck/vpn-configs-for-russia for anything useful. Read the code / lists directly
(shallow clones, 2026-11-25); the README claims are single-author summaries.

- **[source] igareck/anti-dpi-for-russia (HEAD `6ebb6cb`, 2026-11-04).** A CLI wrapper around bol-van's zapret2, Windows and Linux builds only (484 strategies: 45 "Golden", 439 "Silver", 23 families). Its purpose is to bring public VPN subscriptions and Tor bridges back to life; YouTube without a VPN is called a bonus. No macOS build. It also says a strategy that passes its YouTube check does not necessarily help VPN configs: the user measures with a latency test of a subscription before and after. [inferred] Same family as sections 2 and 9 (interception-based desync); the tool that the community uses against the TSPU is one macOS cannot run, and its authors treat the VPN server connections themselves as filtered at the wire, not only YouTube.
- **[summary, single author] igareck/vpn-configs-for-russia README (HEAD `0a92c93`, 2026-11-25).** Claims that since 2026-09-01 the TSPU throttles public VPN on weekdays about 11:00-23:00 Moscow time, with weekends and 23:00-11:00 better. One operator's observation; if true a single log cannot separate it from a strategy effect, so note the time of day when reading the next log. Also: "SNI subscriptions" (Reality with an allowed name) beat only SNI blocks, not CIDR blocks, and mobile operators no longer apply SNI-only blocks. That is server-side (Reality `serverName` / `dest`); nothing to do in the client.
- **[measured on their published lists, secondary - the lists are filtered by their own tests from a Russian server; public links are a biased sample].** `BLACK_VLESS_RUS.txt`: 248 vless links, 242 `security=tls` (ws 173, xhttp 68; ports 443 / 8443 / 2083) and only 6 Reality (all `tcp` + Vision). The mobile whitelist list: 30 Reality of 45 (SNI id.vk.com x10, ya.ru x5, ...). [inferred] What survives their tests is mostly CDN-fronted TLS with ws / xhttp, while public Reality-to-IP servers are rare. Raketa: sing-box 1.14.3 has `ws` but no XHTTP (transport enum: http, ws, quic, grpc, httpupgrade), so ws+TLS links already work and xhttp ones are counted as skipped (RKSubscription). No change; it only says that ws+TLS (CDN) is the thing to try on the server side if Reality to the IP is cut.
- **[source] sing-box v1.14.3 limits (re-read).** `common/tls/reality_client.go:62` returns "spoof is unsupported in reality" and the file has no fragment code; the route-level `tls_fragment` / `tls_spoof` are applied only in `route/conn.go` (ConnectionManager, lines 132-136), i.e. on connections sing-box dials itself. So neither can touch the VLESS+Reality handshake to the VPN server (same as handoff section 28 for fragment). v2rayN does set `tls.fragment` + `record_fragment` on the outbound TLS for sing-box (SingboxOutboundService.cs:465) and has an optional route rule `tls_record_fragment` for all TLS (SingboxRoutingService.cs:136-161): same limits. Karing's settings in the igareck README say to leave fragmentation off (slower, meant for aggressive DPI).
- **[inferred, untested] One idea that is new.** Give the VLESS dial to the server the same fake + fragment treatment by chaining it: the VLESS outbound gets `detour` = a local SOCKS outbound pointing at a SOCKS inbound of the same sing-box, and a route rule for that inbound applies `tls_spoof` (www.google.com, wrong-sequence) + `tls_fragment` and goes `direct`. The Reality ClientHello then passes through the ConnectionManager that does the spoofing. [measured here, Linux build 1.14.3] `sing-box check` accepts such a config (a dummy server). Not run against a filter; it touches VLESS / routing, so it needs the person's explicit OK and a test with a real server first. Open points: whether a fake ClientHello with SNI www.google.com in front of a Reality hello is ignored by the server (a wrong-sequence packet should be dropped by the kernel; not tested), and whether the TSPU's verdict on the VPN IP is made from the first packet at all (an IP drop is beyond any ClientHello trick, section 9).
- **[source] urltest in the clients.** v2rayN: `interrupt_exist_connections` false, `tolerance` 5000 only in its "fallback" mode; Karing (per the igareck README) switches only when the current node degrades, and says the gstatic `generate_204` URL is sometimes unstable. Relevance: none now - «Авто» was removed in v0.18.1 at the person's request.
- **Do not (added):** treat the public lists or their counts as evidence of what works from the person's network; propose the chain idea as done or working before a run against a real server; re-add «Авто».

## 14. Update 2026-11-25 (v0.19.0): the DPI hop - built and tested in a lab

The person approved the chain idea of section 13 without a tick. Design and safety nets: handoff section 30.

- **[measured here, Linux build of sing-box 1.14.3, root]** A local lab: a VLESS + Reality + Vision server (its
  handshake `dest` a local TLS server), a client with the uTLS chrome fingerprint, `curl` through its mixed
  inbound to a local HTTP server. Plain client: HTTP 200, 5-20 ms. The same client with the hop (`detour` ->
  SOCKS outbound -> local SOCKS inbound -> route-options `tls_spoof` ya.ru wrong-sequence + `tls_fragment`,
  fallback delay 40ms -> `direct`): HTTP 200 on every request, no `tls_spoof` error in the log, 50-95 ms per
  new connection (the loopback ACK comes within 20 ms, so each of the two pauses costs the 40 ms cap). Server
  given by name and by address: both work (`dns: exchanged` lines are DEBUG). `sing-box check` accepts the
  config; an unknown key is rejected, which is what makes the "core does not know the option" fallback work.
- **[not verified]** That the fake packet actually left the interface (no capture was taken); what the TSPU does
  with a flow that starts with an allowed name; macOS (`pcblist_n` offsets on 10.13, the root helper); the
  cost on a real route (about 2 round trips per new connection); the effect on this network at all.
- **[inferred] The fake name.** ya.ru follows the YouTube measurements (S5 opened the key hosts, section 12).
  The target here is a VPN server, not a YouTube name, so the choice is a guess; a fake equal to the real
  SNI would fool nothing, so google.com is used then. The community supports the direction (igareck/anti-dpi
  runs desync against VPN server connections, section 13) but on Windows / Linux with other strategies.
- **Gate for the next step:** the person's own use. If connections get slower without being more stable,
  switch the hop off (`RaketaHopOff`) and say so; if the VPN comes up where it did not, note the time of day
  (section 13, the weekday throttling claim). A log with `tls_spoof setup` means the Mac cannot do the fake.
- **Do not (added):** claim the hop helps before a run on the person's network says so; widen the hop rule
  beyond the VPN server (it is a local listener that dials `direct`).

## 15. Update 2026-11-27 (v0.20.0): FlClashX (it is mihomo), sing-box 1.14.5

- **[source] pluralplay/FlClashX (HEAD `a9bbb66`, 2026-11-18, app v0.5.8).** A Flutter/Dart client, a fork of
  chen08209/FlClash v0.9.2; the engine is MetaCubeX **mihomo v1.19.34** (`core/go.mod`) in a Go wrapper with a vendored
  sing-tun - not a core of its own. What it adds is on the client side: subscription headers (`flclashx-*`), HWID,
  dashboard and service checks, macOS menu-bar mode. Its changelog (0.5.8) says the macOS core is built with Go 1.26
  and runs on macOS 12 Monterey: it does not target 10.13. [inferred] Its stability comes from the client and the
  profile handling, not from a core that Raketa could swap in.
- **[source] mihomo v1.19.34 has no desync.** A grep of the tag for spoof / desync / fake client hello / TLS or record
  fragment finds only unrelated hits (sudoku, openvpn, a sniffer test). Nothing like sing-box's `tls_spoof` +
  `tls_fragment`, the one lever that ever opened anything here (sections 9, 12). Its releases have darwin-amd64
  `-go120` assets (release page); [not verified] whether one runs on 10.13.
- **Decision: no second engine.** It would need a YAML generator for every path (plain, RU with its rule sets, the
  YouTube mode, the DPI search, the hop, the preflight) and would drop the DPI lever. Instead v0.20.0 lets the person
  choose among sing-box versions (handoff section 31).
- **[source] sing-box v1.14.5 vs v1.14.3 (`diff -r`, shallow clones of the tags).** `common/tlsspoof`: only
  `raw_linux.go`; `common/tlsfragment`, `option/tls.go`: unchanged. `route/conn.go` changed (parallel dial, the first
  write is waited for differently), `option/rule_action.go`: the `direct` rule action is gone (Raketa writes `route` +
  the outbound tag `direct`, never that action) and `fallback_delay` became a duration (Raketa does not write it).
  [measured here, Linux builds of 1.14.5 as server and client] the configs `RKNet` generates for the hop pass `check`
  and give HTTP 200 with the server given by address, by name and in upper case; about 90 ms per new connection as
  under 1.14.3. The release notes of 1.14.5 (NaiveProxy update, Linux desktop package) mention nothing else.
- **[measured]** SHA-256 of `sing-box-1.14.5-darwin-amd64-legacy-macos-10.13.tar.gz`: `522d57606beecc2147954b476df7e25f5ffd2cde9a005c12db8dd48762578ae8`; the same method on the
  1.14.3 archive reproduces the pinned `5deb29ed...d112`.
- **Do not (added):** propose mihomo / Clash cores again without a measured reason; bump the core without recomputing
  the archive hash and re-running `check` on the generated configs.


## 16. Update 2026-12-02 (v0.21.0): tls_spoof + tls_fragment at the end of 2026, read in source

- **[source] sing-box tags (git ls-remote, 2026-12-02).** Newest stable v1.14.7; 1.15.0 is alphas (alpha.16).
  `diff -r` of `common/tlsspoof` and `common/tlsfragment` between v1.14.5, v1.14.7 and v1.15.0-alpha.16: **identical**.
  `route/conn.go` 1.14.5 -> 1.14.7: only the parallel-dial signature (network strategy). `option/rule_action.go` /
  `option/tls.go` 1.14.7 -> alpha.16: whitespace (gofmt). No new spoof method, no repeat count, no new fragment mode.
- **[source: docs, sing-box.sagernet.org rule_action / tls]** `tls_fragment`: "due to poor performance, try
  `tls_record_fragment` first, and only apply to server names known to be blocked"; on Linux, Apple platforms and
  Windows the wait between pieces is detected from the ACK, otherwise `tls_fragment_fallback_delay`. `tls_spoof`: Linux,
  macOS, Windows, root on macOS; macOS methods wrong-sequence / wrong-checksum / wrong-ack / wrong-md5.
- **[source] How the cost arises on macOS (`tlsfragment/conn.go`, `wait_darwin.go`).** The first write of the dialed
  connection (the Reality ClientHello, through the hop) is cut at a random point inside each label of the SNI except the
  public suffix: `ya.ru` -> 1 cut (2 pieces), `www.microsoft.com` -> 2 cuts. After each piece `writeAndWaitAck` polls
  `SO_NWRITE` every 10 ms until the data is acknowledged, and if that took <= 20 ms it sleeps `fallbackDelay` on top
  (a transparent proxy would ACK locally). So per new connection: about one RTT rounded up to 10 ms per cut, plus the
  fallback delay per cut on a near server. `tls_record_fragment` alone writes once with no wait. [inferred] A new
  connection to the server costs (cuts x (RTT + up to 40 ms)); VLESS without mux opens one per proxied connection.
  Not measured on macOS: the sandbox has Linux only.
- **[source] Failure strings (`route/conn.go:149`, `raw_darwin.go`).** Every refusal to prepare the fake is logged as
  `tls_spoof setup: <cause>`. Causes: `open AF_INET6 SOCK_RAW`, `bind`, `sysctl kern.osrelease`, `sysctl
  net.inet.tcp.pcblist_n`, `unexpected kern.osrelease format`, `wrong-timestamp is not supported on macOS`, address
  family / conn type errors - structural; and `connection <src>-><dst> not found in pcblist_n` - the lookup of one
  connection. The v0.19.0 rule "one `tls_spoof setup` line switches the hop off for good" therefore also fired on a
  one-off race. v0.21.0 separates the two (handoff section 32).
- **[inferred] Why no default was changed.** The only measured evidence on this network: fake + TCP fragments with a 40 ms
  cap opened more hosts than with the 500 ms default (S7 8/19 vs S1 6/19, sections 9 and 11); fake + record fragments
  alone opened nothing (section 9). The VPN server is a different target, so the knobs exist to test it (`RaketaHopRecord`
  first: if the VPN still comes up, the hop got cheaper for free).
- **Do not (added):** lower the delay or switch to record fragments by default without a run on the person's network;
  treat the lookup miss as proof that the Mac cannot spoof; re-add the YouTube mode or ciadpi.
