#!/bin/sh
# Build what an app's page loads to run its components:
#
#   KANSO=/path/to/kanso sh browser/build.sh <app>
#
# The app's browser.kso is built for the browser (`kanso build --wasm`) and
# lands at public/senro/app.wasm, beside the runtime it runs on, which the
# same build writes (kanso#2533). The page script fetches both from /senro/.
set -e
app=$1
KANSO=${KANSO:-kanso}
mkdir -p "$app/public/senro"
rm -f "$app/runtime.wasm"
(cd "$app" && "$KANSO" build browser.kso --wasm > /dev/null)
mv "$app/browser.wasm" "$app/public/senro/app.wasm"
rm -f "$app/browser.ll"
if [ ! -s "$app/runtime.wasm" ]; then
  echo "error: $KANSO wrote no runtime.wasm beside the module; it was built without a runtime for wasm32" >&2
  exit 1
fi
mv "$app/runtime.wasm" "$app/public/senro/runtime.wasm"
# A module that draws the app's pages is marked, and the server then answers
# a page a browser opens as its layout and the page's bytes, for the module
# to draw (kanso#2521).
if grep -q "browser/answer_pages" "$app/browser.kso"; then
  : > "$app/public/senro/pages"
else
  rm -f "$app/public/senro/pages"
fi
