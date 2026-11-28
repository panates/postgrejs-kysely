#!/usr/bin/env bash
#
# Runs Kysely's own dialect test suite against this dialect.
#
# Kysely's suite has a postgres variant that normally runs on its built-in
# `pg` dialect. This checks out Kysely at a known version, points that
# variant at kysely-postgrejs instead (scripts/kysely-suite.patch), and
# runs the whole thing - every test Kysely holds its own dialect to.
#
# Everything lands in $WORK_DIR; nothing outside this repository is
# modified. The database is Kysely's own docker-compose service, on port
# 5434, so a local PostgreSQL is left alone. It is left running at the
# end - stop it with:
#
#   docker compose -f "$WORK_DIR/kysely/docker-compose.yml" down
#
# Usage: scripts/run-kysely-suite.sh
#   KYSELY_VERSION     git tag to test against  (default: v0.29.6)
#   WORK_DIR           where the checkout lives (default: $TMPDIR/kysely-postgrejs-suite)
#   EXPECTED_FAILURES  when set, succeed only if exactly this many tests
#                      fail - the failures Kysely's suite has against this
#                      dialect are known and listed in the README, so what
#                      matters in CI is whether that number moved
set -euo pipefail

KYSELY_VERSION="${KYSELY_VERSION:-v0.29.6}"
REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORK_DIR="${WORK_DIR:-${TMPDIR:-/tmp}/kysely-postgrejs-suite}"
KYSELY_DIR="$WORK_DIR/kysely"

say() { printf '\n\033[1m==> %s\033[0m\n' "$1"; }

say "Kysely $KYSELY_VERSION in $KYSELY_DIR"
mkdir -p "$WORK_DIR"
if [ ! -d "$KYSELY_DIR/.git" ]; then
  git clone --filter=blob:none https://github.com/kysely-org/kysely.git "$KYSELY_DIR"
fi
git -C "$KYSELY_DIR" fetch --tags --quiet
# Drop a patch left by an earlier run before moving the checkout.
git -C "$KYSELY_DIR" checkout --quiet -- test/node/src
git -C "$KYSELY_DIR" checkout --quiet "$KYSELY_VERSION"

# The pnpm Kysely pins in `packageManager`, run through npx rather than
# corepack, which dies on Node 24 (ERR_VM_DYNAMIC_IMPORT_CALLBACK_MISSING).
# Read from the checkout because the pin moves between tags: an older pnpm
# that switches itself over to it cannot start pnpm 12, whose bin is a
# shebang-less shim (ENOEXEC).
PNPM_VERSION="$(node -p "require('$KYSELY_DIR/package.json').packageManager.replace(/^pnpm@/, '').replace(/\+.*/, '')")"
PNPM=(npx --yes "pnpm@$PNPM_VERSION")

say "Starting Kysely's own PostgreSQL (port 5434)"
COMPOSE=(docker compose -f "$KYSELY_DIR/docker-compose.yml")
"${COMPOSE[@]}" up -d postgres
# A container left over from a run that could not bind the port keeps
# running with no published port at all, and then nothing on the host can
# reach it - recreate it rather than let the suite wait five minutes.
if ! "${COMPOSE[@]}" port postgres 5432 >/dev/null 2>&1; then
  "${COMPOSE[@]}" up -d --force-recreate postgres
fi
PG_HOST_PORT="$("${COMPOSE[@]}" port postgres 5432 | sed 's/.*://')"
: "${PG_HOST_PORT:?the postgres container published no host port}"
ready=
for _ in $(seq 1 60); do
  if nc -z 127.0.0.1 "$PG_HOST_PORT" >/dev/null 2>&1; then
    ready=1
    break
  fi
  sleep 1
done
: "${ready:?postgres did not start listening on 127.0.0.1:$PG_HOST_PORT}"

say "Building Kysely"
(cd "$KYSELY_DIR" && "${PNPM[@]}" install --ignore-scripts && "${PNPM[@]}" build)

say "Pointing the postgres variant at this dialect"
git -C "$KYSELY_DIR" apply "$REPO_DIR/scripts/kysely-suite.patch"
# Tests that expect the postgres variant's errors to be `pg`'s DatabaseError
# import it under this one name, and which files do moves between tags
# (controlled-transaction.test.ts gained it in v0.29.9) - so the alias is
# rewritten wherever it appears rather than patched file by file. The error
# the dialect throws is PostgreJS's DatabaseError, with the same `code`.
perl -pi -e "s/import \{ DatabaseError as PostgresError \} from 'pg'/import { DatabaseError as PostgresError } from 'postgrejs' \/\/ PATCHED/" \
  "$KYSELY_DIR"/test/node/src/*.ts

say "Building this dialect"
(cd "$REPO_DIR" && npx rman build)

# The dialect is installed as a real directory rather than a link: Node
# resolves a linked package's own imports from the link's target, and
# `kysely` has to come out as the build the suite itself runs on - two
# copies of it would mean the suite testing one and the dialect using
# another.
DEST="$KYSELY_DIR/node_modules/kysely-postgrejs"
rm -rf "$DEST"
mkdir -p "$DEST/node_modules"
cp -R "$REPO_DIR/build/." "$DEST/"
ln -sfn "$KYSELY_DIR" "$DEST/node_modules/kysely"
ln -sfn "$REPO_DIR/node_modules/postgrejs" "$DEST/node_modules/postgrejs"
ln -sfn "$REPO_DIR/node_modules/postgrejs" "$KYSELY_DIR/node_modules/postgrejs"

say "Running the suite"
cd "$KYSELY_DIR"
DIALECTS=postgres "${PNPM[@]}" test:node:build

set +e
DIALECTS=postgres "${PNPM[@]}" test:node:run 2>&1 | tee "$WORK_DIR/suite.log"
status=${PIPESTATUS[0]}
set -e

if [ -z "${EXPECTED_FAILURES:-}" ]; then
  exit "$status"
fi

failing="$(sed -n 's/^ *\([0-9][0-9]*\) failing.*/\1/p' "$WORK_DIR/suite.log" | tail -1)"
failing="${failing:-0}"
say "$failing failing, $EXPECTED_FAILURES expected"
if [ "$failing" != "$EXPECTED_FAILURES" ]; then
  echo "The set of failures moved. Go through them and update both the" >&2
  echo "README table and EXPECTED_FAILURES, or fix what regressed." >&2
  exit 1
fi
