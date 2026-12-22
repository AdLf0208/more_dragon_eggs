#!/usr/bin/env bash
# In-game check for More Dragon Eggs (fail-capable), SDK package 0.2.5 at pin 7ec3f5b.
#
# STATUS: the game must be built by the **launcher** (`ports/tools/gh-slice.sh prepare (hosted)
# moredragoneggs` exports GAME/CTL/CONTROL_GAME for the pin-7ec3f5b native build). Earlier
# recuts ran this script at their pins (see notes.md); the 0.1.0 `.hnmod` run is historical.
#
# Kill paths proved (both, in every MODE):
#   kill 1 = /kill command removal (immediate dragon_killed): vanilla's first egg, the port's
#            counter goes 0 -> 1, and in MODE=head the wall head. No port egg (counter was 0).
#   kill 2 = the natural death path: a player-sourced `/damage ... by @s` killing blow puts the
#            dragon into its Dying phase, and removal happens on tick_death's 200th tick, where
#            dragon_killed also runs. The vanilla first egg was removed first, so the egg at the
#            heightmap cell here is the PORT's egg (counter 1 -> 2); vanilla adds none.
#   kill 3 = /kill again, after resetting the port's counter file to 0: no egg (the counter, not
#            a vanilla path, drives it), counter back to 1, head again in MODE=head.
# MODE=default (spawn_head=false) proves the egg rules on both paths and no head; MODE=head
# (spawn_head=true) proves the same egg rules plus a head on every kill on both paths.
#
# Why the `by @s`: at pin 11cd443 a sourceless `/damage @e[type=minecraft:ender_dragon] 100000`
# replies "Applied 100000.0 damage" yet changes no health — EnderDragon.hurt only runs
# reallyHurt when the source's entity is a player (or the type is an explosion), and a
# sourceless generic hit returns Landed{full:false} without applying damage
# (pin dragon.rs hurts: `let Some(source) = counts else { return Hurt::Landed { full: false } }`,
# and command_damage_dragon sets counts only for a player cause or an explosion type).
# With `by @s` the hit lands, health runs out, handleKillingBlow enters Phase::Dying, and
# tick_death removes the dragon 200 ticks later (dragon/death.rs) — the genuine natural path,
# measured in the debug logs under evidence/moredragoneggs/repin-11cd443/ (e2e-default-debug*.log).
#
#   GAME=/path/to/launcher-built/horizon-client CTL=/path/to/horizon-ctl MODE=default tools/e2e.sh
#   MODE=head ...                                   # spawn_head = true (config differential)
#   SELFTEST=1 ...                                  # asserts the opposite: the run MUST exit 1
#   CONTROL_GAME=/path/to/unmodified/horizon-client # extra leg: no port, no second-kill egg
#
# Logger legs (0.2.2): the 0.1.0 diagnostics restored through `Messages::console_log` land in the
# game's latest.log prefixed `[moredragoneggs] `. This script asserts, parsed from that log:
# the boot config/world lines verbatim; no kill line on a no-kill pass (dragon present, ticks
# running); `dragon kill kills=1` on kill 1 then `dragon kill kills=2: egg at [...]` on kill 2,
# first occurrences in that order; SELFTEST=1 inverts the kills=2 line (FAIL/EXIT:1); and the
# CONTROL_GAME leg's log holds no `[moredragoneggs]` line at all.
#
# Warnlines (0.2.3): after kill 1 this script chmods the discovered
# `horizon-mod-data/moredragoneggs/` dir read-only, so kill 2's counter write fails: the
# parsed `[moredragoneggs] could not write state.tsv: …` line must appear at WARN level
# while the port's egg (and, in MODE=head, the head) still land and the on-disk counter
# stays at kills=1. Restoring writability before kill 3's reset makes kill 3 log clean
# (no new warn line, its kill line present, the clean write lands kills=1). SELFTEST=1
# inverts the warn-line assertion -> FAIL/EXIT:1. No placement-failure leg: a refused
# `set_block` cannot be forced deterministically headless here (the plan's own reads —
# podium heightmap and head cells — run in the same pass before the write, so unloading
# or moving the podium defeats the reads first); the could-not-place format is
# unit-proved in src/support.rs.
#
# Fight-only trigger (0.2.5): `dragon_fight_won` (the engine's setDragonKilled, fight
# dragon only) is the kill signal; dragon disappearance alone never counts. Both modes
# prove it with a summoned dragon: MODE=default between kills 1 and 2 (counter at 1:
# state stays kills=1, no egg, no kill line; SELFTEST=1 inverts this phase first),
# MODE=head as kill 4 (after kill 3, all four head-candidate cells stone-filled — the
# summoned removal must still place nothing). The 0.2.4 no-air-cell leg rode the summoned
# deviation and is retired: place_podium rewrites the candidate cells inside
# dragon_killed on every genuine fight kill (measured in the 0.2.4 attempt logs), so no
# genuine in-game trigger exists for that warn; its format stays unit-proved in
# src/support.rs, and every leg asserts 0 podium-floor lines (likewise unit-proved).
#
# The pin already places vanilla's first-kill egg on the podium; upstream More Dragon Eggs adds an
# egg at the same heightmap position on every LATER kill (and, with spawnHead, a wall head on every
# kill). So the run:
#
#   kill 1  -> vanilla egg only; the port's state file records one kill; no head (MODE=default)
#              or a south-facing head (MODE=head)
#   remove the vanilla egg
#   respawn the dragon with four end crystals on the portal ring
#   kill 2  -> the egg at the podium is the PORT's egg (vanilla adds none after the first kill);
#              this is the fail-capable assertion: without the port the cell stays air
#   reset the port's state file to 0, remove the egg, respawn, kill 3
#              -> no egg (the counter, not a lucky vanilla path, drives it)
#
# SELFTEST=1 turns the kill-2 assertion around (it expects NO egg), so a healthy mod fails it and
# the log ends `EXIT:1`: proof the scenario can fail rather than merely pass.
#
# The fight state lives on the integrated server thread, not in `ctl state` (that is the window's
# client), so this script observes it the way a player would: `execute if entity` for the dragon,
# `ctl blocks` for the podium, the `/kill` feedback, and the mod's own state file.
#
# Vision evidence (owner ruling 2026-12-19): the default leg captures one rendered
# frame when the caller provides SHOT_DIR (the hosted workflow lands it in
# e2e-shots/). The launch is then --offscreen (a renderer, screenshots work);
# without SHOT_DIR, or in an inverted SELFTEST leg, it stays --headless as before.
#
# Needs the prepared 26.3 resources (RES), a launcher-built game (GAME) and the pin's horizon-ctl.
set -uo pipefail

