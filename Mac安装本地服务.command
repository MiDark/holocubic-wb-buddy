#!/bin/bash
DIR="$(cd "$(dirname "$0")" && pwd)"
cd "$DIR" || exit 1
pause() { read -r -p "Press Enter to close this window..." _; }
echo "=== WB Buddy macOS local service installer ==="
if ! command -v python3 >/dev/null 2>&1 || ! python3 -c 'import sys; raise SystemExit(0 if sys.version_info >= (3, 9) else 1)' 2>/dev/null; then
  echo "Python 3.9+ not found. Please install Python 3.9+ from https://www.python.org/downloads/ first."
  pause
  exit 1
fi
read -r -p "Enter your HoloCubic device IP (e.g. 192.168.1.77): " DEV_IP
DEV_IP="$(echo "$DEV_IP" | tr -d '[:space:]')"
if [ -z "$DEV_IP" ]; then
  echo "Device IP is required. Please run this script again and enter the prism IP."
  pause
  exit 1
fi
if ! python3 -c 'import ipaddress,sys; ip=ipaddress.IPv4Address(sys.argv[1]); raise SystemExit(0 if not (ip.is_loopback or ip.is_unspecified or ip.is_multicast or int(ip)==0xFFFFFFFF) else 1)' "$DEV_IP" 2>/dev/null; then
  echo "Invalid prism LAN IPv4 (not loopback/0.0.0.0/multicast): $DEV_IP"
  pause
  exit 1
fi
mkdir -p "$DIR/bridge/runtime"
# 仅作为普通后台进程启动桥接，不写入任何系统开机自启项（LaunchAgents）
nohup python3 "$DIR/bridge/wb_bridge.py" --device "$DEV_IP" >> "$DIR/bridge/runtime/manual.log" 2>&1 &
sleep 2
if ! python3 -c "import urllib.request; urllib.request.urlopen('http://127.0.0.1:8765/state', timeout=3)" 2>/dev/null; then
  echo "Bridge did not respond on port 8765. Check log: bridge/runtime/manual.log"
  pause
  exit 1
fi
echo ""
echo "Bridge is running! Open http://$DEV_IP/wb_buddy/ in your browser to sign in and finish pairing."
echo "Note: no login auto-start was added. After a Mac restart, run this script again to start the bridge."
echo "Event hooks are NOT modified automatically. To add them manually, run:"
echo "  python3 "$DIR/bridge/install_hooks.py"   # prints instructions and JSON to paste yourself"
pause
exit 0
