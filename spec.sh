#!/bin/sh
# senro's specs, run against the kanso the repo pins (.kanso-version):
#
#   KANSO=/path/to/kanso sh spec.sh
#
# Every module and example checks clean; the guestbook derives the schema,
# route table and views its golden holds; each app under spec/runs prints its
# golden on both engines, and one with a browser module answers its events
# natively, interpreted and as wasm; spec/runs/pages renders a page in the
# browser module as the server rendered it; each app under spec/db, run
# against a live Postgres, prints its golden on both engines, and PGOPTIONS
# reaches the server (spec/options); each app under
# spec/serve, served and asked over HTTP, answers its golden, and one logs the
# requests as its golden holds them; an app started before its database
# waits for it (spec/started_early); each app under spec/buckets keeps its
# files in an S3 store and answers its golden; the guestbook and the pantry, used in a
# browser, update in place without a reload, and a list whose rows
# carry keys changes only where its rows did; the generators write
# examples/notebook, which checks and serves its resource, and whose own
# specs pass under `senro test`; `senro server` builds a new app's browser
# module before it starts the app; a visit's writes are rolled back, and it
# reads the mail it queued; a lock on a guestbook account runs out by the
# clock (spec/lapsed); pages listening for
# changes cost the server a connection each and Postgres nothing
# (spec/live); each app under spec/errors is refused with the message its
# golden holds; wire and a second writing of its format read each other's
# bytes (spec/wire); and the benchmark page costs what bench/pages.golden
# pins (bench/pages.sh).
# Set SPEC_WRITE=1 to rewrite the goldens from what this kanso says.
set -u
KANSO=${KANSO:-kanso}
# Passwords are stretched by thirty rounds of PBKDF2, so the interpreter
# signs a visitor in quickly; spec/runs/passwords checks that the setting
# reaches the digest.
export SENRO_PASSWORD_ROUNDS=30
fail=0
here=$(pwd)

note() { echo "$1"; }
bad() { echo "FAIL: $1"; fail=1; }

# kanso writes its runtime for wasm32 beside every module it builds for the
# browser, when kanso itself was built where clang, wasm-ld and wasi-libc are
# (kanso#2533). The specs that run a module as wasm want one and are skipped
# without it, unless SENRO_WASM=required, as CI sets, makes the skip a
# failure.
wasm=""
probe=$(mktemp -d)
printf 'print "probe"\n' > "$probe/probe.kso"
if (cd "$probe" && "$KANSO" build probe.kso --wasm > /dev/null 2>&1) && [ -s "$probe/runtime.wasm" ]; then
  wasm=yes
fi
rm -rf "$probe"
no_wasm() {
  if [ "${SENRO_WASM:-}" = required ]; then
    bad "$1: this kanso writes no runtime for wasm32"
  else
    note "SKIPPED: $1 (this kanso writes no runtime for wasm32)"
  fi
}

note "== every module and example checks"
for d in bots names routes models web pg kata wire objects cbor passkeys spec/held spec/wire/checked data mail jobs passwords tokens clock accounts generate senro.kso examples/guestbook examples/notebook examples/pantry examples/pg spec/lapsed/later spec/live/sessions spec/options bench/pages/data.kso bench/pages/html.kso bench/pages/shell.kso bench/pages/browser.kso; do
  if out=$("$KANSO" check "$d" 2>&1); then
    note "ok: $d"
  else
    bad "$d"
    echo "$out"
  fi
done

note "== the guestbook derives its schema and routes"
got=$("$KANSO" derived examples/guestbook 2>&1)
if [ "${SPEC_WRITE:-}" = 1 ]; then
  printf '%s\n' "$got" > spec/guestbook.derived
fi
if printf '%s\n' "$got" | diff spec/guestbook.derived - >/dev/null; then
  note "ok: spec/guestbook.derived"
else
  bad "spec/guestbook.derived"
  printf '%s\n' "$got" | diff spec/guestbook.derived -
fi