CLONE=${CLONE:-$PWD}
PORT=${PORT:-$CLONE}
CTL=${CTL:-}
GAME=${GAME:-}
CONTROL_GAME=${CONTROL_GAME:-}
RES=${RES:-${HORIZON_RES:-/home/adlf/Desktop/horizon/.local/horizon-client/26.3}}
SOCK=${SOCK:-/tmp/opencode/moredragoneggs-e2e.sock}
MODE=${MODE:-default}
SELFTEST=${SELFTEST:-0}
WORLD=MDEggsE2E
LOG=${LOG:-/tmp/opencode/moredragoneggs-$MODE.log}

STATUS=1
SCRATCH=""

[ -n "$GAME" ] || {
    echo "missing GAME: point it at a launcher-built horizon-client (horizon-launcher native-build . --trust-native-code)" >&2
    exit 1
}
[ -x "$CTL" ] || {
    echo "missing CTL: the horizon-ctl built from the same sources as GAME (a shared control binary from another pin is not protocol-compatible)" >&2
    exit 1
}
[ -x "$GAME" ] || { echo "missing horizon-client: $GAME" >&2; exit 1; }
[ -d "$RES/assets" ] || { echo "missing prepared resources: $RES" >&2; exit 1; }

ctl() { "$CTL" --socket "$SOCK" "$@"; }
fail() { echo "FAIL: $*" >&2; exit 1; }
# One rendered frame for the vision gate: only when the caller sets SHOT_DIR
# (hosted e2e-shots/), never in an inverted SELFTEST leg. A launch without a
# renderer (--headless) cannot answer, so the caller must have used --offscreen.
shot() {
    local name=$1
    [ -n "${SHOT_DIR:-}" ] && [ "$SELFTEST" != 1 ] || return 0
    mkdir -p "$SHOT_DIR"
    ctl screenshot "$SHOT_DIR/$name.png" >/dev/null 2>&1 \
        || fail "screenshot $name failed (no rendered frame?)"
    echo "screenshot: $SHOT_DIR/$name.png ($(stat -c %s "$SHOT_DIR/$name.png" 2>/dev/null || echo missing) bytes)"
}
dragon() { ctl command "execute if entity @e[type=minecraft:ender_dragon]" | jq -r '.chat[0]'; }
egg_y() {
    ctl blocks 0 50 0 0 90 0 \
        | jq -r '.blocks[] | select(.[3] == "minecraft:dragon_egg") | .[1]' | head -1
}
head_count() {
    ctl blocks -2 $((Y - 2)) -2 2 $((Y + 10)) 2 \
        | jq '[.blocks[] | select(.[3] | startswith("minecraft:dragon_wall_head"))] | length'
}
# The head is written on the server, but `ctl blocks` reads the window's copy of the world,
# "which the server's changes reach in the next tick's broadcast" (horizon control.rs). One
# read right after the server log line raced that broadcast in run 50956924257 (the kills=1
# head line landed, the count read 0) and twice before; poll instead, bounded, so a head that
# never lands still fails after the timeout.
wait_heads() { # <min-count> [tries] -> echoes the last count; fails after tries*5 ticks
    local min=$1 tries=${2:-12} h=0 n=0
    while [ "$n" -lt "$tries" ]; do
        h=$(head_count)
        [ "${h:-0}" -ge "$min" ] && { echo "$h"; return 0; }
        ctl wait 5 >/dev/null
        n=$((n + 1))
    done
    echo "${h:-0}"
    return 1
}
wait_heads_gone() { # [tries] -> echoes 0; fails while a head is still read
    local tries=${1:-12} h=0 n=0
    while [ "$n" -lt "$tries" ]; do
        h=$(head_count)
        [ "${h:-0}" -eq 0 ] && { echo 0; return 0; }
        ctl wait 5 >/dev/null
        n=$((n + 1))
    done
    echo "${h:-0}"
    return 1
}
# The SDK's per-world data folder (`world_data_files()`): `<world>/horizon-mod-data/<mod id>/`.
# The world dir's root (game dir vs HORIZON_HOME) is a launcher-build detail, so discover it.
DISCOVERED_STATE=""
state_file() {
    local f cand
    [ -n "$DISCOVERED_STATE" ] && [ -f "$DISCOVERED_STATE" ] && { echo "$DISCOVERED_STATE"; return 0; }
    for cand in "$STATE" "$SCRATCH/saves/$WORLD/horizon-mod-data/moredragoneggs/state.tsv"; do
        [ -f "$cand" ] && { echo "$cand"; return 0; }
    done
    f=$(find "$SCRATCH" -path '*horizon-mod-data/moredragoneggs/state.tsv' 2>/dev/null | head -1)
    [ -n "$f" ] && { echo "$f"; return 0; }
    return 1
}
# The port's real state file, found before anything creates a guessed path: at pin 11cd443 it
# is NOT necessarily under saves/ (the guessed STATE). Discovering it after writing the reset
# to the guess just echoes the decoy back, and the port never sees the reset — measured: the
# first 11cd443 default run placed the kill-3 egg because the reset hit the wrong file.
discover_state() {
    DISCOVERED_STATE=$(find "$SCRATCH" -path '*horizon-mod-data/moredragoneggs/state.tsv' 2>/dev/null | head -1)
    echo "discovered state file: ${DISCOVERED_STATE:-none} (all: $(find "$SCRATCH" -path '*horizon-mod-data/moredragoneggs/state.tsv' 2>/dev/null | tr '\n' ' '))"
    [ -n "$DISCOVERED_STATE" ] || fail "no horizon-mod-data/moredragoneggs/state.tsv under $SCRATCH"
}
# The game's own log, where `console_log` lines land (`[moredragoneggs] ...`). Its root is a
# launcher-build detail (cleanup copies $SCRATCH/game/logs/latest.log), so discover it.
game_log() { find "$SCRATCH" -name latest.log 2>/dev/null | head -1; }
# Poll the game log for a fixed string (the mod emits at the level pass; the line may land a
# tick after the blocks are readable). Echoes the matching lines (first 3) for the transcript.
wait_log_line() {
    local needle=$1 tries=${2:-60} f="" n=0
    while [ "$n" -lt "$tries" ]; do
        f=$(game_log)
        if [ -n "$f" ] && grep -qF "$needle" "$f" 2>/dev/null; then
            echo "log line ($needle): $(grep -F "$needle" "$f" | head -3 | tr '\n' '|')"
            return 0
        fi
        ctl wait 20 >/dev/null
        n=$((n + 1))
    done
    echo "last log tail (${f:-none}): $(tail -5 "$f" 2>/dev/null | tr '\n' '|')"
    return 1
}
kill_lines() {
    local f n=0
    f=$(game_log)
    # grep -c prints the count (0 included) but exits 1 on no match; `|| true` keeps that 0
    # from also echoing a second line (a "0\n0" once failed the no-kill-silence assertion).
    [ -n "$f" ] && n=$(grep -cF '[moredragoneggs] dragon kill kills=' "$f" 2>/dev/null || true)
    echo "${n:-0}"
}
first_line_no() { # fixed needle -> first matching line number in the game log (0 if absent)
    local f
    f=$(game_log)
    [ -n "$f" ] && grep -nF "$1" "$f" 2>/dev/null | head -1 | cut -d: -f1 || echo 0
}
count_log() { # fixed needle -> occurrence count in the game log
    local f n=0
    f=$(game_log)
    [ -n "$f" ] && n=$(grep -cF "$1" "$f" 2>/dev/null || true)
    echo "${n:-0}"
}
write_warn_lines() { count_log '[moredragoneggs] could not write state.tsv:'; }
place_warn_lines() { count_log '[moredragoneggs] could not place '; }
air_warn_lines() { count_log '[moredragoneggs] no air cell for the dragon head around '; }
podium_warn_lines() { count_log '[moredragoneggs] no podium floor at 0,0'; }
kill_count() {
    local f
    f=$(state_file) && cat "$f" && return 0
    echo "missing (state.tsv locations: $(find "$SCRATCH" -name state.tsv 2>/dev/null | tr '\n' ' '))"
}

