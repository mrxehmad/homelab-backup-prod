#!/bin/bash
# Cloud Backup Script with Discord Notifications
# Supports Google Drive (daily sync) and Yandex Disk (bidirectional sync + snapshots)

# ============================================================================
# CONFIGURATION VARIABLES - EDIT THESE AS NEEDED
# ============================================================================

# === Discord Webhook Configuration ===
WEBHOOK_URL="YOUR_DISCORD_WEBHOOK_URL_HERE"
USERNAME_BOOT="Backup-Bot"
AVATAR_URL="YOUR_AVATAR_URL_HERE"

# === Remote Storage Configuration ===
GDRIVE_REMOTE="g-drive-crypt:"                    # Google Drive encrypted remote (rclone config name)
YANDEX_REMOTE="yandex-disk:"                      # Yandex Disk remote (rclone config name)
YANDEX_NEXTO_PATH="Nexto"                         # Path for Nexto in Yandex
YANDEX_SNAPSHOTS_PATH="Backups/Snapshots"         # Path for snapshots in Yandex

# === Local Paths Configuration ===
NEXTO_MOUNT="/path/to/nexto/mount"                # Nexto vault mount point

# Directories to backup to Google Drive (daily sync)
# Format: "local_path:remote_name"
BACKUP_DIRS=(
    "/home:home"
    "/var/www:var-www"
    "/DATA:DATA"
    "/etc:etc"
    "/var/lib/casaos/apps:casaos-apps"
    "/opt:opt"
    "/root:root"
    "/usr/local/bin:usr-local-bin"
)

# Directories for weekly snapshots (to Yandex)
# Format: "local_path:snapshot_name"
SNAPSHOT_DIRS=(
    "/etc:etc"
    "/var/lib/casaos/apps:casaos-apps"
    "/DATA:DATA"
    "/root:root"
)

# === Backup Schedule Configuration ===
WEEKLY_SNAPSHOT_DAY=5                             # Day for weekly snapshots (5 = Friday, 1 = Monday)
SNAPSHOT_RETENTION_DAYS=14                        # Keep snapshots for 14 days

# === Sync Configuration ===
MAX_DELETE_THRESHOLD=50                           # Max files to delete before aborting (safety)
RCLONE_RETRIES=3                                  # Number of retry attempts
RCLONE_LOW_LEVEL_RETRIES=10                       # Low-level retry attempts

# === Logging Configuration ===
LOG_FILE="/var/log/backup.log"                    # Main log file path
LOG_MAX_DAYS=30                                   # Days to keep logs
LOG_MAX_SIZE_MB=10                                # Max log size in MB before rotation

# ============================================================================
# DO NOT EDIT BELOW THIS LINE UNLESS YOU KNOW WHAT YOU'RE DOING
# ============================================================================

DATE=$(date +%F)
DAY=$(date +%u)  # 1 = Monday, 7 = Sunday
START_TIME=$(date)
LOG_MAX_SIZE=$((LOG_MAX_SIZE_MB * 1024 * 1024))

# === Parse command line arguments ===
VERBOSE=""
if [[ "$*" == *"-vvv"* ]]; then
    VERBOSE="-vvv"
    echo "Verbose mode enabled"
fi

# === Function to send Discord notification ===
send_discord_notification() {
    local title="$1"
    local description="$2"
    local color="$3"
    
    curl -H "Content-Type: application/json" \
         -X POST \
         -d "{
             \"username\": \"$USERNAME_BOOT\",
             \"avatar_url\": \"$AVATAR_URL\",
             \"embeds\": [{
                 \"title\": \"$title\",
                 \"description\": \"$description\",
                 \"color\": $color,
                 \"timestamp\": \"$(date -u +%Y-%m-%dT%H:%M:%S.000Z)\"
             }]
         }" \
         "$WEBHOOK_URL" 2>/dev/null
}

# === Function to rotate log file ===
rotate_logs() {
    if [ -f "$LOG_FILE" ]; then
        local log_size=$(stat -f%z "$LOG_FILE" 2>/dev/null || stat -c%s "$LOG_FILE" 2>/dev/null)
        local log_age=$(find "$LOG_FILE" -mtime +$LOG_MAX_DAYS 2>/dev/null)
        
        # Rotate if older than LOG_MAX_DAYS or larger than LOG_MAX_SIZE
        if [ -n "$log_age" ] || [ "$log_size" -gt "$LOG_MAX_SIZE" ]; then
            mv "$LOG_FILE" "${LOG_FILE}.$(date +%Y%m%d-%H%M%S)"
            echo "Log rotated at $(date)" > "$LOG_FILE"
            
            # Delete log backups older than LOG_MAX_DAYS
            find "$(dirname "$LOG_FILE")" -name "$(basename "$LOG_FILE").*" -mtime +$LOG_MAX_DAYS -delete 2>/dev/null
        fi
    fi
}

