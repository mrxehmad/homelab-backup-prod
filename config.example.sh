# Example Configuration Template
# Copy this to config.local.sh and fill in your values
# This file should NOT be committed to git

# === Discord Webhook Configuration ===
WEBHOOK_URL="https://discord.com/api/webhooks/YOUR_WEBHOOK_ID/YOUR_WEBHOOK_TOKEN"
USERNAME_BOOT="Backup-Bot"
AVATAR_URL="https://example.com/avatar.jpg"

# === Remote Storage Configuration ===
# Use your rclone config remote names
GDRIVE_REMOTE="g-drive-crypt:"
YANDEX_REMOTE="yandex-disk:"
YANDEX_NEXTO_PATH="Nexto"
YANDEX_SNAPSHOTS_PATH="Backups/Snapshots"

# === Local Paths Configuration ===
NEXTO_MOUNT="/path/to/nexto/mount"

# === Directories to Backup ===
# Format: "local_path:remote_name"
# Example:
# BACKUP_DIRS=(
#     "/home:home"
#     "/var/www:var-www"
#     "/DATA:DATA"
#     "/etc:etc"
# )

# === Snapshot Directories ===
# Format: "local_path:snapshot_name"
# Example:
# SNAPSHOT_DIRS=(
#     "/etc:etc"
#     "/DATA:DATA"
# )

# === Schedule Configuration ===
WEEKLY_SNAPSHOT_DAY=5        # 1=Monday, 5=Friday, 7=Sunday
SNAPSHOT_RETENTION_DAYS=14   # Days to keep snapshots

# === Safety Configuration ===
MAX_DELETE_THRESHOLD=50      # Abort if more than N files would be deleted
RCLONE_RETRIES=3
RCLONE_LOW_LEVEL_RETRIES=10

# === Logging Configuration ===
LOG_FILE="/var/log/backup.log"
LOG_MAX_DAYS=30
LOG_MAX_SIZE_MB=10
