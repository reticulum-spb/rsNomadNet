#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RNS_CONFIG="${1:-${HOME}/.rsReticulum}"
MODE="${2:-all}"
PYTHON="${PYTHON:-${ROOT}/.venv/bin/python}"
ARTIFACTS="$(mktemp -d /tmp/rsnomadnet-live.XXXXXX)"
HUB_PID=""
NOMAD_PID=""
LXMD_PID=""
SENDER_PID=""

stop_process() {
    local pid="${1:-}"
    if [[ -n "${pid}" ]] && kill -0 "${pid}" 2>/dev/null; then
        kill -INT "${pid}" 2>/dev/null || true
        for _ in $(seq 1 50); do
            kill -0 "${pid}" 2>/dev/null || break
            sleep 0.1
        done
        if kill -0 "${pid}" 2>/dev/null; then
            kill -KILL "${pid}" 2>/dev/null || true
        fi
        wait "${pid}" 2>/dev/null || true
    fi
}

cleanup() {
    stop_process "${SENDER_PID}"
    stop_process "${LXMD_PID}"
    stop_process "${NOMAD_PID}"
    stop_process "${HUB_PID}"
}
trap cleanup EXIT

if [[ ! -x "${PYTHON}" ]]; then
    echo "Missing ${PYTHON}; create it with:" >&2
    echo "  python3.11 -m venv .venv" >&2
    echo "  .venv/bin/pip install -e ../Reticulum -e ../LXMF -e ../NomadNet" >&2
    exit 2
fi
"${PYTHON}" -c 'import RNS, LXMF'
if [[ "${MODE}" != "lxmf" ]]; then
    "${PYTHON}" -c 'import nomadnet'
fi
command -v curl >/dev/null
propagation_count() {
    curl -fsS http://127.0.0.1:${PORT}/api/v1/directory |
        "${PYTHON}" -c 'import json, sys; print(sum(row["kind"] == "propagation" for row in json.load(sys.stdin)))'
}
test -d "${RNS_CONFIG}"

if [[ "${MODE}" == "preflight" ]]; then
    echo "Live interop preflight passed"
    exit 0
fi

cargo build --manifest-path "${ROOT}/Cargo.toml"
cargo build --manifest-path "${ROOT}/../rsRRCD/Cargo.toml" --bin rrcd-rs
# Dependency workspaces do not inherit our dev profile for stamp generation.
cargo build --manifest-path "${ROOT}/../rsLXMF/Cargo.toml" --bin lxmd-rs \
    --config 'profile.dev.package.rns-crypto.opt-level=3' \
    --config 'profile.dev.package.sha2.opt-level=3' \
    --config 'profile.dev.package.curve25519-dalek.opt-level=3'

if [[ "${MODE}" == "all" || "${MODE}" == "rrc" ]]; then
    RSRRCD_HOME="${ARTIFACTS}/rrcd" \
        "${ROOT}/../rsRRCD/target/debug/rrcd-rs" --rns-config "${RNS_CONFIG}" >"${ARTIFACTS}/rrcd-init.log" 2>&1 || true
    RSRRCD_HOME="${ARTIFACTS}/rrcd" \
        "${ROOT}/../rsRRCD/target/debug/rrcd-rs" --rns-config "${RNS_CONFIG}" >"${ARTIFACTS}/rrcd.log" 2>&1 &
    HUB_PID=$!
    for _ in $(seq 1 1900); do
        HUB_DEST="$(sed -n 's/.*destination <\([0-9a-f]*\)>.*/\1/p' "${ARTIFACTS}/rrcd.log" | head -n1)"
        [[ -n "${HUB_DEST}" ]] && break
        sleep 0.1
    done
    test -n "${HUB_DEST:-}"
    "${PYTHON}" "${ROOT}/tests/python_rrc_smoke.py" \
        "${HUB_DEST}" "${RNS_CONFIG}" "${ARTIFACTS}/python-rrc" "interop"
    stop_process "${HUB_PID}"
    HUB_PID=""
fi