cleanup() {
    ctl quit >/dev/null 2>&1 || true
    sleep 1
    [ -n "$SCRATCH" ] && [ -f "$SCRATCH/game/logs/latest.log" ] \
        && cp "$SCRATCH/game/logs/latest.log" "/tmp/opencode/moredragoneggs-game-$MODE.log" || true
    if [ -n "$SCRATCH" ] && [ "${KEEP_SCRATCH:-0}" = 1 ]; then
        echo "KEEP_SCRATCH=1: preserving $SCRATCH (state.tsv: $(find "$SCRATCH" -name state.tsv 2>/dev/null | tr '\n' ' '))"
    elif [ -n "$SCRATCH" ]; then
        # The warn leg chmods the state dir read-only; give rm its write bit back first.
        chmod -R u+w "$SCRATCH" 2>/dev/null || true
        rm -rf "$SCRATCH" 2>/dev/null || true
    fi
    echo "EXIT:$STATUS"
}
trap cleanup EXIT

home() {
    SCRATCH=$(mktemp -d /tmp/opencode/mdeggs-home.XXXXXX)
    HORIZON_HOME=$SCRATCH/game
    HORIZON_LAUNCHER_HOME=$SCRATCH/launcher
    XDG_DATA_HOME=$SCRATCH/data
    XDG_CONFIG_HOME=$SCRATCH/config
    HORIZON_NO_AUDIO=1
    export HORIZON_HOME HORIZON_LAUNCHER_HOME XDG_DATA_HOME XDG_CONFIG_HOME HORIZON_NO_AUDIO
    mkdir -p "$(dirname "$SOCK")" "$XDG_CONFIG_HOME" "$HORIZON_HOME/config"
    rm -f "$SOCK"
    # The SDK's `config_files()` owns `config/<file>` beside the game's options.txt.
    local head=$1
    cat > "$HORIZON_HOME/config/moredragoneggs.conf" <<EOF
# e2e: ${head}
spawn_head = ${head}
EOF
    STATE=$HORIZON_HOME/saves/$WORLD/horizon-mod-data/moredragoneggs/state.tsv
}

