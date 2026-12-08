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
# Scratch: touch the platter of a playing deck, stroke 1/8 turn forward (225 ms of
# music), then back (lands where it started), then two baby scratches without a
# pause (lands again), let go (plays on). Every style, wheel speeds from half to 8x
# the record's own speed (one turn per 1.8 s), key lock on and off, scale, reverse,
# per_turn, a 128-frame block. Nudge: a quarter turn moves the music 25 ms. Search:
# a paused deck turned without touch moves and stays, and PLAY goes on from there.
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
        pass=$((pass + 1)); printf '  ok    %-40s %s checks\n' "$1" "$n"
    else
        fail=$((fail + 1)); printf '  FAIL  %-40s (see %s/log.txt)\n' "$1" "$d"
        grep "check: .*FAIL$" "$d/log.txt" | sed 's/^\[[^]]*\] /        /'
    fi
}

# scratch SPEED STYLE PER_TURN SCALE REVERSE KEYLOCK BLOCK -> prints "SCRIPT SECONDS"
scratch() {
    awk -v speed="$1" -v style="$2" -v pt="$3" -v scale="$4" -v rev="$5" -v kl="$6" -v blk="$7" -v th="$CLICK" '
    function enc(s) { if (style == "offset64") return 64 + s; if (style == "sign_bit") return s > 0 ? s : 64 - s; return s < 0 ? s + 128 : s }
    function add(t, c) { cmds = cmds "," sprintf("%.6f", t) ":" c }
    function stroke(t0, counts,    n, k, sent, c, sign, msg, p) {       # one command per audio block
        n = int(counts < 0 ? -counts : counts) / (speed * pt / 1.8 * T) + 0.5; n = int(n); if (n < 1) n = 1
        sign = counts < 0 ? -1 : 1; counts = counts < 0 ? -counts : counts; sent = 0
        for (k = 0; k < n; k++) {
            c = int(counts * (k + 1) / n + 0.5) - sent; sent += c; msg = ""
            while (c > 0) { p = c > 63 ? 63 : c; msg = msg (msg == "" ? "" : "_") sprintf("B0_10_%02X", enc(sign * p)); c -= p }
            if (msg != "") add(t0 + (k - 0.5) * T, "midi=" msg)
        }
        return t0 + n * T
    }
    BEGIN {
        T = blk / 44100; N = pt / 8; want = 225 * scale * (rev ? -1 : 1)
        cmds = "0:autogain=0,0:mautogain=0"
        if (!kl) add(0, "A.keylock")
        add(0.1, "A.play"); add(0.6, "clicks=1")                      # (the start of play is not the jog: reset)
        add(0.95, "clicks=" th); add(1, "midi=90_20_7F"); add(1.3, "clicks=" th); add(1.3, "A.mark")
        t = stroke(1.4, N); add(t + 0.15, "A.moved=" sprintf("%.3f", want) "/0.01"); add(t + 0.15, "clicks=" th)
        t = stroke(t + 0.2, -N); add(t + 0.15, "A.moved=0/0.01"); add(t + 0.15, "clicks=" th)
        t += 0.2
        for (i = 0; i < 2; i++) { t = stroke(t, N); t = stroke(t, -N) }
        add(t + 0.2, "A.moved=0/0.01"); add(t + 0.2, "clicks=" th); add(t + 0.2, "dropouts=0")
        add(t + 0.3, "midi=80_20_00"); add(t + 1.0, "clicks=" th); add(t + 1.0, "dropouts=0")
        printf "%s %.1f\n", cmds, t + 1.5
    }'
}

case_scratch() {   # NAME SPEED STYLE [PER_TURN SCALE REVERSE KEYLOCK BLOCK]
    pt=${4:-2400}; sc=${5:-1}; rv=${6:-0}; kl=${7:-1}; bk=${8:-512}
    words="$3"; [ "$pt" != 2400 ] && words="$words per_turn=$pt"; [ "$sc" != 1 ] && words="$words scale=$sc"; [ "$rv" = 1 ] && words="$words reverse"
    set -- "$1" $(scratch "$2" "$3" "$pt" "$sc" "$rv" "$kl" "$bk")
    run "$1" "midi cc 1 16 A_JOG $words
midi note 1 32 A_JOG_TOUCH" "$2" "$3" "$bk"
}

echo "jog wheel tests ($BIN)"
for style in twos_complement offset64 sign_bit; do
    for speed in 0.5 1 2 4 8; do case_scratch "scratch ${speed}x $style" "$speed" "$style"; done
done
case_scratch "scratch 1x, key lock off" 1 twos_complement 2400 1 0 0
case_scratch "scratch 4x, key lock off" 4 twos_complement 2400 1 0 0
case_scratch "scratch 1x, scale=2 (450 ms)" 1 twos_complement 2400 2
case_scratch "scratch 1x, reverse" 1 twos_complement 2400 1 1
case_scratch "scratch 1x, per_turn=1200" 1 twos_complement 1200
case_scratch "scratch 1x, block 128" 1 sign_bit 2400 1 0 1 128
case_scratch "scratch 8x, block 128" 8 twos_complement 2400 1 0 1 128