if [[ "${MODE}" == "all" || "${MODE}" == "lxmf" ]]; then
    PORT="$("${PYTHON}" -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])')"
    "${ROOT}/target/debug/nomadnet-rs" \
        --listen 127.0.0.1:${PORT} \
        --state-dir "${ARTIFACTS}/nomad" \
        --rns-config "${RNS_CONFIG}" >"${ARTIFACTS}/nomad.log" 2>&1 &
    NOMAD_PID=$!
    for _ in $(seq 1 1900); do
        if ! kill -0 "${NOMAD_PID}" 2>/dev/null; then
            cat "${ARTIFACTS}/nomad.log" >&2
            exit 1
        fi
        STATE="$(curl -fsS http://127.0.0.1:${PORT}/api/v1/state 2>/dev/null || true)"
        NOMAD_DEST="$(printf '%s' "${STATE}" | sed -n 's/.*"destination_hash":"\([0-9a-f]*\)".*/\1/p')"
        [[ -n "${NOMAD_DEST}" ]] && break
        sleep 0.1
    done
    test -n "${NOMAD_DEST:-}"

    RUST_MARKER="lxmd-rs-interop-$(date +%s)"
    "${ROOT}/../rsLXMF/target/debug/lxmd-rs" \
        --config "${ARTIFACTS}/lxmd-client" \
        --rnsconfig "${RNS_CONFIG}" \
        --send "${NOMAD_DEST}" "${RUST_MARKER}" \
        --send-method opportunistic >"${ARTIFACTS}/sender.log" 2>&1 &
    SENDER_PID=$!
    # The fresh lxmd client needs a delivery announce after it has subscribed.
    for _ in $(seq 1 600); do
        grep -q "sending message" "${ARTIFACTS}/sender.log" && break
        kill -0 "${SENDER_PID}" 2>/dev/null || break
        sleep 0.1
    done
    kill -0 "${NOMAD_PID}"
    curl -fsS -X PUT http://127.0.0.1:${PORT}/api/v1/identity \
        -H 'content-type: application/json' \
        -d '{"name":"rsNomadNet interop","announce_now":true}' >/dev/null
    if ! wait "${SENDER_PID}"; then
        cat "${ARTIFACTS}/sender.log" >&2
        exit 1
    fi
    SENDER_PID=""
    PYTHON_MARKER="python-lxmf-interop-$(date +%s)"
    NOMADNET_TEST_PORT="${PORT}" \
        "${PYTHON}" "${ROOT}/tests/python_lxmf_send.py" \
            "${NOMAD_DEST}" "${RNS_CONFIG}" "${ARTIFACTS}/python-lxmf" "${PYTHON_MARKER}"

    for marker in "${RUST_MARKER}" "${PYTHON_MARKER}"; do
        for _ in $(seq 1 600); do
            curl -fsS http://127.0.0.1:${PORT}/api/v1/conversations |
                grep -q "${marker}" && break
            sleep 0.1
        done
        curl -fsS http://127.0.0.1:${PORT}/api/v1/conversations |
            grep -q "${marker}"
    done

    BEFORE_PROPAGATION_COUNT="$(propagation_count)"
    mkdir -p "${ARTIFACTS}/lxmd-node"
    install -m 600 "${ROOT}/tests/lxmd_interop_config.yaml" \
        "${ARTIFACTS}/lxmd-node/config.yaml"
    "${ROOT}/../rsLXMF/target/debug/lxmd-rs" \
        --config "${ARTIFACTS}/lxmd-node" \
        --rnsconfig "${RNS_CONFIG}" \
        --propagation-node --service -v >"${ARTIFACTS}/lxmd.log" 2>&1 &
    LXMD_PID=$!
    for _ in $(seq 1 600); do
        grep -q "Startup propagation announce sent" "${ARTIFACTS}/lxmd.log" &&
            AFTER_PROPAGATION_COUNT="$(propagation_count)" &&
            ((AFTER_PROPAGATION_COUNT > BEFORE_PROPAGATION_COUNT)) &&
            break
        sleep 0.1
    done
    test "${AFTER_PROPAGATION_COUNT:-0}" -gt "${BEFORE_PROPAGATION_COUNT}"

    if [[ -n "${PYTHON_NOMADNET_DESTINATION:-}" ]]; then
        curl -fsS -X POST http://127.0.0.1:${PORT}/api/v1/browser/fetch \
            -H 'content-type: application/json' \
            -d "{\"url\":\"${PYTHON_NOMADNET_DESTINATION}:/page/index.mu\"}" |
            grep -q '"blocks"'
    elif [[ "${REQUIRE_PYTHON_NOMADNET:-0}" == "1" ]]; then
        echo "PYTHON_NOMADNET_DESTINATION is required" >&2
        exit 2
    fi
fi

echo "Live interoperability passed; artifacts: ${ARTIFACTS}"