# Post-launch config placement: the game's Server-config root in a launcher build is not
# necessarily $HORIZON_HOME/config (measured at pin 11cd443: with only that file written, the
# head-mode run saw spawn_head=false — no head on kill 1). Write the config to every candidate
# root and to every moredragoneggs.conf the game already created, then let the reload poll
# (about a second) pick it up. Diagnostics echo what was present before and after.
place_config() {
    local head=$1 f world_dir
    echo "== config files present after launch =="
    find "$SCRATCH" -name 'moredragoneggs.conf' 2>/dev/null | sort | while read -r f; do
        echo "conf $f: $(tr '\n' '|' < "$f")"
    done
    local targets=("$HORIZON_HOME/config/moredragoneggs.conf" "$SCRATCH/config/moredragoneggs.conf")
    while read -r f; do targets+=("$f"); done < <(find "$SCRATCH" -name 'moredragoneggs.conf' 2>/dev/null)
    world_dir=$(find "$SCRATCH" -type d -name "$WORLD" 2>/dev/null | head -1)
    [ -n "$world_dir" ] && targets+=("$world_dir/serverconfig/moredragoneggs.conf")
    for f in "${targets[@]}"; do
        mkdir -p "$(dirname "$f")"
        printf '# e2e: %s\nspawn_head = %s\n' "$head" "$head" > "$f"
        echo "wrote config $f"
    done
    ctl wait 100 >/dev/null
    echo "== config files after placement =="
    find "$SCRATCH" -name 'moredragoneggs.conf' 2>/dev/null | sort | while read -r f; do
        echo "conf $f: $(tr '\n' '|' < "$f")"
    done
}

launch() {
    local game=$1 display=--headless
    # A frame is only possible with a renderer: --offscreen when this leg captures
    # (SHOT_DIR set, not an inverted SELFTEST leg), --headless otherwise.
    [ -n "${SHOT_DIR:-}" ] && [ "$SELFTEST" != 1 ] && display=--offscreen
    rm -f "$SOCK"
    cd "$SCRATCH"
    "$CTL" --socket "$SOCK" launch \
        --game "$game" --world "$WORLD" --seed 20261104 --creative "$display" --wait \
        --resources "$RES"
    ctl wait-ready 120
    ctl wait 10
}

# `execute if entity` answers "Test passed. Count: N" or "Test failed".
wait_dragon() {
    local tries=${1:-90}
    for _ in $(seq "$tries"); do
        [ "$(dragon)" = "Test passed. Count: 1" ] && return 0
        ctl wait 20 >/dev/null
    done
    return 1
}

wait_egg() {
    local tries=${1:-60}
    for _ in $(seq "$tries"); do
        [ -n "$(egg_y)" ] && return 0
        ctl wait 20 >/dev/null
    done
    return 1
}

kill_dragon() {
    local reply
    reply=$(ctl command "kill @e[type=minecraft:ender_dragon]")
    grep -q 'Killed Ender Dragon' <<<"$reply" || { echo "$reply" >&2; fail "the kill command did not kill the dragon"; }
}

# The natural death path: a player-sourced /damage killing blow (see the header for why the
# `by @s` is load-bearing). health runs out -> Phase::Dying (handleKillingBlow) -> tick_death
# removes the dragon on its 200th tick -> dragon_killed -> the mod's level observation fires.
kill_dragon_natural() {
    local reply
    reply=$(ctl command "damage @e[type=minecraft:ender_dragon,limit=1] 100000 minecraft:generic by @s")
    echo "natural damage reply: $reply"
    grep -q 'Applied 100000.0 damage to Ender Dragon' <<<"$reply" \
        || { echo "$reply" >&2; fail "the natural damage command was not applied to the dragon"; }
    # tick_death takes 200 ticks from the killing blow; poll until the dragon is gone.
    local tries=0
    while [ "$(dragon)" = "Test passed. Count: 1" ] && [ "$tries" -lt 100 ]; do
        ctl wait 20 >/dev/null
        tries=$((tries + 1))
    done
    [ "$(dragon)" != "Test passed. Count: 1" ] \
        || fail "the dragon did not die out (tick_death removal) after the killing blow"
    echo "natural death: dragon removed after $((tries * 20)) ticks of polling (tick_death path)"
}

# (ctl entities omits the fight dragon, so a melee loop has nothing to target; the commanded
# killing blow above reaches the same Dying -> tick_death -> dragon_killed sequence a melee
# kill ends in, deterministically.)

# Four crystals in the ring cells `tryRespawn` wants (`origin + 1`, three out), then one real
# right-click on an obsidian post to run EndCrystalItem.useOn and `EnderDragonFight.tryRespawn`.
# Post N is at (20, 100, N); stand south of it on the stone plateau built at y=99.
respawn_dragon() {
    local post=$1 stand_z=$2
    ctl command "summon minecraft:end_crystal 0.5 $((Y + 1)) 3.5"
    ctl command "summon minecraft:end_crystal 0.5 $((Y + 1)) -2.5"
    ctl command "summon minecraft:end_crystal 2.5 $((Y + 1)) 0.5"
    ctl command "summon minecraft:end_crystal -2.5 $((Y + 1)) 0.5"
    ctl wait 5
    ctl command "tp 20.5 100 $stand_z"
    ctl wait 5
    ctl look-at-block 20 100 "$post" south || fail "cannot aim at respawn post $post"
    ctl give minecraft:end_crystal 8 >/dev/null || fail "cannot give end crystals"
    ctl select minecraft:end_crystal >/dev/null 2>&1 || true
    ctl wait 3
    ctl use-item >/dev/null
    ctl wait 10
    ctl wait 20 >/dev/null
    wait_dragon 90 || fail "the dragon did not respawn after the ritual (post $post)"
    echo "dragon respawned (post $post)"
}

