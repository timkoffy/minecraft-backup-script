#!/bin/bash

# todo: 
# - check if backup is inside server dir
# - validate non-negative BACKUP_COUNT
# - -1 count for infinity
# - fix compose stderr piping

#
# config parsing
#
IFS="="
while read -r name value; do
    declare $name=${value//\"/}
done < ${0%/*}/config

# normalization paths
DOCKER_COMPOSE_DIR="${DOCKER_COMPOSE_DIR%/}"
DATA_DIR="${DATA_DIR%/}"
BACKUP_DIR="${BACKUP_DIR%/}"

BACKUP_FILE="${BACKUP_DIR}/backup_$(date +%Y-%m-%d_%H-%M).tar.gz"

die()  { printf 'error: %s\n' "$*" >&2; exit 1; }

compose() {
    docker compose \
        --project-directory "$DOCKER_COMPOSE_DIR" \
        -f "$DOCKER_COMPOSE_FILE" \
        "$@"
    #echo "passing through error checking"
}

# check if backup with this filename already exists
if [ -f "$BACKUP_FILE" ]; then 
    die "backup was made less than minute ago"
fi

echo "starting backup to $BACKUP_FILE"

#
# backup directory preparing
#
if [ ! -d "$BACKUP_DIR" ]; then 
    echo "creating backup directory $BACKUP_DIR/"
fi

mkdir -p "$BACKUP_DIR"

if [ $? -ne 0 ]; then
    die "cannot create backup directory"
fi

echo "backup directory is ready"

#
# server directory preparing
# 
if [ ! -d "$DATA_DIR" ]; then
    die "server directory not exists"
fi

if [ -z '$(ls -a $DATA_DIR)' ]; then
    die "server directory is empty"
fi

echo "server directory is ready"

#
# stopping server
#
echo "stopping server..."
if ! compose down; then
    die "while stopping server"
fi

#
# archiving server state
#
echo "archiving..."
tar -cf "$BACKUP_FILE" \
    -C "$(dirname "$DATA_DIR")" \
    "$(basename "$DATA_DIR")"

if [ $? -ne 0 ]; then 
    echo "starting server..."

    if ! compose up -d; then
        die "while archiving and restarting server"
    fi

    die "server is active but backup not created"
fi

#
# restarting server
#
echo "starting server..."
if ! compose up -d; then
    die "backup created, but error while restarting server"
fi

#
# check if current backup count > $BACKUP_COUNT
#
shopt -s nullglob

backup_files=( "$BACKUP_DIR"/backup_[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]_[0-9][0-9]-[0-9][0-9].tar.gz )
current_backup_count=${#backup_files[@]}

if (( current_backup_count > BACKUP_COUNT)); then
    echo "pruning $((current_backup_count - BACKUP_COUNT)) old backup(s), limit $BACKUP_COUNT"
    for (( i = 0; i < current_backup_count - BACKUP_COUNT; i++ )); do
        echo "  ${backup_files[$i]}"
        rm -- "${backup_files[$i]}"
    done
fi

echo "backup successfully created!"
