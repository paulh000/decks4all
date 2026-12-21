#!/bin/sh
# decks4all -- jog wheel tests, run by `make test` (GPL-3.0-or-later, see LICENSE)
#
#   sh test/jog_test.sh [binary]      (needs build/test_tone.wav: make test builds it)
#
# Each case writes a mapping.conf, turns the jog with the same MIDI a controller
# sends (midi= commands in OD2_SCRIPT, one per audio block, as the audio thread
# would find them), and lets decks4all check the result in test mode:
#   A.mark / A.moved=MS/TOL   how far the music moved, in ms
#   clicks=MAX                no jump in the sound (the test tone is a sine, so a
#                             click stands out: see check() in main.c)
#   dropouts=N                no silent blocks while a deck plays
# A FAIL makes decks4all exit 1; this script then exits 1 too.
#
# Nudge: a quarter turn moves the music 25 ms (0.1 s per turn of per_turn counts).
BIN=${1:-build/decks4all.host}
TONE=$PWD/build/test_tone.wav
OUT=build/jogtest
CLICK=0.002
rm -rf "$OUT"; mkdir -p "$OUT"
pass=0; fail=0

# run NAME MAPPING SCRIPT SECONDS [BLOCK]
run() {
    d="$OUT/$1"; mkdir -p "$d"
    printf '%s\n' "$2" > "$d/mapping.conf"
    OD2_TEST=1 SDL_VIDEODRIVER=dummy OD2_DATA="$PWD/$d" OD2_MIDI_DEV=__none__ OD2_LOAD_A="$TONE" \
        OD2_SECONDS="$4" OD2_BLOCK="${5:-512}" OD2_SCRIPT="$3" "$BIN" > "$d/log.txt" 2>&1
    rc=$?
    n=$(grep -c "check: .* ok$" "$d/log.txt")
    if [ $rc -eq 0 ] && [ "$n" -gt 0 ]; then
        pass=$((pass + 1)); printf '  ok    %-44s %s checks\n' "$1" "$n"
    else
        fail=$((fail + 1)); printf '  FAIL  %-44s (see %s/log.txt)\n' "$1" "$d"
        grep "check: .*FAIL$" "$d/log.txt" | sed 's/^\[[^]]*\] /        /'
    fi
}

echo "jog wheel tests ($BIN)"

# nudge: a quarter turn (600 counts at 2400 per turn) moves the music 25 ms on top of
# playing (key lock off: exact). Mark and check land on block starts, so the time
# played in between is a whole number of blocks.
# nudge EXTRA_MS [VALUE] -> "SCRIPT"   (VALUE: the CC value for +24 counts)
nudge() {
    awk -v extra="$1" -v val="${2:-18}" 'BEGIN {
        T = 512 / 44100; km = 86; kc = 301                            # blocks: mark ~1.0 s, check ~3.5 s
        s = sprintf("0:autogain=0,0:mautogain=0,0:A.keylock,0.1:A.play,%.6f:A.mark", (km - 0.5) * T)
        for (i = 0; i < 25; i++) s = s sprintf(",%.4f:midi=B0_10_%s", 1.5 + i * 0.02, val)   # 25 x 24 counts in 0.5 s
        s = s sprintf(",%.6f:A.moved=%.3f/0.05,%.6f:dropouts=0", (kc - 0.5) * T, (kc - km) * T * 1000 + extra, (kc - 0.5) * T)
        print s }'
}
run "nudge 1/4 turn = +25 ms" "midi cc 1 16 A_JOG" "$(nudge 25)" 4
run "nudge 600 counts, per_turn=1200 = +50 ms" "midi cc 1 16 A_JOG per_turn=1200" "$(nudge 50)" 4
run "nudge A_JOG64 (offset64: 64 + 24)" "midi cc 1 16 A_JOG64" "$(nudge 25 58)" 4
run "nudge sign_bit, reverse: back 25 ms" "midi cc 1 16 A_JOG sign_bit reverse" "$(nudge -25)" 4

echo "jog wheel tests: $pass passed, $fail failed"
[ $fail -eq 0 ]
