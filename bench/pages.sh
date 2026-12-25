#!/bin/sh
# What a page costs to send and to show, counted. The benchmark is the app in
# bench/pages: a board of fifty topics inside a layout, with a reading list
# component on it. Its rows are in bench/pages.golden, which says what each
# one counts.
#
#   KANSO=...  KANSO_COUNT=...  sh bench/pages.sh [--write]
#
# KANSO_COUNT is kanso's count_module example, built in a kanso checkout with
# `cargo build --release --example count_module`. It runs a wasm module once
# and reports the instructions executed, the same on every machine. The
# server's entries are built for wasm too and counted the same way, because
# that count can be pinned and a native one cannot. Each runs on the runtime
# for wasm32 the build writes beside it.
#
# Without --write the rows are compared with the golden, and a difference
# fails. With it the golden's rows are rewritten and its header kept.
set -e
cd "$(dirname "$0")/.."
KANSO=${KANSO:-kanso}
golden=bench/pages.golden
if [ -z "${KANSO_COUNT:-}" ]; then
  echo "bench/pages.sh: KANSO_COUNT is not set" >&2
  exit 2
fi

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
for entry in records data payload html shell browser; do
  (cd bench/pages && "$KANSO" build "$entry.kso" --wasm > "$work/$entry.build" 2>&1) || {
    cat "$work/$entry.build" >&2
    exit 1
  }
  mv "bench/pages/$entry.wasm" "$work/$entry.wasm"
  mv "bench/pages/runtime.wasm" "$work/runtime.wasm"
  rm -f "bench/pages/$entry.ll"
done

# One run: the module's output in $work/$1.out, and the count on stdout.
counted() {
  name=$1
  module=$2
  shift 2
  "$KANSO_COUNT" "$work/runtime.wasm" "$work/$module.wasm" "$@" \
    > "$work/$name.out" 2> "$work/$name.err" || {
    cat "$work/$name.err" >&2
    exit 1
  }
  sed -n 's/^instructions=//p' "$work/$name.err"
}

records=$(counted records records)
data=$(counted data data)
html=$(counted html html)
shell=$(counted shell shell)

# The browser module is handed the page's bytes as the page script hands
# them over, in base64, and an action as a click does: the component, the
# action, the state the page holds and the answers so far. The bytes come
# from a run of their own, which prints them in base64 and is not counted.
counted payload payload > /dev/null
base64 -d < "$work/payload.out" > "$work/page.bin"
{ printf '\n\n'; tr -d '\n' < "$work/payload.out"; } > "$work/page.event"
printf 'x' > "$work/none.event"
node -e '
  const fs = require("fs");
  const html = fs.readFileSync(process.argv[1], "utf8");
  const state = /data-state="([^"]*)"/.exec(html)[1];
  fs.writeFileSync(process.argv[2], state);
  fs.writeFileSync(process.argv[3], ["reading", "saved_next", state, "[]"].join("\n"));
' "$work/html.out" "$work/state" "$work/act.event"

start=$(counted start browser "SENRO_EVENT=@$work/none.event")
page=$(counted page browser "SENRO_EVENT=@$work/page.event")
act=$(counted act browser "SENRO_EVENT=@$work/act.event")

# The page the module rendered from the data is the page the server sent a
# browser that asked for the page.
printf '\n' >> "$work/html.out"
if ! cmp -s "$work/html.out" "$work/page.out"; then
  echo "bench/pages.sh: the module's page differs from the server's" >&2
  diff "$work/html.out" "$work/page.out" | head -5 >&2
  exit 1
fi

rows="page_bytes=$(wc -c < "$work/page.bin" | tr -d ' ')
state_bytes=$(wc -c < "$work/state" | tr -d ' ')
server_records_instructions=$records
server_data_instructions=$data
server_html_instructions=$html
server_shell_instructions=$shell
browser_start_instructions=$start
browser_page_instructions=$page
browser_act_instructions=$act"

if [ "${1:-}" = "--write" ]; then
  { grep '^#' "$golden"; echo "$rows"; } > "$work/golden"
  cp "$work/golden" "$golden"
  echo "$rows"
  exit 0
fi
echo "$rows" > "$work/rows"
grep -v '^#' "$golden" > "$work/want"
if cmp -s "$work/want" "$work/rows"; then
  echo "bench/pages: every row reads as bench/pages.golden pins it"
  exit 0
fi
echo "bench/pages: rows differ from bench/pages.golden (golden <, here >)" >&2
diff "$work/want" "$work/rows" >&2 || true
echo "=== every row as measured here, to copy into the golden" >&2
echo "$rows" >&2
exit 1
