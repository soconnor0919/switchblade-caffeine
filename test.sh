#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
tmp=$(mktemp -d /tmp/caffeine-test.XXXXXXXX)
export CAFFEINE_TEST_DIR="$tmp/session"
cli="$tmp/helper"
cleanup() {
    if [[ -x "$cli" ]]; then "$cli" stop >/dev/null || true; fi
    rm -rf "$tmp"
}
trap cleanup EXIT
cp main.blood duration.blood package.blood Status.h switchblade.toml "$tmp/"
{ echo '#define CAFFEINE_TEST 1'; cat power.m; } >"$tmp/power.m"
(cd "$tmp" && blood build --release -o helper)
if nm -u "$cli" | grep 'IOPMAssertion'; then echo "Unexpected real power API in test helper"; exit 1; fi

expect() {
    local pattern="$1" result
    shift
    result=$("$cli" "$@")
    printf '%s -> %s\n' "$*" "$result"
    [[ "$result" == $pattern ]] || { echo "Expected $pattern" >&2; exit 1; }
}
row() {
    local actual
    actual=$(curl --noproxy '*' --max-time 1 -fs -H 'X-Caffeine: status' http://127.0.0.1:48672/status || echo off)
    [[ "$actual" == $1 ]] || { echo "Unexpected result: $actual" >&2; exit 1; }
}
expect 'Caffeine off' status
row 'off'
expect 'Start a timed*' extend 15m
expect 'Try*' timer
expect 'Try*' timer '10 minutes extra'
expect 'Try*' timer 'hf'
expect 'Try*' timer 'hf hr extra'
expect 'Try*' timer '366 days'
[[ ! -S "$CAFFEINE_TEST_DIR/session.sock" ]]
expect 'Caffeine on*Until stopped' start
row 'unlimited'
expect 'Start a timed*' extend 20m
expect 'Caffeine on*Until stopped' status
expect 'Caffeine on*30 minutes*' timer 'hf hr'
expect 'Caffeine on*1 hour*' extend 'HF HR'
expect 'Caffeine on*30 minutes*' toggle 'half hr'
expect 'Caffeine on*30 minutes*' timer 'hfhr'
expect 'Caffeine on*30 minutes*' timer 'hf hour'
expect 'Caffeine on*1 hour*30 minutes*' timer '1 hr and hf hr'
expect 'Caffeine on*30 minutes*' timer 'half an hour'
expect 'Caffeine on*45 minutes*' timer 'three quarters of an hour'
expect 'Caffeine on*1 hour*' extend '1/4 hr'
expect 'Caffeine on*1 hour*30 minutes*' toggle '1½h'
expect 'Caffeine on*30 minutes*' timer 'half an hour'
row 'timed 30m left · Until *'
expect 'Caffeine on*45 minutes*' extend 'a quarter of an hour'
row 'timed 45m left · Until *'
expect 'Try*' timer 0m
expect 'Unable*' timer 137s
row 'timed 45m left · Until *'
expect 'Caffeine on*45 minutes*' status
expect 'Caffeine on*1 hour*20 minutes*' timer '1h 20m'
row 'timed 1h 20m left · Until *'
expect 'Caffeine on*25 minutes*' timer 'for the next twenty-five minutes'
expect 'Caffeine on*1 hour*30 minutes*' timer 'an hour and a half'
for preset in 15m 30m 1h 2h; do expect 'Caffeine on*Until*' timer "$preset"; done
expect 'Caffeine off' stop
cmp switchblade.toml "$tmp/switchblade.toml"
expect 'Caffeine off' stop
expect 'Caffeine on*' timer 61s
row 'timed 2m left · Until *'
sleep 1.2
row 'timed Less than a minute left'
expect 'Caffeine on*' timer 1s
sleep 1.2
row 'off'
expect 'Caffeine off' status
[[ ! -S "$CAFFEINE_TEST_DIR/session.sock" ]]
expect 'Caffeine on*' timer 15m
for i in {1..5}; do "$cli" extend 1m >/dev/null & done
wait
expect 'Caffeine on*20 minutes*' status
expect 'Caffeine off' stop
cmp switchblade.toml "$tmp/switchblade.toml"
expect 'Caffeine on*Until stopped' toggle
row 'unlimited'
expect 'Caffeine off' toggle
expect 'Caffeine on*30 minutes*' toggle 'half an hour'
expect 'Try*' toggle 'oops'
row 'timed 30m left · Until *'
# A web request cannot control a session or read it without the custom header.
for path in status stop; do
    if curl --noproxy '*' --max-time 1 -fs "http://127.0.0.1:48672/$path"; then exit 1; fi
done
if curl --noproxy '*' --max-time 1 -fs -H 'X-Caffeine: status' -X POST http://127.0.0.1:48672/stop; then exit 1; fi
row 'timed 30m left · Until *'
expect 'Caffeine off' toggle
