#!/bin/zsh
# Xbox controller -> Mac mini Bluetooth fixer (Iron Bay, Dec 2026)
# Run:  zsh ~/gta-district-sim/tools/fix_xbox_bluetooth.sh
# Read-only checks + guided pairing. The only system change (restarting the Mac's
# Bluetooth service) asks first and needs your Mac password.

B=$'\e[1m'; G=$'\e[32m'; Y=$'\e[33m'; R=$'\e[31m'; C=$'\e[36m'; N=$'\e[0m'
say()  { print -r -- "$1"; }
ok()   { print -r -- "${G}  OK  ${N}$1"; }
warn() { print -r -- "${Y}  !!  ${N}$1"; }
bad()  { print -r -- "${R}  XX  ${N}$1"; }
ask()  { printf "%s" "${C}$1${N} "; read -r REPLY; }
pause(){ printf "%s" "${C}   Press Return when done...${N}"; read -r _; }

bt_info() { system_profiler SPBluetoothDataType 2>/dev/null; }
bt_state() { bt_info | awk -F': ' '/State:|Bluetooth Power:/ {print $2; exit}'; }
# prints "connected", "paired" (remembered but not connected) or nothing
xbox_status() {
  bt_info | awk '
    /Not Connected:[[:space:]]*$/ {sec="paired"; next}
    /Connected:[[:space:]]*$/     {sec="connected"; next}
    tolower($0) ~ /xbox/ { if (sec != "") { print sec; exit }; legacy=1; next }
    legacy && /Connected: Yes/ { print "connected"; exit }
    legacy && /Connected: No/  { print "paired"; exit } '
}
open_bt() { open "x-apple.systempreferences:com.apple.BluetoothSettings" 2>/dev/null || open -b com.apple.systempreferences; }

say ""
say "${B}IRON BAY  |  Xbox controller Bluetooth fixer for the Mac mini${N}"
say "------------------------------------------------------------"

# 1. macOS version
ver=$(sw_vers -productVersion); major=${ver%%.*}
if (( major >= 15 )); then ok "macOS $ver (Bluetooth + wired USB-C Xbox support)"
elif (( major >= 12 )); then ok "macOS $ver (Bluetooth supported; wired needs macOS 15)"
else warn "macOS $ver is old - update macOS first (System Settings > General > Software Update)"; fi

# 2. Bluetooth power
st=$(bt_state)
if [[ "$st" == On* ]]; then ok "Bluetooth is on"
else
  bad "Bluetooth looks off ('$st'). Turning it on in System Settings..."
  open_bt; say "   Switch Bluetooth ON in the window that opened."; pause
fi

# 3. Already paired?
xs=$(xbox_status)
if [[ "$xs" == "connected" ]]; then
  ok "Xbox Wireless Controller is already CONNECTED. You're done."
  say "   Start the game:  zsh ~/gta-district-sim/run_iron_bay.sh"; exit 0
elif [[ "$xs" == "paired" ]]; then
  warn "The Mac remembers an Xbox controller but it is not connected (stale pairing)."
  say "   Fix: in the Bluetooth window, hover 'Xbox Wireless Controller', click (i) > Forget This Device > Forget."
  open_bt; pause
else
  say "   No Xbox controller is paired with this Mac yet (expected)."
fi

# 4. Optional Bluetooth service restart
ask "Restart the Mac's Bluetooth service? Clears most 'can't see device' glitches. Needs your Mac password. [y/N]"
if [[ "$REPLY" == [yY]* ]]; then
  say "   Your mouse/keyboard may drop for ~5 seconds if they are Bluetooth."
  if sudo pkill bluetoothd; then sleep 6; ok "Bluetooth service restarted (state: $(bt_state))"
  else warn "Skipped (password not entered or command refused)"; fi
fi

# 5. Put the controller in pairing mode
say ""
say "${B}Get the controller ready:${N}"
say "  a. Fresh AA batteries or a charged pack (a weak battery can stop pairing)."
say "  b. If an Xbox console is nearby, switch it OFF or unplug it - the controller"
say "     will jump back to the console instead of the Mac."
say "  c. Press the Xbox button to turn the controller on."
say "  d. HOLD the small Pair button (top edge, next to the USB port) for ~3 seconds"
say "     until the Xbox logo FLASHES FAST.  (Slow flash = it's looking for a console.)"
pause
open_bt
say "  e. In the Bluetooth window, wait for 'Xbox Wireless Controller' under Nearby Devices"
say "     and click Connect. If it doesn't show within 20 s, hold Pair again."
say ""
printf "%s" "Watching for the connection (up to 2 minutes) "
for i in {1..40}; do
  if [[ "$(xbox_status)" == "connected" ]]; then
    say ""; ok "${B}Connected!${N} The Xbox logo should now stay solid."
    say "   Check buttons: System Settings > Game Controllers."
    say "   Start the game:  zsh ~/gta-district-sim/run_iron_bay.sh"
    exit 0
  fi
  printf "."; sleep 3
done

# 6. Still nothing
say ""; bad "No connection yet. Next fixes, in order:"
say "  1. Check the model: open the battery cover, read 'Model ####' on the label."
say "       1914 (Series X|S) or 1708 (Xbox One S)  -> Bluetooth works, keep going."
say "       1537 or 1697 (original Xbox One)        -> no Bluetooth; it cannot pair with a Mac."
say "  2. Update the controller firmware (Apple's own advice when an Xbox controller won't pair):"
say "       HP laptop: Microsoft Store > 'Xbox Accessories' app > plug the controller in"
say "       with a USB-C data cable > click 'Update required' if shown."
say "       Or on Johnny's Xbox: Settings > Devices & connections > Accessories >"
say "       pick the controller > ... > Firmware version > Update now."
say "  3. Run this script again."
say "  4. Quick fallback on this Mac: plug the controller in with a USB-C data cable"
say "     (macOS 15+ supports wired Xbox controllers - no Bluetooth needed)."
exit 1