# The podium, the arena and a plateau for the respawn ritual.
prepare_end() {
    ctl command "time set noon"
    ctl command "execute in minecraft:the_end run tp @s 0.5 70 8.5"
    ctl wait 60
    echo "== the End fight: a dragon, and the podium's bedrock column (0,0) =="
    wait_dragon 60 || fail "no dragon in the End fight"
    COLUMN=$(ctl blocks 0 40 0 0 90 0 | jq -r '.blocks[] | select(.[3] == "minecraft:bedrock") | .[1]')
    Y=$(sort -n <<<"$COLUMN" | head -1)
    [ -n "$Y" ] || { echo "$COLUMN" >&2; fail "no bedrock column at 0,0"; }
    echo "podium origin y=$Y (end-portal level); egg will sit at its top + 1"
    [ -z "$(egg_y)" ] || { echo "podium already has an egg at $(egg_y)" >&2; fail "not a fresh fight"; }
    echo "== a plateau for the respawn ritual, far from the podium =="
    ctl command "fill 17 99 -2 23 99 8 minecraft:stone"
    ctl command "fill 17 100 -2 23 104 8 minecraft:air"
    for post in 0 3 6; do
        ctl command "setblock 20 100 $post minecraft:obsidian"
    done
    ctl wait 5
}

# Head-mode helpers: the player stands south of the podium, so the port's nearest-player
# facing is south and the head cell is (0, EGG-1, 1) on every kill. The cell is cleared after
# each kill, so a later kill's head_count/assertion proves a FRESH placement by that kill —
# on the /kill path (kills 1 and 3) and on the natural tick_death path (kill 2) alike.
tp_south() { ctl command "tp 0.5 70 8.5" >/dev/null; ctl wait 5 >/dev/null; }
assert_head_south() {
    local h
    h=$(ctl block 0 $((EGG - 1)) 1)
    echo "head beside the podium: $h"
    grep -q '"block":"minecraft:dragon_wall_head"' <<<"$h" || fail "no head at the podium's south side"
    grep -q 'facing=south' <<<"$h" || fail "the head does not face the player (south)"
}
remove_head_south() {
    ctl command "setblock 0 $((EGG - 1)) 1 minecraft:air" >/dev/null
    ctl wait 5 >/dev/null
    local gone
    gone=$(wait_heads_gone) || fail "the head could not be cleared for the next kill (still $gone)"
    echo "head cleared"
}

