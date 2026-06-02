#!/usr/bin/env bash
#
# check-dns.sh — macOS DNS / tunnel hijack diagnostic
#
# Use this when your Mac has no internet but the gateway pings fine, or when
# DNS resolution fails / browsers spin. It surfaces the most common cause:
# a VPN / mesh-tunnel (NordVPN, Tailscale, ZeroTier, WireGuard, etc.) creating
# a utun interface and injecting its own nameserver at the TOP of the resolver
# list, outranking the DNS you set manually.
#
# Read-only by default — it changes nothing. Pass --fix to also re-assert
# 8.8.8.8 / 1.1.1.1 on Wi-Fi and flush the DNS cache (needs sudo).
#
# Usage:
#   ./check-dns.sh          # diagnose only
#   ./check-dns.sh --fix    # diagnose, then restore DNS + flush cache
#
# Background: macOS ignores /etc/resolv.conf for most lookups — `scutil --dns`
# is the source of truth. A tunnel resolver shown as nameserver[0] on a utunN
# interface, sitting above your en0/en1 entry, is the thing breaking you.

set -u

FIX=0
[ "${1:-}" = "--fix" ] && FIX=1

hr() { printf '\n===== %s =====\n' "$1"; }

hr "utun (tunnel) interfaces — which VPNs have a live tunnel"
ifconfig | grep -A3 'utun' || echo "no utun interfaces"

hr "Resolver order (scutil --dns) — TOP entry wins"
echo "Look for a 100.x / 10.x nameserver on a utunN interface ABOVE your en0/en1."
echo "  100.64.0.0/10 -> CGNAT range (NordVPN Meshnet, Cloudflare WARP, etc.)"
echo "  100.100.100.100 -> Tailscale MagicDNS (usually benign, forwards upstream)"
echo
scutil --dns | grep -E 'nameserver|if_index' | grep -v '::'

hr "Wi-Fi DNS you set manually"
networksetup -getdnsservers Wi-Fi

hr "Tunnel / VPN processes currently running"
ps aux | grep -iE 'tailscale|nordvpn|nordlynx|telio|zerotier|wireguard|wg-|openvpn|warp' | grep -v grep \
  || echo "none running"

hr "Tunnel-related launchd jobs (auto-launch on boot)"
launchctl list | grep -iE 'tailscale|zerotier|wireguard|openvpn|warp|nordvpn|vpn|tunnel|utun' \
  || echo "none"

hr "Routes pointing at a tunnel"
netstat -rn | grep -E '100\.64|100\.100|10\.5|utun' || echo "none"

hr "Live resolution test"
echo "ping google.com:"
ping -c 3 google.com
echo
echo "curl https://www.cloudflare.com:"
curl -sS -o /dev/null -w "  HTTP %{http_code}  resolved_ip=%{remote_ip}\n" https://www.cloudflare.com \
  || echo "  curl failed"

if [ "$FIX" -eq 1 ]; then
  hr "FIX: restoring DNS to 8.8.8.8 / 1.1.1.1 and flushing cache (sudo)"
  sudo networksetup -setdnsservers Wi-Fi 8.8.8.8 1.1.1.1
  sudo dscacheutil -flushcache
  sudo killall -HUP mDNSResponder
  echo "Done. Re-checking resolver order:"
  scutil --dns | grep nameserver | grep -v '::'
  echo
  echo "NOTE: --fix only restores the DNS you set on Wi-Fi. If a tunnel resolver"
  echo "is still on top of scutil --dns above, DISCONNECT that VPN (or turn off"
  echo "its DNS override) — the resolver order is controlled by the tunnel, not"
  echo "by networksetup."
fi