# === Function to check if mount point is accessible ===
check_mount() {
    local mount_point="$1"
    if mountpoint -q "$mount_point" 2>/dev/null; then
        return 0
    elif [ -d "$mount_point" ] && [ "$(ls -A "$mount_point" 2>/dev/null)" ]; then
        return 0
    else
        return 1
    fi
}

# === Function to get human-readable size ===
get_size() {
    local path="$1"
    du -sh "$path" 2>/dev/null | awk '{print $1}'
}

# === Function to check rclone remote accessibility ===
check_remote() {
    local remote="$1"
    local timeout=30
    timeout $timeout rclone lsd "$remote" --max-depth 1 >/dev/null 2>&1
    local result=$?
    if [ $result -eq 124 ]; then
        echo "ERROR: Remote check timed out after ${timeout}s" >> "$LOG_FILE"
        return 1
    fi
    return $result
}

# === Function to run rclone with conditional logging ===
run_rclone() {
    local extra_flags="--retries $RCLONE_RETRIES --low-level-retries $RCLONE_LOW_LEVEL_RETRIES"
    
    if [ -n "$VERBOSE" ]; then
        rclone $VERBOSE $extra_flags "$@" >> "$LOG_FILE" 2>&1
    else
        rclone -q $extra_flags "$@" 2>> "$LOG_FILE"
    fi
    return $?
}

# === Rotate logs if needed ===
rotate_logs

# === Start of backup ===
echo "========== Backup started at $START_TIME ==========" >> "$LOG_FILE"

# === Pre-backup validation ===
VALIDATION_ERRORS=""

echo "Validating rclone remotes..." >> "$LOG_FILE"
if ! check_remote "$GDRIVE_REMOTE"; then
    VALIDATION_ERRORS+="⚠️ Google Drive encrypted remote is not accessible\n"
    echo "ERROR: Google Drive encrypted remote check failed" >> "$LOG_FILE"
fi

if ! check_remote "$YANDEX_REMOTE"; then
    VALIDATION_ERRORS+="⚠️ Yandex Disk remote is not accessible\n"
    echo "ERROR: Yandex Disk remote check failed" >> "$LOG_FILE"
fi

# Check Nexto mount
NEXTO_MOUNTED=false
if check_mount "$NEXTO_MOUNT"; then
    NEXTO_MOUNTED=true
    echo "Nexto mount verified at $NEXTO_MOUNT" >> "$LOG_FILE"
else
    VALIDATION_ERRORS+="⚠️ Nexto vault not mounted at $NEXTO_MOUNT - will skip\n"
    echo "WARNING: Nexto mount check failed at $NEXTO_MOUNT" >> "$LOG_FILE"
fi

# Send validation status
if [ -n "$VALIDATION_ERRORS" ]; then
    send_discord_notification "⚠️ Backup Pre-Check Warnings" "${VALIDATION_ERRORS}Backup will proceed with available resources..." 16776960
fi

send_discord_notification "🔄 Backup Started" "Google Drive & Yandex backup process has begun\n**Started:** $START_TIME" 3447003

# === Collect size information ===
declare -A SIZES
for dir_mapping in "${BACKUP_DIRS[@]}"; do
    local_path="${dir_mapping%%:*}"
    SIZES["$local_path"]=$(get_size "$local_path")
done

SIZE_NEXTO="N/A"
if [ "$NEXTO_MOUNTED" = true ]; then
    SIZE_NEXTO=$(get_size "$NEXTO_MOUNT")
fi

# === Daily syncs to Google Drive encrypted remote ===
echo "Syncing to Google Drive (encrypted)..." >> "$LOG_FILE"

declare -A SYNC_STATUS

for dir_mapping in "${BACKUP_DIRS[@]}"; do
    local_path="${dir_mapping%%:*}"
    remote_path="${dir_mapping##*:}"
    
    echo "Syncing $local_path to $GDRIVE_REMOTE/$remote_path" >> "$LOG_FILE"
    run_rclone sync "$local_path" "$GDRIVE_REMOTE/$remote_path"
    SYNC_STATUS["$local_path"]=$?
