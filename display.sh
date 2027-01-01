#!/bin/bash

# What Panel.qml runs: reads the monitors, and tries, keeps or undoes a change to one.
#
#   display.sh state                       everything the panel shows, as JSON
#   display.sh try OUTPUT WxH@RATE on|off  switch the mode and HDR; undone after 15 seconds unless kept
#   display.sh keep                        save the change being tried
#   display.sh back                        undo it now
#   display.sh set quality|sound VALUE     change ~/.config/omarchy-glass.conf
#
# Nothing is saved until "keep", so undoing is a reload of Hyprland's own configuration, and so is a
# restart. The undo is a systemd timer, started before the change: it runs even if the shell has died.

set -uo pipefail

seconds=15
runtime="${XDG_RUNTIME_DIR:?}/omarchy-glass"
trial="$runtime/trial.json"
config="${XDG_CONFIG_HOME:-$HOME/.config}"
glass="$config/omarchy-glass.conf"
rules="$config/hypr/monitors.lua"
unit=omarchy-glass-undo
begin="-- omarchy-glass-settings: HDR, begin"
end="-- omarchy-glass-settings: HDR, end"

fail() {
  echo "$1" >&2
  exit "${2:-1}"
}

# One change at a time, so the timer and a press of Keep can't both win.
lock() {
  mkdir -p "$runtime"
  exec 9>"$runtime/lock"
  flock -w 10 9 || fail "busy"
}

monitor() {
  hyprctl monitors -j | jq -ec --arg name "$1" '.[] | select(.name == $name)'
}

is_hdr='((.colorManagementPreset // "") | startswith("hdr"))'

