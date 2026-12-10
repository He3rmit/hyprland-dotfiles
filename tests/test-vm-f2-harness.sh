#!/usr/bin/env bash
# ==============================================================================
# FOCUSED TESTS — tests/vm-f2-provision.sh
#   * --clean refuses dangerous / out-of-scope targets (/, HOME, repo root,
#     parent-of-repo, non-harness dirs) and only removes harness-owned scratch.
#   * --dry-run is truly read-only (creates nothing) and never claims completion.
#
# Uses an ISOLATED fake repo copy so the destructive-path cases can never touch
# the real repository even if a guard regressed.
# ==============================================================================
set -u

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SRC="$REPO_ROOT/tests/vm-f2-provision.sh"
BASH_BIN="$(command -v bash)"

fail() { echo "❌ $*" >&2; exit 1; }

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

# --- isolated fake repo (so dangerous-path tests only ever hit $TMP) ----------
FAKE="$TMP/repo"
mkdir -p "$FAKE/tests" "$FAKE/installer/modules"
cp "$SRC" "$FAKE/tests/vm-f2-provision.sh"
printf 'OPTIONAL_PACKAGES=(\n    "foo"\n)\n' > "$FAKE/installer/modules/00-dependencies.sh"
SCRIPT="$FAKE/tests/vm-f2-provision.sh"

FAKEHOME="$TMP/fakehome"; mkdir -p "$FAKEHOME"
run_clean() { env HOME="$FAKEHOME" "$BASH_BIN" "$SCRIPT" --work-dir "$1" --clean; }

echo "▶ Running vm-f2 harness safety tests..."

# 1. --clean must refuse dangerous / out-of-scope targets.
run_clean "/"          >/dev/null 2>&1 && fail "--clean must refuse /"
run_clean "$FAKEHOME"  >/dev/null 2>&1 && fail "--clean must refuse HOME"
run_clean "$FAKE"      >/dev/null 2>&1 && fail "--clean must refuse the repository root"
run_clean "$TMP"       >/dev/null 2>&1 && fail "--clean must refuse a parent of the repository"
mkdir -p "$TMP/notowned"
run_clean "$TMP/notowned" >/dev/null 2>&1 && fail "--clean must refuse a non-harness directory"

# 2. --clean removes harness-owned scratch: a marker-owned dir, and the
#    documented default <repo>/.vm-f2 (allowed even without a marker for legacy).
mkdir -p "$TMP/owned"; : > "$TMP/owned/.harness-owner"
run_clean "$TMP/owned" >/dev/null 2>&1 || fail "--clean should remove a marker-owned dir"
[ -e "$TMP/owned" ] && fail "--clean did not remove the marker-owned dir"

mkdir -p "$FAKE/.vm-f2"
run_clean "$FAKE/.vm-f2" >/dev/null 2>&1 || fail "--clean should remove the repo-root .vm-f2 dir"
[ -e "$FAKE/.vm-f2" ] && fail "--clean did not remove the repo-root .vm-f2 dir"

# 2b. --clean must REFUSE an external .vm-f2 that is neither marker-owned nor
#     the repo-root default (the previously-reported destructive gap).
mkdir -p "$TMP/victim/.vm-f2"; : > "$TMP/victim/.vm-f2/important.txt"
run_clean "$TMP/victim/.vm-f2" >/dev/null 2>&1 && fail "--clean must refuse an external unowned .vm-f2 dir"
[ -e "$TMP/victim/.vm-f2/important.txt" ] || fail "external unowned .vm-f2 was modified"

# 3. --dry-run is read-only and does not claim completion.
WD="$TMP/dry-work"; CD="$TMP/dry-cache"
out="$(env HOME="$FAKEHOME" XDG_CACHE_HOME="$CD" "$BASH_BIN" "$SCRIPT" --optional no --dry-run --work-dir "$WD" 2>&1)"
rc=$?
[ "$rc" -eq 0 ] || fail "dry-run exited $rc"
[ -e "$WD" ] && fail "dry-run created the work dir: $WD"
[ -e "$CD" ] && fail "dry-run created the cache dir: $CD"
case "$out" in *"DRY-RUN only"*) : ;; *) fail "dry-run did not print the dry-run notice" ;; esac
case "$out" in *"package-install check complete"*) fail "dry-run falsely printed completion wording" ;; esac

# 4. Derived optional tier is sourced from the installer (not a stale list).
grep -q 'OPTIONAL_PACKAGES' "$SCRIPT" || fail "harness no longer derives OPTIONAL_PACKAGES from source"

# 5. A normal run must NOT claim a pre-existing, non-empty, unowned work dir
#    (no marker written), and --clean then refuses it; unrelated data survives.
mkdir -p "$TMP/foreign"; printf 'keep me\n' > "$TMP/foreign/important.txt"
env HOME="$FAKEHOME" "$BASH_BIN" "$SCRIPT" --optional no --work-dir "$TMP/foreign" >/dev/null 2>&1 && fail "run must refuse a pre-existing non-empty unowned work dir"
[ -e "$TMP/foreign/.harness-owner" ] && fail "run wrongly stamped a marker on a foreign work dir"
run_clean "$TMP/foreign" >/dev/null 2>&1 && fail "--clean must refuse the foreign dir after a refused run"
[ -e "$TMP/foreign/important.txt" ] || fail "foreign important.txt was deleted"

echo "  🎉 All vm-f2 harness safety tests passed."
