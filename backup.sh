#!/bin/bash

# todo: 
# - confirmation on creating dirs
# - backup to alt server via scp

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

log() { 
    printf '%s | %s: %s\n' $(date +%Y/%m/%d\ %H:%M:%S) "$1" "$2" 
}

die() { 
    log "error" "$1" >&2
    exit 1 
}

die_alt() { 
    log "error_alt" "$1" >&2
    exit 1 
}

info() {
    log "info" "$1"
}

info_alt() {
    log "info_alt" "$1"
}

compose() {
    if [[ $DEV_MODE == true ]]; then 
        info '(dev mode) skipping compose command'
    else 
        docker compose \
            --project-directory "$DOCKER_COMPOSE_DIR" \
            -f "$DOCKER_COMPOSE_FILE" \
            "$@"
    fi
}

DEV_MODE=false
case ${1:-} in
    dev|--dev) info "dev mode enabled"; DEV_MODE=true ;;
esac

# validate BACKUP_COUNT
if ! [[ $BACKUP_COUNT =~ ^[0-9]+$ ]]; then
    die "BACKUP_COUNT must be a non-negative integer, got: '$BACKUP_COUNT'"
fi

# check if data and backup dir are the same
[ "$DATA_DIR" = "$BACKUP_DIR" ] && die "data and backup dir are the same: $DATA_DIR"

# check if backup folder is inside data folder and vice versa
case "$BACKUP_DIR/" in
    "$DATA_DIR"/*) die "backup dir is inside data dir: $BACKUP_DIR is under $DATA_DIR" ;;
esac

case "$DATA_DIR/" in
    "$BACKUP_DIR"/*) die "data dir is inside backup dir: $DATA_DIR is under $BACKUP_DIR" ;;
esac

# check if backup with this filename already exists
if [[ -f "$BACKUP_FILE" && $DEV_MODE == "false" ]]; then 
    die "backup was made less than minute ago"
fi

info "starting backup to $BACKUP_FILE"

#
# backup directory preparing
#
if [ ! -d "$BACKUP_DIR" ]; then 
    info "creating backup directory $BACKUP_DIR/"
fi

mkdir -p "$BACKUP_DIR"

if [ $? -ne 0 ]; then
    die "cannot create backup directory"
fi

info "backup directory is ready"

#
# server directory preparing
# 
if [ ! -d "$DATA_DIR" ]; then
    die "server directory not exists"
fi

if [ -z '$(ls -a $DATA_DIR)' ]; then
    die "server directory is empty"
fi

info "server directory is ready"

#
# stopping server
#
info "stopping server..."
if ! compose down; then
    die "while stopping server"
fi

#
# archiving server state
#
info "archiving..."
if [[ $DEV_MODE == true ]]; then
    echo "dummy backup file" > $BACKUP_FILE;
    info "(dev mode) created dummy backup file"
else 
    tar -cf "$BACKUP_FILE" \
        -C "$(dirname "$DATA_DIR")" \
        "$(basename "$DATA_DIR")"
fi

if [ $? -ne 0 ]; then 
    info "starting server..."

    if ! compose up -d; then
        die "while archiving and restarting server"
    fi

    die "server is active but backup not created"
fi

#
# restarting server
#
info "starting server..."
if ! compose up -d; then
    die "backup created, but error while restarting server"
fi

#
# check if current backup count > $BACKUP_COUNT
#
shopt -s nullglob

backup_files=( "$BACKUP_DIR"/backup_[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]_[0-9][0-9]-[0-9][0-9].tar.gz )
current_backup_count=${#backup_files[@]}

if (( BACKUP_COUNT == 0)); then
    info "nothing to prune: unbounded backup count"
elif (( current_backup_count > BACKUP_COUNT)); then
    info "pruning $((current_backup_count - BACKUP_COUNT)) old backup(s), limit $BACKUP_COUNT"
    for (( i = 0; i < current_backup_count - BACKUP_COUNT; i++ )); do
        info "  ${backup_files[$i]}"
        rm -- "${backup_files[$i]}"
    done
else 
    info "nothing to prune"
fi

if [[ $DO_ALT_BACKUP == false ]]; then 
    info "backup successfully created!"
    exit 0;
fi

#
# backup to alternative vps if in config
#
info_alt "STARTED BACKUP TO ALT SERVER"
ssh_args=( -i "$SSH_IDENTITY_FILE" )

remote_host="${BACKUP_ALT_DIR%%:*}"
remote_dir="${BACKUP_ALT_DIR#*:}"

info_alt "starting copying backup to alt server..."
if ! scp "${ssh_args[@]}" "$BACKUP_FILE" "$BACKUP_ALT_DIR"; then
    die_alt "while copying backup to alt server"
fi

mapfile -t backup_alt_files < <(
    ssh "${ssh_args[@]}" "$remote_host" \
        "ls -1 '$remote_dir'/backup_[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]_[0-9][0-9]-[0-9][0-9].tar.gz 2>/dev/null"
)
current_backup_alt_count=${#backup_alt_files[@]}

if (( BACKUP_ALT_COUNT == 0)); then
    info_alt "nothing to prune: unbounded backup count"
elif (( current_backup_alt_count > BACKUP_ALT_COUNT)); then
    info_alt "pruning $((current_backup_alt_count - BACKUP_ALT_COUNT)) old backup(s), limit $BACKUP_ALT_COUNT"
    for (( i = 0; i < current_backup_alt_count - BACKUP_ALT_COUNT; i++ )); do
        info_alt "  ${backup_alt_files[$i]}"
        ssh "${ssh_args[@]}" "$remote_host" \
            rm -- "${backup_alt_files[$i]}"
    done
else 
    info_alt "nothing to prune"
fi

info_alt "BACKUP TO ALT SERVER ENDED SUCCESSFULLY"
