# CLAUDE.md

Project notes and durable context for Claude Code sessions.

## Host / network notes (Mac mini — AI_Trading_Automation)

### DNS hijack by VPN tunnels (resolved 2026-06-02)

**Symptom:** Mac mini has no internet over Wi-Fi while other devices on the
same network work fine. Gateway (`192.168.4.1`) pings with 0% loss, but DNS
resolution fails and browsers spin. `networksetup -setdnsservers Wi-Fi
8.8.8.8 1.1.1.1` appears to "revert."

**Root cause:** It never actually reverts. A VPN/mesh tunnel injects its own
nameserver at the **top** of `scutil --dns` on a `utunN` interface,
outranking the `en1` entry. macOS picks the top resolver, so manual Wi-Fi DNS
is shadowed, not overwritten. (`/etc/resolv.conf` is irrelevant on macOS —
`scutil --dns` is the source of truth.)

**This machine has THREE tunnel products that can each grab DNS:**
- **NordVPN** — the actual culprit. When connected (incl. stuck/half-connected
  state) it creates `utun5` (`10.5.0.2` NordLynx) and injects `100.64.0.2`
  (CGNAT range) as `nameserver[0]`. Helper daemon:
  `/Library/LaunchDaemons/com.nordvpn.macos.helper.plist`. Auto-connect,
  Meshnet, Threat Protection, and Custom DNS were all already OFF — the bug
  was a background connection left in a non-routing state.
- **Tailscale** — `io.tailscale.ipn.macsys` + system extension. Injects
  `100.100.100.100` (MagicDNS) as resolver #1 on `utun4`. Usually forwards to
  upstream fine, BUT it re-asserts itself as resolver #1 on **every network
  change**, and during a hotspot→Wi-Fi flip MagicDNS can choke before it
  re-establishes upstream — this is the "DNS breaks every time I switch
  networks" symptom (separate from the NordVPN one above). **Permanent fix:**
  `/Applications/Tailscale.app/Contents/MacOS/Tailscale set --accept-dns=false`
  — takes Tailscale out of the DNS path (resolver #1 stays 8.8.8.8/1.1.1.1 on
  all networks) while keeping the tunnel up (devices still reachable by their
  `100.x` IPs). Reversible with `--accept-dns=true`. Applied 2026-06-02.
- **`com.dashboards.tunnel`** — user LaunchAgent in `~/Library/LaunchAgents`
  (likely the trading-automation tunnel). Was not running. Left alone.

**Fix that worked:** Disconnect NordVPN → `utun5` drops → `100.64.0.2`
disappears → DNS works on `8.8.8.8/1.1.1.1`. Then
`sudo networksetup -setdnsservers Wi-Fi 8.8.8.8 1.1.1.1` +
`sudo dscacheutil -flushcache && sudo killall -HUP mDNSResponder`.

**Notes for next time:**
- NordVPN is still installed and usable — just don't leave it connected in the
  background. When connected, `100.64.0.2` on top of `scutil --dns` is normal.
- Only run one VPN at a time; last tunnel to connect wins the top resolver slot.
- Hard kill if NordVPN keeps relaunching on boot:
  `sudo launchctl bootout system/com.nordvpn.macos.helper` +
  `sudo launchctl disable system/com.nordvpn.macos.helper`.
- To stop Tailscale's MagicDNS override without disabling Tailscale: uncheck
  "Use Tailscale DNS settings" in the app (`--accept-dns=false`).

**Diagnostic:** run `./check-dns.sh` (read-only) or `./check-dns.sh --fix`.