# nudge: a quarter turn (600 counts at 2400 per turn) moves the music 25 ms on top of
# playing (key lock off: exact). Mark and check land on block starts, so the time
# played in between is a whole number of blocks.
# nudge EXTRA_MS -> "SCRIPT"
nudge() {
    awk -v extra="$1" 'BEGIN {
        T = 512 / 44100; km = 86; kc = 301                            # blocks: mark ~1.0 s, check ~3.5 s
        s = sprintf("0:autogain=0,0:mautogain=0,0:A.keylock,0.1:A.play,%.6f:A.mark", (km - 0.5) * T)
        for (i = 0; i < 25; i++) s = s sprintf(",%.4f:midi=B0_10_18", 1.5 + i * 0.02)   # 25 x 24 counts in 0.5 s
        s = s sprintf(",%.6f:A.moved=%.3f/0.05,%.6f:dropouts=0", (kc - 0.5) * T, (kc - km) * T * 1000 + extra, (kc - 0.5) * T)
        print s }'
}
run "nudge 1/4 turn = +25 ms" "midi cc 1 16 A_JOG twos_complement" "$(nudge 25)" 4
run "nudge 600 counts, per_turn=1200 = +50 ms" "midi cc 1 16 A_JOG twos_complement per_turn=1200" "$(nudge 50)" 4

# search while paused: turn 1/8 forward without touch -> the paused deck moves 225 ms and stays
search="0:autogain=0,0:mautogain=0,0.5:A.mark"
i=0; while [ $i -lt 20 ]; do search="$search,$(awk -v i=$i 'BEGIN{printf "%.4f:midi=B0_10_0F", 1.0 + i * 0.0116}')"; i=$((i + 1)); done
run "search while paused: 1/8 turn = +225 ms" "midi cc 1 16 A_JOG twos_complement" "$search,2:A.moved=225/0.01,3:A.moved=225/0.01,3:clicks=$CLICK" 3.5

# ... and PLAY goes on from there: PLAY on a block start, the check 85 blocks later
search2="${search%%,2:A.moved*}"
play=$(awk 'BEGIN { T = 512 / 44100; kp = 216; kc = 301
    printf "%.6f:A.play,%.6f:A.moved=%.3f/0.5", (kp - 0.5) * T, (kc - 0.5) * T, 225 + (kc - kp) * T * 1000 }')
run "search, then PLAY goes on from there" "midi cc 1 16 A_JOG twos_complement" "$search2,$play" 3.6

# MIDI learn finds the wheel itself: one full turn clockwise, then a little back -> the
# control, its style, its direction and its counts per turn (snapped to a common
# resolution within 6 %: no hand turns exactly one turn; otherwise kept as turned)
# learn NAME STYLE COUNTS_IN_THE_TURN REVERSED EXPECTED_LOG_TEXT
learn() {
    s=$(awk -v style="$2" -v n="$3" -v rev="$4" '
    function enc(s) { if (style == "offset64") return 64 + s; if (style == "sign_bit") return s > 0 ? s : 64 - s; return s < 0 ? s + 128 : s }
    BEGIN {
        per = int((n + 299) / 300); sign = rev ? -1 : 1; t = 0.1; sent = 0; s = "0.05:learn=A_JOG"
        while (sent < n) { c = n - sent < per ? n - sent : per; sent += c; t += 0.001; s = s sprintf(",%.4f:midi=B0_10_%02X", t, enc(sign * c)) }
        t += 0.05
        for (i = 0; i < 10; i++) { t += 0.001; s = s sprintf(",%.4f:midi=B0_10_%02X", t, enc(-sign * 2)) }   # a little back
        print s }')
    d="$OUT/$1"; mkdir -p "$d"; : > "$d/mapping.conf"
    OD2_TEST=1 SDL_VIDEODRIVER=dummy OD2_DATA="$PWD/$d" OD2_MIDI_DEV=__none__ OD2_SECONDS=2 OD2_SCRIPT="$s" "$BIN" > "$d/log.txt" 2>&1
    if grep -q "mapping: learned $5" "$d/log.txt"; then
        pass=$((pass + 1)); printf '  ok    %-40s %s\n' "$1" "$(grep -o 'learned A_JOG.*' "$d/log.txt")"
    else
        fail=$((fail + 1)); printf '  FAIL  %-40s expected "%s", got: %s\n' "$1" "$5" "$(grep -o 'learned.*' "$d/log.txt" || echo nothing)"
    fi
}
learn "learn: 2400 per turn, two's complement" twos_complement 2400 0 "A_JOG = cc 16 ch 1 twos_complement, 2400 counts per turn"
learn "learn: 720 per turn, offset64" offset64 720 0 "A_JOG = cc 16 ch 1 offset64, 720 counts per turn"
learn "learn: 128 per turn, sign-bit" sign_bit 128 0 "A_JOG = cc 16 ch 1 sign_bit, 128 counts per turn"
learn "learn: 4096 per turn, reversed" twos_complement 4096 1 "A_JOG = cc 16 ch 1 twos_complement reverse, 4096 counts per turn"
learn "learn: 360 per turn, sign-bit reversed" sign_bit 360 1 "A_JOG = cc 16 ch 1 sign_bit reverse, 360 counts per turn"
learn "learn: turned 2328 (3 % short) -> 2400" twos_complement 2328 0 "A_JOG = cc 16 ch 1 twos_complement, 2400 counts per turn (the turn gave 2328)"
learn "learn: 1700 (no common value near)" offset64 1700 0 "A_JOG = cc 16 ch 1 offset64, 1700 counts per turn"

echo "jog wheel tests: $pass passed, $fail failed"
[ $fail -eq 0 ]