done

# === Bidirectional sync for Nexto to Yandex ===
echo "Bidirectional sync: Nexto <-> Yandex..." >> "$LOG_FILE"
NEXTO_BISYNC_STATUS=2  # Default to "skipped" status

if [ "$NEXTO_MOUNTED" = true ]; then
    # First time setup requires --resync flag (run manually first time)
    # rclone bisync "$NEXTO_MOUNT" "$YANDEX_REMOTE$YANDEX_NEXTO_PATH" --resync
    
    run_rclone bisync "$NEXTO_MOUNT" "$YANDEX_REMOTE$YANDEX_NEXTO_PATH" \
        --check-access \
        --max-delete "$MAX_DELETE_THRESHOLD" \
        --resilient \
        --recover \
        --create-empty-src-dirs
    NEXTO_BISYNC_STATUS=$?
    
    if [ $NEXTO_BISYNC_STATUS -eq 0 ]; then
        echo "Nexto bidirectional sync completed successfully" >> "$LOG_FILE"
    else
        echo "ERROR: Nexto bidirectional sync failed with status $NEXTO_BISYNC_STATUS" >> "$LOG_FILE"
    fi
else
    echo "Skipping Nexto bidirectional sync - not mounted" >> "$LOG_FILE"
fi

# === Weekly snapshots to Yandex every Friday ===
SNAPSHOT_STATUS=0
declare -A SNAPSHOT_RESULTS

if [ "$DAY" -eq "$WEEKLY_SNAPSHOT_DAY" ]; then
    echo "Creating weekly Yandex snapshots..." >> "$LOG_FILE"
    
    for dir_mapping in "${SNAPSHOT_DIRS[@]}"; do
        local_path="${dir_mapping%%:*}"
        snapshot_name="${dir_mapping##*:}"
        snapshot_dir="$YANDEX_REMOTE$YANDEX_SNAPSHOTS_PATH/${snapshot_name}-snapshots/$DATE"
        
        echo "Creating snapshot: $local_path -> $snapshot_dir" >> "$LOG_FILE"
        run_rclone copy "$local_path" "$snapshot_dir"
        SNAPSHOT_RESULTS["$snapshot_name"]=$?
        
        if [ ${SNAPSHOT_RESULTS["$snapshot_name"]} -ne 0 ]; then
            SNAPSHOT_STATUS=1
        fi
    done
    
    # Nexto snapshot (if mounted)
    NEXTO_SNAPSHOT_STATUS=2  # Default to "skipped"
    if [ "$NEXTO_MOUNTED" = true ]; then
        NEXTO_SNAPSHOT_DIR="$YANDEX_REMOTE$YANDEX_SNAPSHOTS_PATH/nexto-snapshots/$DATE"
        echo "Creating Nexto snapshot -> $NEXTO_SNAPSHOT_DIR" >> "$LOG_FILE"
        run_rclone copy "$NEXTO_MOUNT" "$NEXTO_SNAPSHOT_DIR"
        NEXTO_SNAPSHOT_STATUS=$?
        
        if [ $NEXTO_SNAPSHOT_STATUS -ne 0 ]; then
            SNAPSHOT_STATUS=1
        fi
    else
        echo "Skipping Nexto snapshot - not mounted" >> "$LOG_FILE"
    fi
    
    # Delete old snapshots (retention policy)
    echo "Deleting Yandex snapshots older than $SNAPSHOT_RETENTION_DAYS days..." >> "$LOG_FILE"
    RETENTION_HOURS=$((SNAPSHOT_RETENTION_DAYS * 24))
    
    for dir_mapping in "${SNAPSHOT_DIRS[@]}"; do
        snapshot_name="${dir_mapping##*:}"
        snapshot_base="$YANDEX_REMOTE$YANDEX_SNAPSHOTS_PATH/${snapshot_name}-snapshots"
        
        rclone lsd "$snapshot_base" --max-age ${RETENTION_HOURS}h 2>/dev/null | awk '{print $NF}' | while read -r folder; do
            [ -n "$VERBOSE" ] && echo "Deleting old snapshot: $snapshot_base/$folder" >> "$LOG_FILE"
            rclone purge "$snapshot_base/$folder" 2>> "$LOG_FILE"
        done
    done
    
    # Delete old Nexto snapshots
    if [ "$NEXTO_MOUNTED" = true ]; then
        NEXTO_SNAPSHOT_BASE="$YANDEX_REMOTE$YANDEX_SNAPSHOTS_PATH/nexto-snapshots"
        rclone lsd "$NEXTO_SNAPSHOT_BASE" --max-age ${RETENTION_HOURS}h 2>/dev/null | awk '{print $NF}' | while read -r folder; do
            [ -n "$VERBOSE" ] && echo "Deleting old Nexto snapshot: $NEXTO_SNAPSHOT_BASE/$folder" >> "$LOG_FILE"
            rclone purge "$NEXTO_SNAPSHOT_BASE/$folder" 2>> "$LOG_FILE"
        done
    fi