note "== each app under spec/runs prints its golden, natively and interpreted"
for d in spec/runs/*/; do
  name=$(basename "$d")
  want="spec/runs/$name.stdout"
  for engine in native interp; do
    if [ "$engine" = interp ]; then
      got=$(cd "$d" && "$KANSO" run . --interp 2>&1)
    else
      got=$(cd "$d" && "$KANSO" run . 2>&1)
    fi
    if [ "${SPEC_WRITE:-}" = 1 ] && [ "$engine" = native ]; then
      printf '%s\n' "$got" > "$want"
    fi
    if printf '%s\n' "$got" | diff "$want" - >/dev/null; then
      note "ok: $name ($engine)"
    else
      bad "$name ($engine)"
      printf '%s\n' "$got" | diff "$want" -
    fi
  done
done

if [ "${SPEC_WRITE:-}" = 1 ]; then
  for n in 1 5 6; do
    printf '\t\t%s\n' "$(sed -n ${n}p spec/runs/pages.stdout)"
  done > spec/runs/pages.events
fi

note "== each browser module answers its events on every engine"
# An app under spec/runs with a browser.kso and a list of events in
# spec/runs/<app>.events, one to a line as the component, the action and the
# state separated by tabs, answers each as spec/runs/<app>.answers holds,
# natively, interpreted and built for the browser. The file writes a state as
# JSON, and spec/held turns it into the bytes a page holds. A page is an
# event with no component and no action, whose third field is the page's
# bytes in base64. A fourth field is the answers a
# provider's calls have had so far and a fifth the event's value, a JSON
# string, each sent as a line of its own. The browser build is run
# by spec/browser/module.mjs against the runtime the build wrote beside it.
# The JavaScript that runs it is the page script's own, which
# spec/browser/runner prints.
runner=$(mktemp)
(cd spec/browser/runner && "$KANSO" run .) > "$runner" 2>&1 || bad "the page script's module runner prints"
tab=$(printf '\t')
nl='
'
for events in spec/runs/*.events; do
  name=$(basename "$events" .events)
  d=spec/runs/$name
  want=spec/runs/$name.answers
  engines="native interp"
  built=$(mktemp -d)
  if [ -n "$wasm" ]; then
    if (cd "$d" && "$KANSO" build browser.kso --wasm > /dev/null 2>&1); then
      mv "$d/browser.wasm" "$built/app.wasm"
      mv "$d/runtime.wasm" "$built/runtime.wasm"
      engines="$engines wasm"
    else
      bad "$name builds for the browser"
    fi
    rm -f "$d/browser.ll" "$d/runtime.wasm"
  else
    no_wasm "$name as wasm"
  fi
  for engine in $engines; do
    got=$(while IFS= read -r line; do
      component=$(printf '%s' "$line" | cut -f1)
      action=$(printf '%s' "$line" | cut -f2)
      state=$(printf '%s' "$line" | cut -f3)
      if [ -z "$component$action" ]; then
        held=$state
      else
        held=$(cd spec/held && SENRO_STATE="$state" "$KANSO" run . 2>&1)
      fi
      # Joined by hand: a command substitution would drop the newlines a page
      # event ends in.
      event="$component$nl$action$nl$held"
      case "$line" in
        *"$tab"*"$tab"*"$tab"*) event="$event$nl$(printf '%s' "$line" | cut -f4- | tr '\t' '\n')" ;;
      esac
      case $engine in
        native) (cd "$d" && SENRO_EVENT="$event" "$KANSO" run browser.kso 2>&1) ;;
        interp) (cd "$d" && SENRO_EVENT="$event" "$KANSO" run browser.kso --interp 2>&1) ;;
        wasm) node spec/browser/module.mjs "$runner" "$built/runtime.wasm" "$built/app.wasm" "$event" 2>&1 ;;
      esac
      echo "--"
    done < "$events")
    if [ "${SPEC_WRITE:-}" = 1 ] && [ "$engine" = native ]; then
      printf '%s\n' "$got" > "$want"
    fi
    if printf '%s\n' "$got" | diff "$want" - >/dev/null; then
      note "ok: $name answers its events ($engine)"
    else
      bad "$name answers its events ($engine)"
      printf '%s\n' "$got" | diff "$want" -
    fi
  done
  rm -rf "$built"
done

note "== the browser renders a page as the server rendered it"
# spec/runs/pages prints a page as the bytes a browser is sent, then the page
# drawn by the server from the records, drawn from those bytes, and drawn by
# its templates called directly. Its first event is those bytes, and the
# browser module's answer to it is the same page, byte for byte. Its other
# two are the bytes as another compile would mark them and the bytes cut
# short, and the module draws nothing from either.
server_page=$(sed -n 2p spec/runs/pages.stdout)
bytes_page=$(sed -n 3p spec/runs/pages.stdout)
template_page=$(sed -n 4p spec/runs/pages.stdout)
browser_page=$(sed -n 1p spec/runs/pages.answers)
if [ "$server_page" = "$template_page" ] && [ "$server_page" = "$bytes_page" ]; then
  note "ok: pages renders from its bytes as from its records"
else
  bad "pages renders differently from its bytes"
fi
if [ "$server_page" = "$browser_page" ]; then
  note "ok: pages renders the same in the browser"
else
  bad "pages renders differently in the browser"
fi

note "== each app under spec/db says what its golden says against Postgres"
# These connect to a Postgres that trusts 127.0.0.1:54329, as CI's service
# does, and that serves TLS with spec/tls's certificate for localhost, whose
# authority they trust. SENRO_NO_DB=1 skips them and says so.
if [ "${SENRO_NO_DB:-}" = 1 ]; then
  note "SKIPPED: spec/db (SENRO_NO_DB=1)"
else
  for d in spec/db/*/; do
    name=$(basename "$d")
    want="spec/db/$name.out"
    for engine in native interp; do
      if [ "$engine" = interp ]; then
        got=$(cd "$d" && SSL_CERT_FILE="$here/spec/tls/ca.pem" "$KANSO" run . --interp 2>&1)
      else
        got=$(cd "$d" && SSL_CERT_FILE="$here/spec/tls/ca.pem" "$KANSO" run . 2>&1)
      fi
      if [ "${SPEC_WRITE:-}" = 1 ] && [ "$engine" = native ]; then
        printf '%s\n' "$got" > "$want"
      fi
      if printf '%s\n' "$got" | diff "$want" - >/dev/null; then
        note "ok: $name ($engine)"
      else
        bad "$name ($engine)"
        printf '%s\n' "$got" | diff "$want" -
      fi
    done
  done
  # PGOPTIONS is what the host sets every session's settings with, as libpq
  # reads it, and the server reports the timeout it carried.
  for engine in native interp; do
    flag=""; [ "$engine" = interp ] && flag="--interp"
    got=$(cd spec/options && PGOPTIONS='-c statement_timeout=1234' "$KANSO" run . $flag 2>&1)
    if [ "${SPEC_WRITE:-}" = 1 ] && [ "$engine" = native ]; then
      printf '%s\n' "$got" > spec/options.out
    fi
    if printf '%s\n' "$got" | diff spec/options.out - >/dev/null; then
      note "ok: PGOPTIONS reaches the server ($engine)"
    else
      bad "PGOPTIONS reaches the server ($engine)"
      printf '%s\n' "$got" | diff spec/options.out -
    fi
  done
fi

note "== each app under spec/serve answers its golden, natively and interpreted"
# Each is served and asked for /nested with curl. Its answer is another
# request to the same server, made while the first waits, so a server that
# answers one connection at a time hangs and the request times out. Two of
# them, spec/serve/logged and spec/serve/answered, are also held to the log
# the server wrote. These
# use Postgres for their sessions, so SENRO_NO_DB=1 skips them too.
if [ "${SENRO_NO_DB:-}" = 1 ]; then
  note "SKIPPED: spec/serve (SENRO_NO_DB=1)"
