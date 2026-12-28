#!/bin/sh
# Readies a fresh Ubuntu machine for senro's specs: rustup if there is none,
# clang and lld for wasm32, and the kanso that .kanso-version names.
set -e
cd "$(dirname "$0")/.."
command -v sudo >/dev/null || { apt-get update -qq && apt-get install -y -qq sudo; }
sh .github/apt_ready.sh
sudo apt-get update -qq
sudo apt-get install -y -qq --no-install-recommends \
  curl ca-certificates git build-essential clang-19 lld-19 wasi-libc
sudo ln -sf /usr/bin/clang-19 /usr/local/bin/clang
sudo ln -sf /usr/bin/wasm-ld-19 /usr/local/bin/wasm-ld
if ! command -v rustup >/dev/null && [ ! -x "$HOME/.cargo/bin/rustup" ]; then
  curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- -y --profile minimal
fi
PATH="$HOME/.cargo/bin:$PATH"
export PATH
pinned="$HOME/kanso-pinned"
[ -d "$pinned" ] || git clone -q https://github.com/kanso-lang/kanso "$pinned"
version=$(cat .kanso-version)
cd "$pinned"
git fetch -q origin
git checkout -q "$version"
cargo build --release