fi

# === Wrap up ===
END_TIME=$(date)
echo "========== Backup completed at $END_TIME ==========" >> "$LOG_FILE"

# Calculate overall status
OVERALL_STATUS=0
for status in "${SYNC_STATUS[@]}"; do
    if [ $status -ne 0 ]; then
        OVERALL_STATUS=1
        break
    fi
done

# Only count NEXTO failures if it was mounted
if [ "$NEXTO_MOUNTED" = true ] && [ $NEXTO_BISYNC_STATUS -ne 0 ]; then
    OVERALL_STATUS=1
fi

# Check snapshot status
if [ "$DAY" -eq "$WEEKLY_SNAPSHOT_DAY" ] && [ $SNAPSHOT_STATUS -ne 0 ]; then
    OVERALL_STATUS=1
fi

# === Build status report ===
STATUS_REPORT="**Started:** $START_TIME\n**Completed:** $END_TIME\n\n"

# Add size information
STATUS_REPORT+="**Backup Sizes:**\n"
for dir_mapping in "${BACKUP_DIRS[@]}"; do
    local_path="${dir_mapping%%:*}"
    STATUS_REPORT+="├─ $local_path: ${SIZES[$local_path]}\n"
done
STATUS_REPORT+="└─ Nexto: $SIZE_NEXTO\n\n"

# Daily sync status
STATUS_REPORT+="**Google Drive Daily Sync Status:**\n"
for dir_mapping in "${BACKUP_DIRS[@]}"; do
    local_path="${dir_mapping%%:*}"
    status=${SYNC_STATUS["$local_path"]}
    STATUS_REPORT+="├─ $local_path: $([ $status -eq 0 ] && echo '✅ Success' || echo '❌ Failed')\n"
done

# Nexto bidirectional sync status
STATUS_REPORT+="\n**Yandex Bidirectional Sync (Nexto):**\n"
if [ "$NEXTO_MOUNTED" = true ]; then
    STATUS_REPORT+="└─ Nexto ↔ Yandex: $([ $NEXTO_BISYNC_STATUS -eq 0 ] && echo '✅ Success' || echo '❌ Failed')\n"
else
    STATUS_REPORT+="└─ Nexto ↔ Yandex: ⚠️ Skipped (not mounted)\n"
fi

# Weekly snapshot status
if [ "$DAY" -eq "$WEEKLY_SNAPSHOT_DAY" ]; then
    STATUS_REPORT+="\n**Yandex Weekly Snapshots (${SNAPSHOT_RETENTION_DAYS}-day retention):**\n"
    
    for dir_mapping in "${SNAPSHOT_DIRS[@]}"; do
        local_path="${dir_mapping%%:*}"
        snapshot_name="${dir_mapping##*:}"
        status=${SNAPSHOT_RESULTS["$snapshot_name"]}
        STATUS_REPORT+="├─ $local_path snapshot: $([ $status -eq 0 ] && echo '✅ Success' || echo '❌ Failed')\n"
    done
    
    if [ "$NEXTO_MOUNTED" = true ]; then
        STATUS_REPORT+="└─ Nexto snapshot: $([ $NEXTO_SNAPSHOT_STATUS -eq 0 ] && echo '✅ Success' || echo '❌ Failed')\n"
    else
        STATUS_REPORT+="└─ Nexto snapshot: ⚠️ Skipped (not mounted)\n"
    fi
fi

# === Final Discord Notification ===
if [ $OVERALL_STATUS -eq 0 ]; then
    send_discord_notification "✅ Backup Completed Successfully" "$STATUS_REPORT" 3066993
else
    send_discord_notification "⚠️ Backup Completed with Errors" "$STATUS_REPORT" 15158332
fi

exit 0