else
  for d in spec/serve/*/; do
    name=$(basename "$d")
    want="spec/serve/$name.out"
    port=$(sed -n 's/^web\/serve \([0-9]*\) .*/\1/p' "$d/main.kso")
    # Below 32768, where Linux starts handing out the local ports of
    # outgoing connections. A port in that range can be held by one of this
    # run's own connections to Postgres when the app comes to listen on it.
    if [ "$port" -ge 32768 ]; then
      bad "$name listens on $port, among the ports outgoing connections take"
      continue
    fi
    for engine in native interp; do
      flag=""
      [ "$engine" = interp ] && flag=--interp
      log=$(mktemp)
      # The server may hold 256 files open, so one that keeps a connection
      # after its client has gone runs out within a spec
      # (spec/serve/hung_up).
      # A fixture with an `env` file beside it is served with those
      # variables set (spec/serve/secret_from_env).
      envs=""
      [ -f "$d/env" ] && envs=$(cat "$d/env")
      (cd "$d" && ulimit -n 256 && exec env $envs "$KANSO" run . $flag) > "$log" 2>&1 &
      server=$!
      tries=0
      while ! grep -q "senro on port" "$log" && [ $tries -lt 600 ]; do
        sleep 0.1
        tries=$((tries + 1))
      done
      # Half a minute, since spec/serve/idle waits out a session's window.
      got=$(curl -s -m 30 "http://127.0.0.1:$port/nested")
      # What the server wrote is read before it is stopped. A request's line
      # is written before its answer, so every line is there by now, and a
      # server being ended may add a word about the signal that ended it.
      lines=$(sed 's/ in [0-9]*ms$/ in Nms/' "$log")
      pkill -P "$server" 2>/dev/null
      kill "$server" 2>/dev/null
      wait "$server" 2>/dev/null
      if [ "${SPEC_WRITE:-}" = 1 ] && [ "$engine" = native ]; then
        printf '%s\n' "$got" > "$want"
      fi
      if printf '%s\n' "$got" | diff "$want" - >/dev/null; then
        note "ok: $name ($engine)"
      else
        bad "$name ($engine)"
        printf '%s\n' "$got" | diff "$want" -
        cat "$log"
      fi
      # An app with a golden beside it for what the server wrote
      # (spec/serve/<name>.log) is held to that too: the line for each
      # request it answered, the milliseconds each took read as N.
      wrote="spec/serve/$name.log"
      if [ -f "$wrote" ]; then
        if [ "${SPEC_WRITE:-}" = 1 ] && [ "$engine" = native ]; then
          printf '%s\n' "$lines" > "$wrote"
        fi
        if printf '%s\n' "$lines" | diff "$wrote" - >/dev/null; then
          note "ok: $name's log ($engine)"
        else
          bad "$name's log ($engine)"
          printf '%s\n' "$lines" | diff "$wrote" -
        fi
      fi
      rm -f "$log"
    done
  done
fi

note "== an app started before its database waits for it"
# spec/started_early. The guestbook starts against a port where no Postgres
# answers yet, as an app does when systemd starts it while Postgres is still
# restarting. Once the app says it is waiting, a relay to the spec's Postgres
# opens there, and the app migrates and serves. Before, app/run stopped at
# the first refused connection, so the line never came and nothing served.
if [ "${SENRO_NO_DB:-}" = 1 ]; then
  note "SKIPPED: spec/started_early (SENRO_NO_DB=1)"
elif ! command -v node >/dev/null; then
  note "SKIPPED: spec/started_early (no node)"
