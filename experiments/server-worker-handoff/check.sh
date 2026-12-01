#!/usr/bin/env bash
set -euo pipefail
here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
target=${HANDOFF_TARGET_DIR:-"$here/build"}
mkdir -p "$target"
target=$(cd -- "$target" && pwd)

build_workers() {
    for version in v1 v2; do
        HANDOFF_WORKER_VERSION="$version" CARGO_TARGET_DIR="$target/$version" \
            cargo build --offline --locked --manifest-path "$here/worker/Cargo.toml"
    done
}

TIMEFORMAT='Rust build (v1 + v2): %3R s'
time build_workers

export HANDOFF_V1="$target/v1/debug/handoff-worker"
export HANDOFF_V2="$target/v2/debug/handoff-worker"
TIMEFORMAT='Elixir/Rust loopback tests: %3R s'
time elixir -r "$here/handoff.ex" "$here/handoff_test.exs"