# ---- leg A: the main run (the port installed) ------------------------------------------------
main_leg() {
    home "$([ "$MODE" = head ] && echo true || echo false)"
    echo "== launch (creative, $MODE) =="
    launch "$GAME"
    place_config "$([ "$MODE" = head ] && echo true || echo false)"
    prepare_end

    echo "== logger boot lines: config + world parsed from the game log; silence before any kill =="
    wait_log_line '[moredragoneggs] world opened (state: None)' 60 \
        || fail "no 'world opened (state: None)' line in the game log"
    if [ "$MODE" = head ]; then
        wait_log_line '[moredragoneggs] config moredragoneggs.conf (spawn_head=true)' 60 \
            || fail "no spawn_head=true config line in the game log"
    else
        wait_log_line '[moredragoneggs] config moredragoneggs.conf (spawn_head=false)' 60 \
            || fail "no spawn_head=false config line in the game log"
    fi
    echo "boot line numbers in game log: config=$(first_line_no 'config moredragoneggs.conf') world=$(first_line_no 'world opened')"
    [ "$(kill_lines)" = 0 ] || fail "a kill line appeared before any kill (a no-kill pass must emit none)"
    echo "no-kill pass silent: 0 kill lines with the dragon present and ticks running"

    echo "== kill 1: vanilla's egg, our first kill; no PORT egg, head only in MODE=head =="
    kill_dragon
    wait_egg 60 || fail "the first kill's vanilla egg never appeared"
    EGG=$(egg_y)
    echo "first-kill (vanilla) egg at y=$EGG"
    echo "state after kill 1: $(kill_count)"
    [ "$(kill_count)" = $'kills\t1' ] || fail "expected one kill in the state file, got '$(kill_count)'"
    if [ "$MODE" = head ]; then
        wait_log_line "[moredragoneggs] dragon kill kills=1: dragon head at [0, $((EGG - 1)), 1] facing south" 60 \
            || fail "no kills=1 head line in the game log after kill 1"
    else
        wait_log_line '[moredragoneggs] dragon kill kills=1' 60 \
            || fail "no kills=1 line in the game log after kill 1"
    fi
    if [ "$MODE" = head ]; then
        HEADS=$(wait_heads 1) || fail "spawn_head=true but no dragon wall head after kill 1 (count $HEADS)"
        echo "dragon wall heads after kill 1: $HEADS"
        assert_head_south
        remove_head_south
    else
        HEADS=$(head_count)
        echo "dragon wall heads after kill 1: $HEADS"
        [ "$HEADS" -eq 0 ] || fail "spawn_head=false but a dragon wall head appeared"
    fi
    [ "$(air_warn_lines)" = 0 ] || fail "a no-air-cell warn line appeared on a landed head path (kill 1), got $(air_warn_lines)"
    [ "$(podium_warn_lines)" = 0 ] || fail "a no-podium-floor warn line appeared with a resolved podium, got $(podium_warn_lines)"
    echo "kill 1 clean paths: 0 no-air-cell lines, 0 no-podium-floor lines"
    ctl command "setblock 0 $EGG 0 minecraft:air"
    ctl wait 5
    [ -z "$(egg_y)" ] || fail "the vanilla egg could not be removed"
    if [ "$MODE" = default ]; then
        # A stone marker on the podium cell: every MOTION_BLOCKING definition (vanilla's tag and
        # the engine's heightmap scan) counts stone, and the engine's own vanilla egg cell
        # (full_collision || legacy_solid) counts it too. The port must take the heightmap cell
        # one above the stone, not the old vanilla cell (which would replace the stone).
        # (A lantern marker was measured at this pin — e2e-default-11cd443.log first attempt:
        # the egg replaced the lantern at y=66, so this engine's returned height did not include
        # the lantern. The port defers to surface_heights either way; see notes.md.)
        ctl command "setblock 0 $EGG 0 minecraft:stone" >/dev/null
        ctl wait 5
        echo "podium marker: $(ctl block 0 $EGG 0)"
    fi

    if [ "$MODE" = default ]; then
        # Summoned leg (0.2.5): a summoned dragon is not the fight's dragon. With the
        # counter at 1, its removal must place no egg, record no kill and emit no kill
        # line — before 0.2.5 the disappearance edge counted it (the recorded
        # deviation). SELFTEST inverts this phase first, so a healthy run fails here.
        echo "== summoned leg: summon a dragon, freeze it, kill it with the counter at 1 =="
        echo "summon reply: $(ctl command "summon minecraft:ender_dragon 0.5 80 0.5")"
        wait_dragon 60 || fail "the summoned dragon never appeared"
        echo "freeze reply: $(ctl command "data merge entity @e[type=minecraft:ender_dragon,limit=1] {NoAI:1b}")"
        ctl wait 20
        kill_dragon
        ctl wait 100
        echo "state after the summoned kill: $(kill_count)"
        echo "egg after the summoned kill: $(egg_y)"
        if [ "$SELFTEST" = 1 ]; then
            if [ "$(kill_count)" = $'kills\t1' ] && [ -z "$(egg_y)" ] && [ "$(kill_lines)" = 1 ]; then
                fail "SELFTEST: the summoned dragon was correctly ignored (state stays kills=1, no egg, 1 kill line), so the inverted summoned assertion fails here"
            fi
            echo "SELFTEST: the summoned dragon counted (an unhealthy run)"
            exit 0
        fi
        [ "$(kill_count)" = $'kills\t1' ] || fail "the summoned dragon counted as a kill: expected the state to stay kills=1, got '$(kill_count)'"
        [ -z "$(egg_y)" ] || fail "the summoned dragon placed an egg at y=$(egg_y)"
        [ "$(kill_lines)" = 1 ] || fail "the summoned dragon emitted a kill line (expected still 1, got $(kill_lines))"
        [ "$(write_warn_lines)" = 0 ] || fail "a could-not-write line appeared on the summoned leg, got $(write_warn_lines)"
        [ "$(place_warn_lines)" = 0 ] || fail "a could-not-place line appeared on the summoned leg, got $(place_warn_lines)"
        echo "summoned leg: state stays kills=1, no egg above the stone marker, still 1 kill line"
    fi

    echo "== warn leg: the discovered state dir read-only, so kill 2's counter write must warn =="
    discover_state
    STATE_DIR=$(dirname "$DISCOVERED_STATE")
    echo "state dir before chmod: $(ls -ld "$STATE_DIR") (state: $(kill_count | tr '\n' '|'))"
    chmod 555 "$STATE_DIR"
    echo "state dir after chmod 555: $(ls -ld "$STATE_DIR")"

    echo "== respawn 1, then kill 2 (natural tick_death path) -> the port must place the egg =="
    respawn_dragon 0 1.5
    echo "kill 2 path: NATURAL damage death (player-sourced killing blow -> Dying -> tick_death removal -> dragon_killed)"
    [ "$MODE" = default ] && echo "podium marker before kill 2: $(ctl block 0 $EGG 0)"
    [ "$MODE" = head ] && tp_south
    kill_dragon_natural
    if [ "$SELFTEST" = 1 ]; then
        # Inverted on purpose: a healthy mod logs `kills=2` and the could-not-write warn
        # here (and places the egg), so this leg must FAIL on the warn-line assertion.
        # The dragon is already removed (kill_dragon_natural polled for it); poll the
        # game log for the lines it must contain.
        if wait_log_line '[moredragoneggs] dragon kill kills=2' 60 \
            && wait_log_line '[moredragoneggs] could not write state.tsv:' 60; then
            fail "SELFTEST: the could-not-write warn line appeared as it should, so the inverted warn-line assertion fails here"
        fi
        echo "SELFTEST: no kills=2/warn line after kill 2 (an unhealthy run)"
        exit 0
    fi
    wait_egg 60 || { ctl blocks 0 50 0 0 90 0 >&2; fail "no egg after the second kill"; }
    SECOND=$(egg_y)
    echo "egg after kill 2: $SECOND"
    if [ "$MODE" = default ]; then
        [ "$SECOND" = "$((EGG + 1))" ] \
            || fail "the second egg is at $SECOND; the engine heightmap above the stone marker at $EGG gives $((EGG + 1))"
    fi
    echo "state after kill 2 (its write was refused): $(kill_count)"
    [ "$(kill_count)" = $'kills\t1' ] || fail "expected the refused write to leave kills=1 on disk, got '$(kill_count)'"
    wait_log_line '[moredragoneggs] could not write state.tsv:' 60 \
        || fail "no could-not-write warn line in the game log after kill 2 (read-only state dir)"
    WARNLINE=$(grep -F '[moredragoneggs] could not write state.tsv:' "$(game_log)" | head -1)
    echo "parsed warn line: $WARNLINE"
    grep -qE 'WARN.*\[moredragoneggs\] could not write state\.tsv:' <<<"$WARNLINE" \
        || fail "the could-not-write line is not at WARN level: $WARNLINE"
    [ "$(write_warn_lines)" = 1 ] || fail "expected exactly 1 could-not-write warn line after kill 2, got $(write_warn_lines)"
    [ "$(place_warn_lines)" = 0 ] || fail "the egg/head landed, so no could-not-place line may appear, got $(place_warn_lines)"
    echo "warn leg after kill 2: 1 could-not-write warn line at WARN, 0 could-not-place lines, egg/head above landed"
    if [ "$MODE" = head ]; then
        wait_log_line "[moredragoneggs] dragon kill kills=2: egg at [0, $EGG, 0], dragon head at [0, $((EGG - 1)), 1] facing south" 60 \
            || fail "no kills=2 egg+head line in the game log after kill 2"
        [ "$(air_warn_lines)" = 0 ] || fail "a no-air-cell line appeared although the head landed on kill 2, got $(air_warn_lines)"
    else
        wait_log_line "[moredragoneggs] dragon kill kills=2: egg at [0, $((EGG + 1)), 0]" 60 \
            || fail "no kills=2 egg line in the game log after kill 2"
    fi
    K1=$(first_line_no 'dragon kill kills=1')
    K2=$(first_line_no 'dragon kill kills=2')
    echo "kill line numbers in game log: kills=1 at $K1, kills=2 at $K2"
    [ "$K1" -gt 0 ] && [ "$K2" -gt "$K1" ] || fail "kill lines missing or out of order (kills=1 then kills=2 required)"
    # The slice's rendered frame: the podium at the kill-2 moment, egg (and, in
    # MODE=head, the wall head) placed. Same default leg, after the assertions.
    tp_south
    ctl look-at-block 0 "$SECOND" 0 south >/dev/null 2>&1 || true
    ctl wait 5 >/dev/null
    shot "mdeggs-$MODE-kill2"
    if [ "$MODE" = head ]; then
        HEADS=$(wait_heads 1) || fail "spawn_head=true but no dragon wall head after kill 2 (count $HEADS)"
        echo "dragon wall heads after kill 2: $HEADS"
        assert_head_south
        remove_head_south
    else
        HEADS=$(head_count)
        echo "dragon wall heads after kill 2: $HEADS"
        [ "$HEADS" -eq 0 ] || fail "spawn_head=false but a dragon wall head appeared"
    fi

    echo "== state-reset control: 0 kills + kill 3 (/kill path) must place NO egg =="
    ctl command "setblock 0 $SECOND 0 minecraft:air"
    # Reset the port's REAL state file (discovered before writing anything), plus the guessed
    # STATE path as a belt-and-braces second location.
    discover_state
    STATE_DIR=$(dirname "$DISCOVERED_STATE")
    chmod 755 "$STATE_DIR"
    echo "state dir restored writable: $(ls -ld "$STATE_DIR")"
    printf 'kills\t0\n' > "$DISCOVERED_STATE"
    mkdir -p "$(dirname "$STATE")"
    [ "$STATE" != "$DISCOVERED_STATE" ] && printf 'kills\t0\n' > "$STATE"
    echo "state reset written to: $DISCOVERED_STATE (state now: $(kill_count))"
    echo "state file after reset readback: $(cat "$(state_file)")"
    ctl wait 5
    [ -z "$(egg_y)" ] || fail "the second-kill egg could not be removed"
    respawn_dragon 3 4.5
    [ "$MODE" = head ] && tp_south
    kill_dragon
    ctl wait 60
    CONTROL=$(egg_y)
    echo "egg after kill 3 (state reset): ${CONTROL:-none}"
    echo "state after kill 3 (diagnostic): $(kill_count)"
    [ -z "$CONTROL" ] || { ctl blocks 0 50 0 0 90 0 >&2; fail "CONTROL FAILED: a state of 0 still placed an egg"; }
    echo "state after kill 3: $(kill_count)"
    [ "$(kill_count)" = $'kills\t1' ] || fail "expected the reset counter to record one kill, got '$(kill_count)'"
    for _ in $(seq 60); do [ "$(kill_lines)" -ge 3 ] && break; ctl wait 20 >/dev/null; done
    [ "$(kill_lines)" = 3 ] || fail "expected 3 kill lines after kill 3 (kills=1, kills=2, kills=1 again), got $(kill_lines)"
    echo "kill lines after kill 3: 3 (the reset counter logs kills=1 again)"
    [ "$(write_warn_lines)" = 1 ] || fail "kill 3 after restoring writability added a could-not-write line (expected still 1, from kill 2), got $(write_warn_lines)"
    [ "$(place_warn_lines)" = 0 ] || fail "a could-not-place line appeared on the clean kill 3, got $(place_warn_lines)"
    if [ "$MODE" = head ]; then
        [ "$(air_warn_lines)" = 0 ] || fail "a no-air-cell line appeared although the head landed on kill 3, got $(air_warn_lines)"
    else
        [ "$(air_warn_lines)" = 0 ] || fail "a no-air-cell line appeared with spawn_head=false, got $(air_warn_lines)"
    fi
    [ "$(podium_warn_lines)" = 0 ] || fail "a no-podium-floor line appeared on the clean kill 3, got $(podium_warn_lines)"
    echo "clean kill 3: no new could-not-write line (still 1, kill 2's), no could-not-place line, no new no-air-cell line, no podium-floor line, kill line present"
    if [ "$MODE" = head ]; then
        HEADS=$(wait_heads 1) || fail "spawn_head=true but no dragon wall head after kill 3 (count $HEADS)"
        echo "dragon wall heads after kill 3: $HEADS"
        assert_head_south

        # Summoned leg (kill 4, 0.2.5): fill all four head-candidate cells with stone,
        # summon a frozen dragon and kill it. The fight-only trigger must ignore it
        # entirely: no egg, no head, no kill line, no no-air-cell warn (the planner
        # never runs — there is no kill to plan for). This replaces the 0.2.4
        # head-air leg, which rode the summoned deviation: on a genuine fight kill
        # the engine's dragon_killed calls activate_exit_portal -> place_podium
        # before our pass, rewriting every candidate cell, so no genuine in-game
        # no-air-cell trigger exists (see notes.md 0.2.5; the warn format stays
        # unit-proved).
        echo "== summoned leg: summon a dragon, freeze it, fill all four head-candidate cells with stone =="
        echo "summon reply: $(ctl command "summon minecraft:ender_dragon 0.5 80 0.5")"
        wait_dragon 60 || fail "the summoned dragon never appeared"
        echo "freeze reply: $(ctl command "data merge entity @e[type=minecraft:ender_dragon,limit=1] {NoAI:1b}")"
        ctl wait 20
        tp_south
        for cell in "0 -1" "0 1" "-1 0" "1 0"; do
            set -- $cell
            echo "setblock stone at ($1, $((EGG - 1)), $2): $(ctl command "setblock $1 $((EGG - 1)) $2 minecraft:stone")"
        done
        ctl wait 20
        for cell in "0 -1" "0 1" "-1 0" "1 0"; do
            set -- $cell
            got=$(ctl block "$1" $((EGG - 1)) "$2")
            echo "head candidate ($1, $((EGG - 1)), $2): $got"
            grep -q '"block":"minecraft:stone"' <<<"$got" \
                || fail "the stone fill did not land at ($1, $((EGG - 1)), $2)"
        done
        echo "dragon still present before kill 4: $(dragon)"
        kill_dragon
        ctl wait 100
        echo "egg after kill 4: $(egg_y)"
        [ -z "$(egg_y)" ] || fail "the summoned dragon placed an egg at y=$(egg_y) although the counter stood at 1 and no fight was won"
        [ "$(podium_warn_lines)" = 0 ] || fail "a no-podium-floor line appeared on the summoned leg, got $(podium_warn_lines)"
        [ "$(place_warn_lines)" = 0 ] || fail "a could-not-place line appeared on the summoned leg, got $(place_warn_lines)"
        [ "$(write_warn_lines)" = 1 ] || fail "the summoned leg added a could-not-write line (expected still 1, from kill 2), got $(write_warn_lines)"
        [ "$(air_warn_lines)" = 0 ] || fail "a no-air-cell line appeared although no kill was counted (the planner never ran), got $(air_warn_lines)"
        HEADS=$(head_count)
        echo "dragon wall heads after kill 4: $HEADS"
        [ "$HEADS" -eq 0 ] || fail "all four head-candidate cells were stone but a dragon wall head appeared after kill 4"
        echo "state after kill 4: $(kill_count)"
        [ "$(kill_count)" = $'kills\t1' ] || fail "expected the summoned kill to leave the counter at kills=1, got '$(kill_count)'"
        for _ in $(seq 60); do [ "$(kill_lines)" -ge 3 ] && break; ctl wait 20 >/dev/null; done
        [ "$(kill_lines)" = 3 ] || fail "expected still 3 kill lines after the summoned kill 4, got $(kill_lines)"
        echo "summoned leg after kill 4: state stays kills=1, no egg, 0 heads, 0 no-air-cell lines, still 3 kill lines"
        echo "PASS: head mode - a fresh head on kills 1, 2 and 3 (/kill and natural tick_death alike, cells cleared between kills), an egg only when the state says a dragon died before; kill 2's refused counter write warned at WARN while egg/head landed; kill 4 (summoned, all four head candidates stone) counted nothing: no egg, no head, no kill line; kill 3 clean"
    else
        echo "PASS: default mode - first-kill vanilla egg only; a summoned dragon between kills 1 and 2 counted nothing (state stayed kills=1, no egg, no kill line); the port's egg on kill 2 (natural tick_death removal) at the engine heightmap cell; no egg on kill 3 (/kill after a state reset); no head with spawn_head=false; kill 2's refused counter write warned at WARN while the egg landed, kill 3 clean"
    fi
    ctl quit >/dev/null 2>&1 || true
}

