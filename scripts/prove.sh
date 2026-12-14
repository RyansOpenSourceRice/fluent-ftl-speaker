#!/usr/bin/env bash
# Bounded SPARK proof runner (proof-safety rules):
#   - hard address-space cap so a formula blow-up dies with ENOMEM
#     instead of taking the machine down;
#   - explicit --steps / --timeout so a check beyond budget reports
#     unproved instead of hanging;
#   - timestamped log plus peak-RSS sampling under obj/ (gitignored);
#   - Why3 sessions are resumable: interrupting and re-running resumes
#     from the last proved check.
#
# Usage: scripts/prove.sh [prove|clean|flow]
#   prove  default Silver run (level 2, checks as errors)
#   clean  drop the Why3 session first (full re-proof)
#   flow   flow analysis only
#
# Environment overrides: STEPS, TIMEOUT, MEM_KB, LEVEL.
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
cd "$ROOT"

MODE=${1:-prove}
STEPS=${STEPS:-100000}
TIMEOUT=${TIMEOUT:-120}
MEM_KB=${MEM_KB:-6291456}   # ~6 GiB address-space cap
LEVEL=${LEVEL:-2}

LOG_DIR="$ROOT/obj/prove/logs"
mkdir -p "$LOG_DIR"
LOG="$LOG_DIR/prove-$(date +%Y%m%d-%H%M%S)-$MODE.log"

case "$MODE" in
   prove)
      ARGS=(--mode=silver --level="$LEVEL" --checks-as-errors=on
            --warnings=continue --timeout="$TIMEOUT" --steps="$STEPS")
      ;;
   clean)
      #  gnatprove's own --clean removes the intermediates and exits, so
      #  the session has to be dropped here before a full re-proof.
      rm -rf "$ROOT/obj/prove/gnatprove"
      ARGS=(--mode=silver --level="$LEVEL" --checks-as-errors=on
            --warnings=continue --timeout="$TIMEOUT" --steps="$STEPS")
      ;;
   flow)
      ARGS=(--mode=flow)
      ;;
   *)
      echo "usage: $0 [prove|clean|flow]" >&2
      exit 2
      ;;
esac

echo "prove.sh: mode=$MODE steps=$STEPS timeout=${TIMEOUT}s cap=${MEM_KB}KiB" \
   | tee "$LOG"

# Run under the address-space cap. `alr exec` supplies the pinned
# toolchain environment; the cap must apply to the prover children, so
# it is set in this subshell before exec.
(
   ulimit -v "$MEM_KB"
   exec alr exec -- gnatprove -P prove_fluent.gpr "${ARGS[@]}"
) >>"$LOG" 2>&1 &
PID=$!

# Sum RSS over the whole prover process tree (gnatprove spawns
# gnat2why/gnatwhy3 and the provers), not just the wrapper.
tree_rss() {
   local pid=$1 total=0 child rss
   rss=$(ps -o rss= -p "$pid" 2>/dev/null | tr -d ' ' || true)
   total=${rss:-0}
   for child in $(pgrep -P "$pid" 2>/dev/null); do
      total=$((total + $(tree_rss "$child")))
   done
   echo "$total"
}

peak=0
while kill -0 "$PID" 2>/dev/null; do
   rss=$(tree_rss "$PID")
   if [ "${rss:-0}" -gt "$peak" ]; then
      peak=$rss
   fi
   sleep 5
done
wait "$PID"
status=$?
echo "prove.sh: peak prover-tree RSS ${peak} KiB; log $LOG" | tee -a "$LOG"
exit "$status"
