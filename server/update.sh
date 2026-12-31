#!/usr/bin/env bash
#
# Updates the server: gets the new code, builds it, backs up the database and
# switches over. The old server keeps running until the new one is built, and
# if a step before the switch fails, nothing changes for the players.
#
#   ./update.sh
#
# Backups go in the folder "backups". They have the keys of the builds, so keep
# them private. The newest 10 stay. Both can be changed:
#
#   BACKUPS=~/flappy-backups KEEP=30 ./update.sh

set -euo pipefail

# Remembers, only in this clone, which commit the server runs.
RUNNING=refs/flappy-server/running

say() { printf '\n==> %s\n' "$*"; }
fail() { printf '\nError: %s\n' "$*" >&2; exit 1; }

# Runs in the container. The database goes to standard output, everything else
# to standard error. 3 means that there is no database yet.
# shellcheck disable=SC2016
BACK_UP='
    [ -f "$FLAPPY_DB" ] || exit 3
    copy="/data/.backup-$$.db"
    rm -f "$copy"
    trap "rm -f $copy" EXIT
    flappy-server backup "$copy" > /dev/null && cat "$copy"
'

back_up() {
    local file=$1 status=0

    if [ -n "$(compose ps --quiet --status running server)" ]; then
        compose exec -T server sh -c "$BACK_UP" > "$file.part" < /dev/null || status=$?
    else
        compose run --rm --no-deps -T server sh -c "$BACK_UP" > "$file.part" < /dev/null || status=$?
    fi

    if [ "$status" = 3 ]; then
        rm -f "$file.part"
        return 3
    fi

    if [ "$status" != 0 ] || [ "$(head -c 15 "$file.part" | tr -d '\0')" != "SQLite format 3" ]; then
        rm -f "$file.part"
        fail "The backup didn't work, so the server wasn't updated. The old one is still there."
    fi

    mv "$file.part" "$file"
}

# Only files that this script made.
remove_old_backups() {
    local files=("$BACKUPS"/flappy-[0-9]*.db)
    local count=$((${#files[@]} - KEEP)) index

    # The names have the time, so the oldest come first.
    for ((index = 0; index < count; index++)); do
        rm -f -- "${files[index]}"
    done
}

how_to_go_back() {
    cat >&2 <<EOF

The new server didn't start properly. Its last messages are above.

To go back to the version and database from before the update:

  cd $PWD
  git checkout $1
  $DOCKER compose build
  $DOCKER compose stop server
EOF

    if [ -n "$2" ]; then
        cat >&2 <<EOF
  $DOCKER compose run --rm --no-deps -T server sh -c \\
      'rm -f /data/flappy.db-wal /data/flappy.db-shm && cat > /data/flappy.db' < "$2"
EOF
    fi

    cat >&2 <<EOF
  $DOCKER compose up -d

Before the next update, run: git switch $3
EOF
}

main() {
    case "${1:-}" in
        "") ;;
        *) sed -n '3,/^$/s/^# \{0,1\}//p' "$0"; exit 0 ;;
    esac

    cd "$(dirname "$0")"

    BACKUPS=${BACKUPS:-$PWD/backups}
    KEEP=${KEEP:-10}
    [[ $KEEP =~ ^[1-9][0-9]*$ ]] || fail "KEEP has to be a number from 1 up."

    command -v git > /dev/null || fail "Git isn't installed."
    command -v docker > /dev/null || fail "Docker isn't installed."
    DOCKER=docker

    if ! docker info > /dev/null 2>&1; then
        DOCKER="sudo docker"
        $DOCKER info > /dev/null || fail "Docker isn't running, or you aren't allowed to use it."
    fi

    compose() { $DOCKER compose "$@"; }
    compose version > /dev/null 2>&1 || fail "Docker Compose isn't installed."

    local branch before after
    branch=$(git symbolic-ref --quiet --short HEAD) ||
        fail "This folder isn't on a branch of the repository. Run: git switch main"
    # The last one that started, even if the code was already pulled since.
    before=$(git rev-parse --verify --quiet "$RUNNING^{commit}" || git rev-parse HEAD)

    say "Getting the new code"
    git pull --ff-only || fail "Git couldn't update the code. Nothing was changed on the server."
    after=$(git rev-parse HEAD)

    if [ "$before" != "$after" ]; then
        echo
        echo "Changes to the server:"
        git --no-pager log --oneline "$before..$after" -- .
    fi

    local container old_image=""
    container=$(compose ps --all --quiet server)
    [ -z "$container" ] || old_image=$($DOCKER inspect --format '{{.Image}}' "$container")

    # Also when there is no new code: an update may have stopped halfway, and
    # the system in the image gets its own updates.
    say "Building the server and running its tests. This can take a few minutes"
    compose build --pull || fail "The build didn't work. The old server is still there."

    say "Backing up the database"
    umask 077
    mkdir -p "$BACKUPS"
    local backup status=0
    backup="$BACKUPS/flappy-$(date +%Y%m%d-%H%M%S).db"
    back_up "$backup" || status=$?

    if [ "$status" = 0 ]; then
        echo "Saved $backup"
    elif [ "$status" = 3 ]; then
        backup=""
        echo "There is no database yet."
    else
        exit "$status"
    fi

    say "Starting the new server"

    if ! compose up -d --wait --wait-timeout 120; then
        compose logs --tail 30 server >&2 || true
        how_to_go_back "$before" "$backup" "$branch"
        exit 1
    fi

    git update-ref "$RUNNING" "$after"
    [ -z "$backup" ] || remove_old_backups

    # Only the one that was replaced. Others may belong to something else.
    local new_image
    new_image=$($DOCKER inspect --format '{{.Image}}' "$(compose ps --quiet server)")

    if [ -n "$old_image" ] && [ "$old_image" != "$new_image" ]; then
        $DOCKER image rm "$old_image" > /dev/null 2>&1 || true
    fi

    say "Done"
    compose ps
    echo
    echo "Running $(git log -1 --format='%h %s')"
}

# All of it is read before it runs, because the update can change this file.
main "$@"; exit