else
  early_log=$(mktemp)
  (cd examples/guestbook && PGHOST=127.0.0.1 PGPORT=24439 PORT=24438 \
    exec "$KANSO" run .) > "$early_log" 2>&1 &
  early=$!
  tries=0
  while ! grep -q "waiting for Postgres" "$early_log" && [ $tries -lt 600 ]; do
    sleep 0.1
    tries=$((tries + 1))
  done
  node spec/started_early/relay.mjs 24439 54329 &
  relay=$!
  tries=0
  while ! grep -q "senro on port" "$early_log" && [ $tries -lt 600 ]; do
    sleep 0.1
    tries=$((tries + 1))
  done
  status=$(curl -s -o /dev/null -w '%{http_code}' -m 30 http://127.0.0.1:24438/)
  # Read before the app is ended: its runner may report the signal as an error.
  early_errors=$(grep -c "^error" "$early_log")
  pkill -P "$early" 2>/dev/null
  kill "$early" "$relay" 2>/dev/null
  wait "$early" "$relay" 2>/dev/null
  if [ "$status" = 200 ] && grep -q "waiting for Postgres" "$early_log" \
    && [ "$early_errors" = 0 ]; then
    note "ok: an app started before its database waits for it"
  else
    bad "an app started before its database waits for it (status $status)"
    cat "$early_log"
  fi
  rm -f "$early_log"
fi

note "== the generator writes examples/notebook, which checks and serves"
# `generate new`, `generate scaffold` and `generate authentication` write an
# app at spec/notebook, made afresh each run, with lines under pages under
# notes, a resource nested two deep, and refuse a resource that is
# there, a name or field they cannot read, a parent the app does not have,
# and authentication twice or for no app. What they write must be
# examples/notebook byte for byte, once the secret authentication made at
# random is set aside: the two sit at the same depth, so their imports of
# senro read the same. The app must check, and served natively and
# interpreted it must make an account, list, make, show, change and remove
# a note and a page under it, sign out, and reset a lost password through
# the mail it sends (spec/generate/drive.sh). Serving uses Postgres, so
# SENRO_NO_DB=1 skips that part.
# A migration's file is stamped with the moment it was written, so the
# clock is pinned here: three migrations written in one second take that
# second and the two after it.
gen=spec/notebook
rm -rf "$gen"
made=$({
  export KANSO_NOW=1794420312000
  "$KANSO" run generate -- new "$gen"
  "$KANSO" run generate -- scaffold "$gen" note title:text pages:int \
    cover:attachment
  "$KANSO" run generate -- scaffold "$gen" page body:text note:references
  "$KANSO" run generate -- scaffold "$gen" line words:text page:references
  "$KANSO" run generate -- authentication "$gen"
  "$KANSO" run generate -- resource "$gen" reading title:text minutes:int
  "$KANSO" run generate -- resource "$gen" reading title:text
  "$KANSO" run generate -- resource "$gen" photo cover:attachment
  "$KANSO" run generate -- resource "$gen" chapter body:text note:references
  "$KANSO" run generate -- scaffold "$gen" note title:text
  "$KANSO" run generate -- scaffold "$gen" book title:words
  "$KANSO" run generate -- scaffold "$gen" book Title:text
  "$KANSO" run generate -- scaffold "$gen" book id:int
  "$KANSO" run generate -- scaffold "$gen" book title:text:loud
  "$KANSO" run generate -- scaffold "$gen" Book title:text
  "$KANSO" run generate -- scaffold "$gen" chapter body:text volume:references
  "$KANSO" run generate -- scaffold "$gen" book note:references page:references
  "$KANSO" run generate -- authentication "$gen"
  "$KANSO" run generate -- authentication spec/nowhere
  "$KANSO" run generate -- migration spec/nowhere add_pages_to_books pages:int
  SENRO_HOME=spec/nowhere "$KANSO" run generate -- new spec/homeless >/dev/null
  rm -rf spec/homeless
} 2>&1)
# The secret is 32 random bytes in hex, and the copy compared is given a
# fixed one.
if grep -qE '^pub secret = "[0-9a-f]{64}"$' "$gen/session.kso"; then
  note "ok: generate authentication makes a secret at random"
else
  bad "generate authentication makes a secret at random"
  grep -n "secret =" "$gen/session.kso"
fi
fixed='pub secret = "made at random by generate authentication"'
kept=$(sed "s/^pub secret = \".*\"$/$fixed/" "$gen/session.kso")
printf '%s\n' "$kept" > "$gen/session.kso"
if [ "${SPEC_WRITE:-}" = 1 ]; then
  printf '%s\n' "$made" > spec/generate/made.out
  rm -rf examples/notebook
  cp -R "$gen" examples/notebook
fi
if printf '%s\n' "$made" | diff spec/generate/made.out - >/dev/null; then
  note "ok: generate writes and refuses"
else
  bad "generate writes and refuses"
  printf '%s\n' "$made" | diff spec/generate/made.out -
fi
if diff -r examples/notebook "$gen" >/dev/null; then
  note "ok: what generate writes is examples/notebook"
else
  bad "what generate writes is examples/notebook"
  diff -r examples/notebook "$gen"
fi
# The `senro` command, as an app's author runs it: `senro new` from a
# directory outside senro, and authentication in a second such app, whose
# files come from senro's own tree; then from the first app's directory a
# controller, a model, a migration of each kind its name can ask for, a
# mailer, a job, the list of generators with one the app ships, that
# generator, the app's routes, and each thing the command refuses, ending
# with a job asked of an entry that no longer finds jobs. Each app must
# check as it is left. An app made outside senro imports senro by its name,
# so the checks read a hako cache whose `kanso-lang/senro` is this
# checkout, and they check the senro under test rather than a release.
case "$KANSO" in
  */*) kanso_at=$(cd "$(dirname "$KANSO")" && pwd)/$(basename "$KANSO") ;;
  *) kanso_at=$(command -v "$KANSO") ;;
esac
senro="$PWD/bin/senro"
cmd=$(mktemp -d)
hako=$(mktemp -d)
mkdir -p "$hako/kanso-lang"
ln -s "$PWD" "$hako/kanso-lang/senro"
ran=$(
  cd "$cmd"
  export KANSO="$kanso_at"
  export KANSO_HAKO="$hako"
  {
    "$senro" new blog
    "$senro" new kept > /dev/null
    (
      cd kept
      "$senro" generate authentication | sed 's/[0-9]\{14\}_/<stamp>_/'
      "$KANSO" check . | sed 's|^.*main.kso|main.kso|'
    )
    cd blog
    "$KANSO" check . | sed 's|^.*main.kso|main.kso|'
    "$senro" generate controller pages index show create
    export KANSO_NOW=1794420312000
    "$senro" generate model tag name:text:uniq
    "$senro" generate migration create_labels name:text
    "$senro" generate migration add_color_to_tags color:text post:references
    "$senro" generate migration rename_color_to_shade_in_tags
    "$senro" generate migration remove_shade_from_tags shade
    "$senro" generate migration tidy_up
    "$senro" g migration tidy_up
    "$senro" g migration Tidy-Up
    "$senro" g migration add_weight_to_tags weight:heavy
    "$senro" g migration create_the_longest_table_anyone_ever_named a:text
    "$senro" g model tag name:text
    "$senro" g model Tag name:text
    "$senro" generate mailer account welcome password_changed
    "$senro" g mailer account welcome
    "$senro" g mailer account Welcome
    sed 's|^import ".*/mail"$|import "<senro>/mail"|' account_mailer.kso
    "$KANSO" check account_mailer.kso
    "$senro" generate job tidy
    "$senro" g job tidy
    "$senro" g job Tidy
    cat tidy_job.kso
    ls migrations | while read -r f; do
      echo "== $f"
      sed 's|^import ".*/models"$|import "<senro>/models"|' "migrations/$f"
    done
    unset KANSO_NOW
    mkdir generators
    printf 'import "std/io"\nimport "std/os"\n\n' > generators/greeting.kso
    printf 'io/write "greeting: {os/args ()}\\n"\n' \
      >> generators/greeting.kso
    "$senro" generate
    "$senro" g greeting one two
    "$senro" routes
    "$senro" g nothing
    "$senro" g controller pages index
    "$senro" g controller things fly
    "$senro" g controller Things index
    "$senro" bogus
    "$KANSO" check . | sed 's|^.*main.kso|main.kso|'
    grep -v '^derive app/conventions$' main.kso > main.without
    mv main.without main.kso
    "$senro" g job sweep
  } 2>&1
)
rm -rf "$cmd" "$hako"
if [ "${SPEC_WRITE:-}" = 1 ]; then
  mkdir -p spec/command
  printf '%s\n' "$ran" > spec/command/ran.out
fi
if printf '%s\n' "$ran" | diff spec/command/ran.out - >/dev/null; then
  note "ok: the senro command writes, lists, runs and refuses"
else
  bad "the senro command writes, lists, runs and refuses"
  printf '%s\n' "$ran" | diff spec/command/ran.out -
fi
# `senro server` builds a new app's browser module into public/senro/,
# with the runtime it runs on and the mark that has the server send pages
# for it to draw, before it starts the app. A module that does not build
# takes the mark away, and the app is served all the same. There is no
# database here, so the app waits for one after the build
# (spec/started_early), and each run is stopped after 20 seconds; the line
# saying it waits is not one of the lines compared here.
served=spec/served
rm -rf "$served"
"$KANSO" run generate -- new "$served" > /dev/null
started() {
  (cd "$served" && KANSO="$KANSO" PGHOST=/nonexistent PGPORT=1 \
    timeout 20 sh "$here/bin/senro" server 2>&1 | grep '^senro:' \
    | grep -v 'waiting for Postgres')
}
if [ -n "$wasm" ]; then
  told=$(started)
  if [ -z "$told" ] && [ -s "$served/public/senro/app.wasm" ] \
    && [ -s "$served/public/senro/runtime.wasm" ] && [ -f "$served/public/senro/pages" ]; then
    note "ok: senro server builds the browser module first"
  else
    bad "senro server builds the browser module first"
    echo "$told"
    ls -l "$served/public/senro"
  fi
  printf 'browser/answer_pages [] nowhere/rendered\n' >> "$served/browser.kso"
  told=$(started)
  if [ "$told" = "senro: the browser module did not build, so the server draws every page" ] \
    && [ ! -e "$served/public/senro/pages" ]; then
    note "ok: a browser module that does not build leaves the server drawing"
  else
    bad "a browser module that does not build leaves the server drawing"
    echo "$told"
    ls -l "$served/public/senro"
  fi
