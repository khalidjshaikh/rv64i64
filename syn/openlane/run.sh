#!/bin/sh
# Generate a Sky130 GDSII for the CPU core with OpenLane 2.
#
# Usage: syn/openlane/run.sh
# Env:   OPENLANE_IMAGE, PDK_ROOT, PDK, RUN_TAG, CLOCK_PERIOD
#
# Views are copied to build/gds/<RUN_TAG>/ (gds/core.gds); the full OpenLane
# run directory is syn/openlane/runs/<RUN_TAG>/.
set -eu

here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../.." && pwd)

image=${OPENLANE_IMAGE:-ghcr.io/efabless/openlane2:2.0.4-aarch64}
pdk_root=${PDK_ROOT:-$HOME/.volare}
pdk=${PDK:-sky130A}
tag=${RUN_TAG:-core}
period=${CLOCK_PERIOD:-20}

mkdir -p "$pdk_root" "$root/build/openlane" "$root/build/gds/$tag"

run() {
    docker run --rm \
        -v "$root:/work" \
        -v "$pdk_root:/root/.volare" \
        -w /work/build/openlane \
        "$image" "$@"
}

echo "== running OpenLane (tag: $tag, clock: ${period}ns) =="
# OpenLane fetches the pinned open_pdks revision through Volare on first run.
run openlane --pdk-root /root/.volare --pdk "$pdk" --run-tag "$tag" \
    -c "CLOCK_PERIOD=$period" \
    --save-views-to "/work/build/gds/$tag" \
    /work/syn/openlane/core.json