# ---- leg B: the unmodified game (optional differential) --------------------------------------
# The same two kills on a game without the port: kill 2 must leave the podium empty. This is the
# differential that says the egg came from the mod, not from a vanilla path.
control_leg() {
    echo "== control: the unmodified game, the same two kills =="
    local game=$CONTROL_GAME
    home false
    launch "$game"
    prepare_end
    kill_dragon
    wait_egg 60 || fail "control: the unmodified game's first-kill egg never appeared"
    local egg
    egg=$(egg_y)
    ctl command "setblock 0 $egg 0 minecraft:air"
    ctl wait 5
    respawn_dragon 0 1.5
    kill_dragon
    ctl wait 60
    local second
    second=$(egg_y)
    echo "control egg after kill 2: ${second:-none}"
    [ -z "$second" ] || { ctl blocks 0 50 0 0 90 0 >&2; fail "CONTROL FAILED: the unmodified game placed a second-kill egg"; }
    ctl wait 20 >/dev/null
    local clog
    clog=$(game_log)
    echo "control game log: $clog"
    [ -z "$clog" ] || { grep -F '[moredragoneggs]' "$clog" | head -3 >&2; }
    [ -z "$clog" ] && fail "CONTROL FAILED: no game log found to check for mod lines"
    grep -qF '[moredragoneggs]' "$clog" && fail "CONTROL FAILED: the unmodified game's log names the mod"
    echo "control log: 0 [moredragoneggs] lines"
    echo "PASS: control - no port, no second-kill egg, no mod log lines"
    ctl quit >/dev/null 2>&1 || true
}

exec > >(tee "$LOG") 2>&1
main_leg
STATUS=$?
if [ "$STATUS" -ne 0 ]; then
    exit "$STATUS"
fi
if [ -n "$CONTROL_GAME" ] && [ "$SELFTEST" != 1 ]; then
    control_leg
    STATUS=$?
fi
exit "$STATUS"