else
  no_wasm "senro server builds the browser module first"
fi
rm -rf "$served"
# What the generators write and the pantry's modules go through their
# models: none of them names the pg module (kanso#2394).
sql=$(grep -n "pg/" "$gen/note.kso" "$gen/notes.kso" "$gen/page.kso" \
  "$gen/pages.kso" "$gen/reading.kso" "$gen/readings.kso" \
  "$gen/user.kso" "$gen/registration.kso" \
  "$gen/session.kso" "$gen/resets.kso" "$gen/confirmations.kso" \
  "$gen/unlocks.kso" "$gen/account_mailer.kso" examples/pantry/items.kso \
  examples/pantry/item.kso)
# The guestbook's modules hold no query either; its entry opens and closes
# the database and does nothing else with it.
asked=$(grep -n "pg/query\|pg/run\|pg/exec" examples/guestbook/*.kso \
  examples/guestbook/removal/*.kso)
sql="$sql$asked"
if [ -z "$sql" ]; then
  note "ok: the generators, the pantry and the guestbook write no SQL"
else
  bad "the generators, the pantry and the guestbook write no SQL"
  echo "$sql"
fi
if out=$("$KANSO" check "$gen" 2>&1); then
  note "ok: the generated app checks"
else
  bad "the generated app checks"
  echo "$out"
fi
if [ "${SENRO_NO_DB:-}" = 1 ]; then
  note "SKIPPED: serving the generated app (SENRO_NO_DB=1)"
else
  for engine in native interp; do
    flag=""
    [ "$engine" = interp ] && flag=--interp
    log=$(mktemp)
    outbox=$(mktemp -d)
    (cd "$gen" && PGHOST=127.0.0.1 PGPORT=54329 SENRO_MAIL="dir:$outbox" \
      exec "$KANSO" run . $flag) > "$log" 2>&1 &
    server=$!
    tries=0
    while ! grep -q "senro on port" "$log" && [ $tries -lt 600 ]; do
      sleep 0.1
      tries=$((tries + 1))
    done
    got=$(sh spec/generate/drive.sh 3000 "$outbox" 2>&1)
    # A passkey made, confirmed and signed in with in Chromium, whose
    # virtual authenticator stands in for a device's
    # (spec/generate/passkey.mjs), as spec/generate/passkey.out says.
    keyed=$(node spec/generate/passkey.mjs 3000 "$outbox" 2>&1)
    pkill -P "$server" 2>/dev/null
    kill "$server" 2>/dev/null
    wait "$server" 2>/dev/null
    if [ "${SPEC_WRITE:-}" = 1 ] && [ "$engine" = native ]; then
      printf '%s\n' "$got" > spec/generate/served.out
      printf '%s\n' "$keyed" > spec/generate/passkey.out
    fi
    if printf '%s\n' "$keyed" | diff spec/generate/passkey.out - >/dev/null; then
      note "ok: a passkey signs in to the generated app ($engine)"
    else
      bad "a passkey signs in to the generated app ($engine)"
      printf '%s\n' "$keyed" | diff spec/generate/passkey.out -
    fi
    if printf '%s\n' "$got" | diff spec/generate/served.out - >/dev/null; then
      note "ok: the generated app serves ($engine)"
    else
      bad "the generated app serves ($engine)"
      printf '%s\n' "$got" | diff spec/generate/served.out -
      cat "$log"
    fi
    rm -f "$log"
    rm -rf "$outbox"
  done
  # The app with Turnstile's keys set, natively: the sign-up form draws the
  # widget, a refused token is asked again, and the sign-in form has none
  # (spec/generate/turnstile.mjs, which stands in for Cloudflare).
  log=$(mktemp)
  outbox=$(mktemp -d)
  (cd "$gen" && PGHOST=127.0.0.1 PGPORT=54329 SENRO_MAIL="dir:$outbox" \
    TURNSTILE_SITE_KEY=the-site-key TURNSTILE_SECRET_KEY=the-secret \
    TURNSTILE_VERIFY=127.0.0.1:24427/siteverify \
    exec "$KANSO" run .) > "$log" 2>&1 &
  server=$!
  tries=0
  while ! grep -q "senro on port" "$log" && [ $tries -lt 600 ]; do
    sleep 0.1
    tries=$((tries + 1))
  done
  checked=$(node spec/generate/turnstile.mjs 3000 24427 2>&1)
  pkill -P "$server" 2>/dev/null
  kill "$server" 2>/dev/null
  wait "$server" 2>/dev/null
  if [ "${SPEC_WRITE:-}" = 1 ]; then
    printf '%s\n' "$checked" > spec/generate/turnstile.out
  fi
  if printf '%s\n' "$checked" | diff spec/generate/turnstile.out - >/dev/null; then
    note "ok: the generated app asks Turnstile"
  else
    bad "the generated app asks Turnstile"
    printf '%s\n' "$checked" | diff spec/generate/turnstile.out -
    cat "$log"
  fi
  rm -f "$log"
  rm -rf "$outbox"
  # The specs the generators wrote pass against the app they wrote them
  # for: `senro test` makes the test database when the server has none,
  # migrates it, and runs each example in a transaction it rolls back. The
  # line that says the database was made is there on a first run only, so
  # it is set aside.
  tested=$(cd "$gen" && PGHOST=127.0.0.1 PGPORT=54329 KANSO="$kanso_at" \
    "$senro" test 2>&1 | grep -v '^senro: made the database')
  if [ "${SPEC_WRITE:-}" = 1 ]; then
    printf '%s\n' "$tested" > spec/generate/tested.out
  fi
  if printf '%s\n' "$tested" | diff spec/generate/tested.out - >/dev/null; then
    note "ok: the generated app's specs pass (senro test)"
  else
    bad "the generated app's specs pass (senro test)"
    printf '%s\n' "$tested" | diff spec/generate/tested.out -
  fi
  # A visit's writes are gone when it is over: spec/generate/visits_test.kso,
  # run in the same app, makes a note on one visit and finds none on the next.
  cp spec/generate/visits_test.kso "$gen/visits_test.kso"
  visits=$(cd "$gen" && PGHOST=127.0.0.1 PGPORT=54329 KANSO="$kanso_at" \
    "$senro" test visits_test.kso 2>&1 | grep -v '^senro: made the database')
  rm -f "$gen/visits_test.kso"
  if [ "${SPEC_WRITE:-}" = 1 ]; then
    printf '%s\n' "$visits" > spec/generate/visits.out
  fi
  if printf '%s\n' "$visits" | diff spec/generate/visits.out - >/dev/null; then
    note "ok: a visit's writes are rolled back"
  else
    bad "a visit's writes are rolled back"
    printf '%s\n' "$visits" | diff spec/generate/visits.out -
  fi
  # A visit reads the mail its requests queued: spec/generate/mailed_test.kso
  # asks for a password reset, finds the letter, and follows its link.
  cp spec/generate/mailed_test.kso "$gen/mailed_test.kso"
  mailed=$(cd "$gen" && PGHOST=127.0.0.1 PGPORT=54329 KANSO="$kanso_at" \
    "$senro" test mailed_test.kso 2>&1 | grep -v '^senro: made the database')
  rm -f "$gen/mailed_test.kso"
  if [ "${SPEC_WRITE:-}" = 1 ]; then
    printf '%s\n' "$mailed" > spec/generate/mailed.out
  fi
  if printf '%s\n' "$mailed" | diff spec/generate/mailed.out - >/dev/null; then
    note "ok: a visit reads the mail it queued"
  else
    bad "a visit reads the mail it queued"
    printf '%s\n' "$mailed" | diff spec/generate/mailed.out -
  fi
fi
# A resource with many fields, written into the same app, still checks:
# every list the scaffold writes spans lines once it is too long for one.
# So does one nested under a note with a name as long as one may be.
wide="title:text author:text summary:text published_year:int page_count:int"
"$KANSO" run generate -- scaffold "$gen" book $wide isbn:text >/dev/null
"$KANSO" run generate -- scaffold "$gen" margin_footnote words:text \
  year:int scan:attachment note:references >/dev/null
if out=$("$KANSO" check "$gen" 2>&1); then
  note "ok: a resource with many fields checks"
else
  bad "a resource with many fields checks"
  echo "$out"
fi
rm -rf "$gen"

note "== pages listening for changes cost a connection each, and none once gone"
# spec/live/app is served with a heartbeat of 300 ms and twenty pages hold
# its stream at /senro/live open (spec/live/drive.sh). The server has one
# more file open for each and Postgres no more sessions; a change reaches
# every page; and once the pages have gone the server is back where it
# began without anyone writing. The files are counted under /proc, so the
# spec is skipped where there is none, and it uses Postgres, so
# SENRO_NO_DB=1 skips it too.
if [ "${SENRO_NO_DB:-}" = 1 ]; then
  note "SKIPPED: spec/live (SENRO_NO_DB=1)"
elif [ ! -d /proc/self/fd ]; then
  note "SKIPPED: spec/live (no /proc to count open files in)"
else
  for engine in native interp; do
    flag=""
    [ "$engine" = interp ] && flag=--interp
    log=$(mktemp)
    (cd spec/live/app && SENRO_LIVE_BEAT=300 exec "$KANSO" run . $flag) > "$log" 2>&1 &
    server=$!
    tries=0
    while ! grep -q "senro on port" "$log" && [ $tries -lt 600 ]; do
      sleep 0.1
      tries=$((tries + 1))
    done
    # Natively `kanso run` starts the program it built, and the server is
    # that child; interpreted, the server is kanso itself.
    pid=$(pgrep -P "$server" | head -1)
    [ -z "$pid" ] && pid=$server
    got=$(KANSO=$KANSO sh spec/live/drive.sh 24420 "$pid" 2>&1)
    pkill -P "$server" 2>/dev/null
    kill "$server" 2>/dev/null
    wait "$server" 2>/dev/null
    if [ "${SPEC_WRITE:-}" = 1 ] && [ "$engine" = native ]; then
      printf '%s\n' "$got" > spec/live/served.out
    fi
    if printf '%s\n' "$got" | diff spec/live/served.out - >/dev/null; then
      note "ok: pages listening ($engine)"
    else
      bad "pages listening ($engine)"
      printf '%s\n' "$got" | diff spec/live/served.out -
      cat "$log"
    fi
    rm -f "$log"
  done
fi

note "== a lock on a guestbook account runs out by the clock"
# The guestbook is served and used over HTTP (spec/lapsed/drive.sh): three
# wrong passwords lock an account, and an hour and a minute later a wrong
# password starts a new run of three and the right one signs in. A server
# of its own, since the sign-in limit is counted in the server's memory. It
# uses Postgres, so SENRO_NO_DB=1 skips it.
if [ "${SENRO_NO_DB:-}" = 1 ]; then
  note "SKIPPED: spec/lapsed (SENRO_NO_DB=1)"
else
  for engine in native interp; do
    flag=""
    [ "$engine" = interp ] && flag=--interp
    log=$(mktemp)
    outbox=$(mktemp -d)
    (cd examples/guestbook && PGHOST=127.0.0.1 PGPORT=54329 \
      SENRO_MAIL="dir:$outbox" exec "$KANSO" run . $flag) > "$log" 2>&1 &
    server=$!
    tries=0
    while ! grep -q "senro on port" "$log" && [ $tries -lt 600 ]; do
      sleep 0.1
      tries=$((tries + 1))
    done
    got=$(KANSO=$KANSO sh spec/lapsed/drive.sh 3000 "$outbox" 2>&1)
    pkill -P "$server" 2>/dev/null
    kill "$server" 2>/dev/null
    wait "$server" 2>/dev/null
    if [ "${SPEC_WRITE:-}" = 1 ] && [ "$engine" = native ]; then
      printf '%s\n' "$got" > spec/lapsed/served.out
    fi
    if printf '%s\n' "$got" | diff spec/lapsed/served.out - >/dev/null; then
      note "ok: a lock runs out ($engine)"
    else
      bad "a lock runs out ($engine)"
      printf '%s\n' "$got" | diff spec/lapsed/served.out -
      cat "$log"
    fi
    rm -f "$log"
    rm -rf "$outbox"
  done
fi

note "== each app under spec/buckets keeps its files in an S3 store"
# Each is served with the variables in its `env` file, which name a bucket
# in moto's S3 server on 127.0.0.1:5056, started here with the bucket made
# fresh, and asked for /nested. SENRO_MOTO names moto_server; without it, or
# with SENRO_NO_DB=1, they are skipped and say so.
if [ -z "${SENRO_MOTO:-}" ] || [ "${SENRO_NO_DB:-}" = 1 ]; then
  note "SKIPPED: spec/buckets (no SENRO_MOTO, or SENRO_NO_DB=1)"
else
  for d in spec/buckets/*/; do
    name=$(basename "$d")
    want="spec/buckets/$name.out"
    port=$(sed -n 's/^web\/serve \([0-9]*\) .*/\1/p' "$d/main.kso")
    for engine in native interp; do
      flag=""
      [ "$engine" = interp ] && flag=--interp
      "$SENRO_MOTO" -p 5056 > /dev/null 2>&1 &
      moto=$!
      tries=0
      while ! curl -s -o /dev/null http://127.0.0.1:5056/ && [ $tries -lt 100 ]; do
        sleep 0.1
        tries=$((tries + 1))
      done
      curl -s -o /dev/null -X PUT http://127.0.0.1:5056/tunes
      log=$(mktemp)
      (cd "$d" && exec env $(cat env) "$KANSO" run . $flag) > "$log" 2>&1 &
      server=$!
      tries=0
      while ! grep -q "senro on port" "$log" && [ $tries -lt 600 ]; do
        sleep 0.1
        tries=$((tries + 1))
      done
      got=$(curl -s -m 30 "http://127.0.0.1:$port/nested")
      pkill -P "$server" 2>/dev/null
      kill "$server" 2>/dev/null
      wait "$server" 2>/dev/null
      kill "$moto" 2>/dev/null
      wait "$moto" 2>/dev/null
      if [ "${SPEC_WRITE:-}" = 1 ] && [ "$engine" = native ]; then
        printf '%s\n' "$got" > "$want"
      fi
      if printf '%s\n' "$got" | diff "$want" - >/dev/null; then
        note "ok: $name ($engine)"
      else
        bad "$name ($engine)"
        printf '%s\n' "$got" | diff "$want" -
        cat "$log"
      fi
      rm -f "$log"
    done
  done
fi

note "== the guestbook, the pantry and a list, used in a browser, update in place"
# Each app is served and driven in each browser SENRO_BROWSERS names
# (chromium unless it says otherwise; CI adds firefox), through Playwright,
# which node must be able to require. Each prints what a visitor sees for
# spec/browser/<app>.out. They use Postgres, so SENRO_NO_DB=1 skips them too.
if [ "${SENRO_NO_DB:-}" = 1 ]; then
  note "SKIPPED: spec/browser (SENRO_NO_DB=1)"
else
  # Each app's page loads the app's module and the runtime built for wasm
  # (browser/build.sh): the guestbook renders its pages with it and the
  # pantry runs its planner. spec/browser/keyed is a list on its own, and its
  # golden counts what each change to the list asks of the page.
  apps=""
  if [ -n "$wasm" ]; then
    for app in guestbook:3000 pantry:3001 keyed:3002; do
      dir=examples/${app%:*}
      [ -d "$dir" ] || dir=spec/browser/${app%:*}
      if KANSO=$KANSO sh browser/build.sh "$dir"; then
        apps="$apps $app"
      else
        bad "${app%:*} builds for the browser"
      fi
    done
  else
    no_wasm "spec/browser"
  fi
  for app in $apps; do
    name=${app%:*}
    port=${app#*:}
    want=spec/browser/$name.out
    dir=examples/$name
    [ -d "$dir" ] || dir=spec/browser/$name
    for engine in native interp; do
      flag=""
      [ "$engine" = interp ] && flag=--interp
      # A server of its own for each browser: the sign-in limit is counted
      # in the server's memory, per address, and every browser here comes
      # from one. The database carries over, so a later run finds the
      # accounts an earlier one made.
      for browser in ${SENRO_BROWSERS:-chromium}; do
        log=$(mktemp)
        # The app's mail is written to files here, where the spec reads it.
        outbox=$(mktemp -d)
        (cd "$dir" && PGHOST=127.0.0.1 PGPORT=54329 PORT=$port \
          SENRO_MAIL="dir:$outbox" exec "$KANSO" run . $flag) > "$log" 2>&1 &
        server=$!
        tries=0
        while ! grep -q "senro on port" "$log" && [ $tries -lt 600 ]; do
          sleep 0.1
          tries=$((tries + 1))
        done
        got=$(node "spec/browser/$name.mjs" "$port" "$browser" "$outbox" 2>&1)
        if [ "${SPEC_WRITE:-}" = 1 ] && [ "$engine" = native ]; then
          printf '%s\n' "$got" > "$want"
        fi
        if printf '%s\n' "$got" | diff "$want" - >/dev/null; then
          note "ok: $name in $browser ($engine)"
        else
          bad "$name in $browser ($engine)"
          printf '%s\n' "$got" | diff "$want" -
          cat "$log"
          # What a failure cannot say for itself (kanso#2397): whether the
          # server still answers, and which kanso processes are alive, an
          # earlier spec's among them.
          echo "--- the server, asked for / after the failure"
          curl -sS -m 10 -o /dev/null \
            -w "GET /: %{http_code} in %{time_total}s\n" \
            "http://127.0.0.1:$port/" || echo "no answer in 10s"
          echo "--- kanso processes"
          ps -eo pid,ppid,stat,etime,args \
            | grep "[k]anso run\|[k]anso_run_" | cut -c1-160
        fi
        # A browser that crashes on the module is shown the finished page
        # when it comes back. Chromium alone can be crashed on request.
        if [ "$name $browser" = "guestbook chromium" ]; then
          if node spec/browser/crashed.mjs "$port" 2>&1 \
            | diff spec/browser/crashed.out -; then
            note "ok: a browser that crashed on the module ($engine)"
          else
            bad "a browser that crashed on the module ($engine)"
          fi
        fi
        pkill -P "$server" 2>/dev/null
        kill "$server" 2>/dev/null
        wait "$server" 2>/dev/null
        rm -f "$log"
        rm -rf "$outbox"
      done
    done
  done
fi

note "== the pantry's JavaScript is what jspm traces"
# `senro js check` traces the pantry's javascript/ again with the generator
# its package-lock.json pins, downloads every module the trace reaches from
# jspm.io, and fails when an install would change importmap.json or any file
# under vendor/javascript/. A copy of the pantry with one vendored file
# edited is refused as spec/javascript/edited.out says, a copy whose
# stylesheet imports a package nothing installed as
# spec/javascript/unknown_sheet.out says, and each app under
# spec/javascript is refused as its golden says. The check needs jspm.io, so
# SENRO_NO_NET=1 skips the pantry's part and says so.
if [ "${SENRO_NO_NET:-}" = 1 ]; then
  note "SKIPPED: the pantry's senro js check (SENRO_NO_NET=1)"
elif ! (cd examples/pantry && npm ci --no-audit --no-fund >/dev/null 2>&1); then
  bad "the pantry's node packages install"
else
  if out=$(cd examples/pantry && sh ../../bin/senro js check 2>&1); then
    note "ok: the pantry's senro js check"
  else
    bad "the pantry's senro js check"
    printf '%s\n' "$out"
  fi
  copy=$(mktemp -d)
  cp -R examples/pantry/. "$copy"
  printf '// edited\n' >> "$copy/vendor/javascript/ga.jspm.io/npm/chartist@2.2.1/dist/index.js"
  got=$(cd "$copy" && sh "$here/bin/senro" js check 2>&1; echo "status $?")
  rm -rf "$copy"
  if [ "${SPEC_WRITE:-}" = 1 ]; then
    printf '%s\n' "$got" > spec/javascript/edited.out
  fi
  if printf '%s\n' "$got" | diff spec/javascript/edited.out - >/dev/null; then
    note "ok: an edited vendored module is refused"
  else
    bad "an edited vendored module is refused"
    printf '%s\n' "$got" | diff spec/javascript/edited.out -
  fi
  # A stylesheet that imports a package nothing installed is refused, as
  # spec/javascript/unknown_sheet.out says.
  copy=$(mktemp -d)
  cp -R examples/pantry/. "$copy"
  printf '@import "nopackage/dist/x.css";\n' >> "$copy/stylesheets/application.css"
  got=$(cd "$copy" && sh "$here/bin/senro" js check 2>&1; echo "status $?")
  rm -rf "$copy"
  if [ "${SPEC_WRITE:-}" = 1 ]; then
    printf '%s\n' "$got" > spec/javascript/unknown_sheet.out
  fi
  if printf '%s\n' "$got" | diff spec/javascript/unknown_sheet.out - >/dev/null; then
    note "ok: a stylesheet of a package nothing installed is refused"
  else
    bad "a stylesheet of a package nothing installed is refused"
    printf '%s\n' "$got" | diff spec/javascript/unknown_sheet.out -
  fi
  # A font jspm.io does not serve is copied from node_modules, and a copy of
  # the pantry whose node_modules lacks the font package is refused as
  # spec/javascript/font_not_installed.out says.
  copy=$(mktemp -d)
  cp -R examples/pantry/. "$copy"
  rm -rf "$copy/node_modules/@fontsource-variable"
  got=$(cd "$copy" && sh "$here/bin/senro" js check 2>&1; echo "status $?")
  rm -rf "$copy"
  if [ "${SPEC_WRITE:-}" = 1 ]; then
    printf '%s\n' "$got" > spec/javascript/font_not_installed.out
  fi
  if printf '%s\n' "$got" | diff spec/javascript/font_not_installed.out - >/dev/null; then
    note "ok: a font jspm.io lacks and npm did not install is refused"
  else
    bad "a font jspm.io lacks and npm did not install is refused"
    printf '%s\n' "$got" | diff spec/javascript/font_not_installed.out -
  fi
fi
for d in spec/javascript/*/; do
  name=$(basename "$d")
  want="spec/javascript/$name.out"
  got=$(cd "$d" && sh "$here/bin/senro" js check 2>&1; echo "status $?")
  if [ "${SPEC_WRITE:-}" = 1 ]; then
    printf '%s\n' "$got" > "$want"
  fi
  if printf '%s\n' "$got" | diff "$want" - >/dev/null; then
    note "ok: senro js refuses $name"
  else
    bad "senro js refuses $name"
    printf '%s\n' "$got" | diff "$want" -
  fi
done

note "== each app under spec/errors is refused as its golden says"
for d in spec/errors/*/; do
  name=$(basename "$d")
  want="spec/errors/$name.stderr"
  got=$(cd "$d" && "$KANSO" check . 2>&1)
  status=$?
  if [ "${SPEC_WRITE:-}" = 1 ]; then
    printf '%s\n' "$got" > "$want"
  fi
  if [ "$status" -eq 0 ]; then
    bad "$name compiled; it should be refused"
  elif printf '%s\n' "$got" | diff "$want" - >/dev/null; then
    note "ok: $name"
  else
    bad "$name"
    printf '%s\n' "$got" | diff "$want" -
  fi
done

cd "$here"
# wire/wire.kso and a second writing of its format in JavaScript
# (spec/wire/reference.mjs) each read what the other wrote for twenty
# thousand random values: every length a string's count turns over at, code
# points from each length utf-8 has, integers at the ends of 64 bits, floats,
# and lists and maps of those. spec/wire/fuzz.mjs runs longer when asked.
note "== wire agrees with its reference"
if command -v node > /dev/null 2>&1; then
  if node spec/wire/fuzz.mjs "$KANSO" 20000 > /dev/null 2>&1; then
    note "ok: wire reads what its reference writes, and is read by it"
  else
    bad "wire and its reference disagree"
    node spec/wire/fuzz.mjs "$KANSO" 20000 2>&1 | grep -v '^ *[0-9]' | head -6
  fi
else
  note "SKIPPED: wire against its reference (no node)"
fi

# The benchmark's rows are counted in wasm, so it wants the runtime for wasm32
# and kanso's count_module, and is skipped without them.
note "== the benchmark page costs what its golden pins"
if [ -z "$wasm" ]; then
  no_wasm "bench/pages"
elif [ -z "${KANSO_COUNT:-}" ]; then
  note "SKIPPED: bench/pages (no KANSO_COUNT)"
elif [ "${SPEC_WRITE:-}" = 1 ]; then
  KANSO="$KANSO" sh bench/pages.sh --write || bad "bench/pages"
elif KANSO="$KANSO" sh bench/pages.sh; then
  note "ok: bench/pages"
else
  bad "bench/pages"
fi

note "== module property tests pass"
for d in cbor clock passkeys wire; do
  if out=$("$KANSO" test "$d" 2>&1); then
    note "ok: $d tests"
  else
    bad "$d tests"
    echo "$out"
  fi
done

if [ "$fail" -ne 0 ]; then
  echo "senro specs: failures above"
  exit 1
fi
echo "senro specs: all pass"
