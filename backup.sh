#!/bin/bash

# todo: 
# - check if backup is inside server dir
# - counter for backups

#
# config parsing
#
IFS="="
while read -r name value; do
    declare $name=${value//\"/}
done < config

# normalization paths
DOCKER_COMPOSE_DIR="${DOCKER_COMPOSE_DIR%/}"
DATA_DIR="${DATA_DIR%/}"
BACKUP_DIR="${BACKUP_DIR%/}"

BACKUP_FILE="${BACKUP_DIR}/backup_$(date +%Y-%m-%d_%H-%M).tar.gz"

# check if backup with this filename already exists
if [ -f "$BACKUP_FILE" ]; then 
    echo "ERROR: backup was made less than minute ago"
     #exit 1
fi

compose() {
    docker compose \
        --project-directory "$DOCKER_COMPOSE_DIR" \
        -f "$DOCKER_COMPOSE_FILE" \
        "$@"
    echo "passing through error checking"
}

echo "starting backup to $BACKUP_FILE"

#
# backup directory preparing
#
if [ ! -d "$BACKUP_DIR" ]; then 
    echo "creating backup directory $BACKUP_DIR/"
fi

mkdir -p "$BACKUP_DIR"

if [ $? -ne 0 ]; then
    echo "ERROR: cannot create backup directory!"
    exit 1
fi


echo "backup directory is ready."

#
# server directory preparing
# 
if [ ! -d "$DATA_DIR" ]; then
    echo "ERROR: server directory not exists!"
    exit 1
fi

if [ -z '$(ls -a $DATA_DIR)' ]; then
    echo "ERROR: server directory is empty!"
    exit 1
fi

echo "server directory is ready."

#
# stopping server
#
echo "stopping server..."
if ! compose down; then
    echo "ERROR: while stopping server!"
    exit 1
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
        echo "ERROR: while archiving and restarting server!"
        exit 1
    fi

    echo "ERROR: server is active but backup not created!"
    exit 1
fi

#
# restarting server
#
echo "starting server..."
if ! compose up -d; then
    echo "ERROR: backup created, but error while restarting server, exiting..."
    exit 1
fi

#
# check if current backup count > $BACKUP_COUNT
#
shopt -s nullglob

backup_files=( "$BACKUP_DIR"/backup_[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]_[0-9][0-9]-[0-9][0-9].tar.gz )
current_backup_count=${#backup_files[@]}

if (( current_backup_count > BACKUP_COUNT )); then 
    for (( i = 0; i < current_backup_count - BACKUP_COUNT; i++ )); do
        echo "removing ${backup_files[$i]} because current backup count ($current_backup_count) greater than $BACKUP_COUNT (BACKUP_COUNT variable in config)"
        rm "${backup_files[$i]}"
    done 
fi

echo "backup successfully created!"
