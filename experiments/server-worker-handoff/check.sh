#!/usr/bin/env bash
set -euo pipefail
if (( $# > 1 )) || [[ ${1:-} != "" && $1 != --with-go ]]; then
    echo "Usage: bash check.sh [--with-go]" >&2
    exit 2
fi
here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
target=${HANDOFF_TARGET_DIR:-"$here/build"}
mkdir -p "$target"
target=$(cd -- "$target" && pwd)

build_rust_workers() {
    for version in v1 v2; do
        HANDOFF_WORKER_VERSION="$version" CARGO_TARGET_DIR="$target/$version" \
            cargo build --offline --locked --manifest-path "$here/worker/Cargo.toml"
    done
}

run_suite() {
    local label=$1
    local old_worker=$2
    local new_worker=$3
    local TIMEFORMAT="$label loopback tests: %3R s"

    echo "Running $label"
    time HANDOFF_V1="$old_worker" HANDOFF_V2="$new_worker" \
        elixir -r "$here/handoff.ex" "$here/handoff_test.exs"
}

TIMEFORMAT='Rust build (v1 + v2): %3R s'
time build_rust_workers
rust_v1="$target/v1/debug/handoff-worker"
rust_v2="$target/v2/debug/handoff-worker"
run_suite 'Rust -> Rust' "$rust_v1" "$rust_v2"

if [[ ${1:-} == --with-go ]]; then
    build_go_workers() {
        for version in v1 v2; do
            GOTOOLCHAIN=local GOPROXY=off CGO_ENABLED=0 \
                go build -trimpath -ldflags="-X main.version=$version" \
                -o "$target/handoff-go-$version" "$here/go-worker/main.go"
        done
    }

    TIMEFORMAT='Go build (v1 + v2): %3R s'
    time build_go_workers
    run_suite 'Rust -> Go' "$rust_v1" "$target/handoff-go-v2"
    run_suite 'Go -> Rust' "$target/handoff-go-v1" "$rust_v2"
fi
