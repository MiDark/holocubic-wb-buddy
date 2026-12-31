@echo off
setlocal
cd /d "%~dp0"
echo === WB Buddy Windows local service installer ===
set "PY=py -3"
where py >nul 2>nul || set "PY=python"
%PY% -c "import sys; raise SystemExit(0 if sys.version_info >= (3, 9) else 1)" >nul 2>nul
if errorlevel 1 (
  echo Python 3.9+ was not found. Please install Python 3.9+ from python.org and check "Add python.exe to PATH".
  pause
  exit /b 1
)
set /p DEV_IP="Enter your HoloCubic device IP (e.g. 192.168.1.77): "
set DEV_IP=%DEV_IP: =%
if "%DEV_IP%"=="" (
  echo Device IP is required. Please run this script again and enter the prism IP.
  pause
  exit /b 1
)
%PY% -c "import ipaddress,sys; ip=ipaddress.IPv4Address(sys.argv[1]); raise SystemExit(0 if not (ip.is_loopback or ip.is_unspecified or ip.is_multicast or int(ip)==0xFFFFFFFF) else 1)" "%DEV_IP%" >nul 2>nul
if errorlevel 1 (
  echo Invalid IPv4 address. Please enter the prism's LAN IPv4 address, e.g. 192.168.1.77
  pause
  exit /b 1
)
rem Start bridge as a normal background process; no Startup folder entry is written.
start "WB Buddy Bridge" pythonw "%~dp0bridge\wb_bridge.py" --device "%DEV_IP%"
timeout /t 3 /nobreak >nul
%PY% -c "import urllib.request; urllib.request.urlopen('http://127.0.0.1:8765/state', timeout=4)" >nul 2>nul
if errorlevel 1 (
  echo Bridge did not respond on port 8765. Check if port 8765 is occupied by another program.
  pause
  exit /b 1
)
echo.
echo Bridge is running! Open http://%DEV_IP%/wb_buddy/ in your browser to sign in and finish pairing.
echo Note: no startup folder entry was added. After a Windows restart, run this script again to start the bridge.
echo Event hooks are NOT modified automatically. To add them manually, run:
echo   python "%~dp0bridge\install_hooks.py"
pause