setting() {
  awk -F= -v key="$1" '
    /^[[:space:]]*\[/ { other = ($0 !~ /^[[:space:]]*\[General\]/); next }
    { name = $1; gsub(/[[:space:]]/, "", name) }
    !other && name == key { value = $2; gsub(/[[:space:]"]/, "", value) }
    END { print tolower(value) }' "$glass" 2>/dev/null
}

state() {
  local monitors current=false installed=false installer=false trying=null name glass_hdr=false
  monitors=$(hyprctl monitors -j) || fail "no answer from Hyprland"
  omarchy-screensaver-list 2>/dev/null | grep -qxF glass && installed=true
  command -v omarchy-screensaver-install >/dev/null && installer=true # from Omarchy 4.7
  # omarchy-glass-hdr shows the same glass through a host that can output HDR.
  name=$(omarchy-screensaver-current 2>/dev/null)
  [[ $name == "omarchy-glass-hdr" ]] && glass_hdr=true
  [[ $name == "glass" || $glass_hdr == "true" ]] && current=true
  [[ -f $trial ]] && trying=$(cat "$trial")
  jq -nc --argjson monitors "$monitors" --argjson trial "${trying:-null}" --argjson installed "$installed" --argjson installer "$installer" \
    --argjson current "$current" --argjson glassHdr "$glass_hdr" --arg quality "$(setting quality)" --arg sound "$(setting sound)" \
    '{$monitors, $trial, $installed, $installer, $current, $glassHdr, $quality, $sound}'
}

# Hyprland takes only a scale that divides the mode into whole pixels, in steps of 1/120.
clean_scale() {
  awk -v scale="$1" -v w="$2" -v h="$3" '
    function gcd(a, b, t) { while (b) { t = a % b; a = b; b = t } return a }
    BEGIN { g = gcd(w * 120, h * 120); k = int(scale * 120 + 0.5); if (k > g) k = g; while (g % k) k++; printf "%g\n", k / 120 }'
}

stop_timer() {
  systemctl --user stop "$unit.timer" >/dev/null 2>&1
  systemctl --user reset-failed "$unit.timer" "$unit.service" >/dev/null 2>&1
  return 0 # both fail when the timer is already gone, which is fine
}

undo() {
  local n
  for n in 1 2 3 4 5; do
    hyprctl reload >/dev/null && { rm -f "$trial"; return 0; }
    sleep 1
  done
  return 1
}

# Whether the monitor really is as asked. Hyprland quietly picks another mode when one fails.
is_as_asked() {
  monitor "$1" | jq -e --arg mode "$2" --argjson hdr "$3" '
    ($mode | capture("^(?<w>[0-9]+)x(?<h>[0-9]+)@(?<r>[0-9.]+)$")) as $m
    | .width == ($m.w | tonumber) and .height == ($m.h | tonumber)
      and ((.refreshRate - ($m.r | tonumber)) | fabs) < 0.5 and '"$is_hdr"' == $hdr' >/dev/null
}

try() {
  local output="$1" mode="$2" hdr="$3" info scale w h cm depth was white=""
  [[ $output =~ ^[A-Za-z0-9._-]+$ ]] || fail "unsafe monitor name"
  [[ $mode =~ ^([0-9]+)x([0-9]+)@[0-9]+(\.[0-9]+)?$ ]] || fail "not a mode: $mode"
  w=${BASH_REMATCH[1]} h=${BASH_REMATCH[2]}
  case $hdr in on) hdr=true ;; off) hdr=false ;; *) fail "HDR is on or off" ;; esac

  lock
  [[ ! -f $trial ]] || fail "a change is already being tried"
  info=$(monitor "$output") || fail "no such monitor: $output"
  jq -e --arg mode "$mode" '.availableModes | index($mode + "Hz") != null' <<<"$info" >/dev/null || fail "the monitor doesn't offer $mode"
  if $hdr; then
    jq -e '.hardwareDetails.hdr and .hardwareDetails.bt2020' <<<"$info" >/dev/null || fail "the monitor doesn't offer HDR"
  fi

  # Hyprland shows ordinary windows at 80 nits in HDR, which is dim, so turning it on sets 200 as well.
  # Someone's own HDR setup keeps its value.
  if $hdr; then
    white=$(jq -r "if $is_hdr then .sdrMaxLuminance // empty | floor else 200 end" <<<"$info")
    [[ $white =~ ^[0-9]*$ ]] || fail "unexpected answer from Hyprland"
  fi

  scale=$(jq -r '.scale' <<<"$info")
  [[ $(jq -r '"\(.width)x\(.height)"' <<<"$info") == "${w}x$h" ]] || scale=$(clean_scale "$scale" "$w" "$h")
  was=$(jq -r "$is_hdr" <<<"$info")
  cm=$(jq -r '.colorManagementPreset // "srgb"' <<<"$info")
  depth=$(jq -r 'if (.currentFormat // "") | contains("2101010") then 10 else 8 end' <<<"$info")
  if $hdr; then
    depth=10
    $was || cm=hdr
  elif $was; then
    cm=srgb depth=8 white=80 # Hyprland's own value
  fi
  [[ $cm =~ ^[a-z0-9]+$ && $scale =~ ^[0-9.]+$ ]] || fail "unexpected answer from Hyprland"

  # The undo first. Without it there is no change. It runs a copy, in case the plugin is removed meanwhile.
  cat "${BASH_SOURCE[0]}" >"$runtime/undo.sh" || fail "couldn't prepare the undo"
  stop_timer
  systemd-run --user --quiet --collect --unit="$unit" --on-active="$seconds" --timer-property=AccuracySec=100ms \
    --setenv=HYPRLAND_INSTANCE_SIGNATURE="${HYPRLAND_INSTANCE_SIGNATURE:-}" --setenv=PATH="$PATH" \
    bash "$runtime/undo.sh" back >/dev/null || fail "couldn't start the undo timer, so nothing was changed"

  jq -c --arg mode "$mode" --argjson hdr "$hdr" --argjson until "$(( $(date +%s) + seconds ))" --argjson cm "\"$cm\"" --argjson depth "$depth" --argjson scale "$scale" --argjson white "${white:-null}" '
    {output: .name, $mode, $hdr, $cm, $depth, $scale, $white, $until, position: "\(.x)x\(.y)", transform,
     was: {width, height, rate: .refreshRate, hdr: '"$is_hdr"'}}' <<<"$info" >"$trial.new" && mv "$trial.new" "$trial" || { stop_timer; fail "couldn't note the change"; }

  hyprctl eval "hl.monitor($(rule))" >/dev/null
  local n
  for n in {1..20}; do
    is_as_asked "$output" "$mode" "$hdr" && return 0
    sleep 0.2
  done
  undo && stop_timer
  fail "the monitor didn't accept it" 4
}

# The change being tried, as a Hyprland rule.
rule() {
  jq -r '"{ output = \"\(.output)\", mode = \"\(.mode)\", position = \"\(.position)\", scale = \(.scale), transform = \(.transform), bitdepth = \(.depth), cm = \"\(.cm)\"\(if .white then ", sdr_max_luminance = \(.white)" else "" end) }"' "$trial"
}

# Omarchy's saved monitor settings have no place for HDR, so it goes in hypr/monitors.lua, between two
# marks. Written through, not replaced, because the file may be a link into someone's dotfiles.
save_hdr() {
  local kept had=false
  [[ -f $rules ]] || fail "there is no $rules"
  grep -qxF -- "$begin" "$rules" && had=true
  kept=$(awk -v begin="$begin" -v end="$end" '$0 == begin { skip = 1 } !skip { print } $0 == end { skip = 0 }' "$rules"; echo x)
  kept=${kept%x}
  [[ -z $kept || $kept == *$'\n' ]] || kept+=$'\n'
  # Turned off: taking our own rule out is enough, unless HDR came from somewhere else.
  if [[ $(jq -r '.hdr' "$trial") == "true" ]] || ! $had; then
    kept+="$begin"$'\n'"hl.monitor($(rule))"$'\n'"$end"$'\n'
  fi
  printf '%s' "$kept" >"$rules"
}

keep() {
  lock
  [[ -f $trial ]] || fail "it had already gone back" 3
  local output mode hdr was same
  output=$(jq -r .output "$trial") mode=$(jq -r .mode "$trial") hdr=$(jq -r .hdr "$trial") was=$(jq -r .was.hdr "$trial")
  same=$(jq -r '(.mode | capture("^(?<w>[0-9]+)x(?<h>[0-9]+)@(?<r>[0-9.]+)$")) as $m
    | .was.width == ($m.w | tonumber) and .was.height == ($m.h | tonumber) and ((.was.rate - ($m.r | tonumber)) | fabs) < 0.5' "$trial")

  if [[ $same != "true" ]] && ! omarchy-hyprland-monitor-resolution --monitor "$output" "$mode"; then
    undo && stop_timer
    fail "couldn't save it"
  fi
  # The rule there holds the mode too, so it is written again when only the mode changed.
  if [[ $hdr != "$was" ]] || { [[ $hdr == "true" ]] && grep -qxF -- "$begin" "$rules" 2>/dev/null; }; then
    save_hdr
  fi
  rm -f "$trial"
  stop_timer
}

back() {
  lock
  [[ -f $trial ]] || return 0
  undo || fail "Hyprland didn't reload"
  stop_timer
}

set_glass() {
  case "$1=$2" in
    quality=low | quality=medium | quality=high | sound=on | sound=off) ;;
    *) fail "unknown setting: $1=$2" ;;
  esac
  lock
  mkdir -p "$config"
  [[ -s $glass ]] || echo "[General]" >"$glass"
  local text headed=0
  grep -q '^[[:space:]]*\[General\]' "$glass" && headed=1
  text=$(awk -F= -v key="$1" -v line="$1=$2" -v headed="$headed" '
    BEGIN { if (!headed) print line }
    /^[[:space:]]*\[/ {
      other = !/^[[:space:]]*\[General\]/
      print
      if (!other && !put++) print line
      next
    }
    { name = $1; gsub(/[[:space:]]/, "", name) }
    other || name != key { print }' "$glass") || fail "couldn't read $glass"
  printf '%s\n' "$text" >"$glass"
}

case "${1:-}" in
  state) state ;;
  try) (( $# == 4 )) || fail "try OUTPUT WxH@RATE on|off"; try "$2" "$3" "$4" ;;
  keep) keep ;;
  back) back ;;
  set) (( $# == 3 )) || fail "set quality|sound VALUE"; set_glass "$2" "$3" ;;
  *) fail "state, try, keep, back or set" ;;
esac
