# Cloud Backup Script with Discord Notifications

A robust, automated backup solution for Linux servers that syncs to Google Drive and Yandex Disk with Discord notifications and intelligent snapshot management.

## Features

- **Dual Cloud Strategy**: Daily syncs to Google Drive (encrypted) + Yandex Disk (bidirectional)
- **Bidirectional Sync**: Two-way sync for specific folders using `rclone bisync`
- **Weekly Snapshots**: Automatic point-in-time snapshots with configurable retention
- **Discord Notifications**: Real-time status updates with detailed reports
- **Safety Features**: Max-delete threshold, retry logic, and mount verification
- **Log Rotation**: Automatic log management with size and age limits
- **Flexible Configuration**: All settings in easy-to-edit variables at top of script

## Architecture

```
┌─────────────────┐
│  Local Server   │
└────────┬────────┘
         │
    ┌────┴────┐
    │         │
    ▼         ▼
┌─────────┐ ┌──────────┐
│ Google  │ │  Yandex  │
│  Drive  │ │   Disk   │
│ (Daily) │ │(Bidirect)│
│  Sync   │ │+ Snaps   │
└─────────┘ └──────────┘
```

### Backup Flow

1. **Daily**: One-way sync to Google Drive (encrypted remote)
2. **Daily**: Bidirectional sync for special folders to Yandex
3. **Weekly** (Friday): Snapshots to Yandex with automatic cleanup

## Prerequisites

- Linux server (tested on Ubuntu/Debian)
- [rclone](https://rclone.org/) installed and configured
- Discord webhook (optional but recommended)
- Configured rclone remotes:
  - Google Drive encrypted remote
  - Yandex Disk remote

## Installation

### 1. Install rclone

```bash
curl https://rclone.org/install.sh | sudo bash
```

### 2. Configure rclone remotes

#### Google Drive (Encrypted)
```bash
# Create base Google Drive remote
rclone config create gdrive drive

# Create encrypted layer
rclone config create g-drive-crypt crypt remote=gdrive:Backups
```

#### Yandex Disk
```bash
rclone config create yandex-disk yandex
```

### 3. Download and setup script

```bash
# Download script
sudo curl -o /usr/local/bin/backup.sh https://raw.githubusercontent.com/mrxehmad/homelab-backup-prod/main/backup-script.sh

# Make executable
sudo chmod +x /usr/local/bin/backup.sh

# Edit configuration
sudo nano /usr/local/bin/backup.sh
```

### 4. Configure the script

Edit the variables at the top of the script:

```bash
# Discord webhook
WEBHOOK_URL="https://discord.com/api/webhooks/YOUR_WEBHOOK_HERE"

# Rclone remotes (match your rclone config names)
GDRIVE_REMOTE="g-drive-crypt:"
YANDEX_REMOTE="yandex-disk:"

# Directories to backup
BACKUP_DIRS=(
    "/home:home"
    "/var/www:var-www"
    "/etc:etc"
)

# Directories for weekly snapshots
SNAPSHOT_DIRS=(
    "/etc:etc"
    "/var/www:var-www"
)

# Mount point for bidirectional sync
NEXTO_MOUNT="/path/to/your/mount"
```

### 5. Initialize bidirectional sync (First time only)

```bash
# Replace with your actual mount path
rclone bisync /path/to/your/mount yandex-disk:Nexto --resync
```

### 6. Setup cron job

```bash
# Edit crontab
sudo crontab -e

# Add daily backup at 2 AM
0 2 * * * /usr/local/bin/backup.sh >> /var/log/backup-cron.log 2>&1
```

## Configuration

### Main Variables

| Variable | Description | Default |
|----------|-------------|---------|
| `WEBHOOK_URL` | Discord webhook for notifications | Required |
| `GDRIVE_REMOTE` | Google Drive encrypted remote name | `g-drive-crypt:` |
| `YANDEX_REMOTE` | Yandex Disk remote name | `yandex-disk:` |
| `BACKUP_DIRS` | Array of directories to backup daily | See script |
| `SNAPSHOT_DIRS` | Array of directories for weekly snapshots | See script |
| `WEEKLY_SNAPSHOT_DAY` | Day for weekly snapshots (1=Mon, 5=Fri) | `5` |
| `SNAPSHOT_RETENTION_DAYS` | Days to keep snapshots | `14` |
| `MAX_DELETE_THRESHOLD` | Max files to delete before aborting | `50` |

### Adding Directories

To backup a new directory, add it to the `BACKUP_DIRS` array:

```bash
BACKUP_DIRS=(
    "/home:home"
    "/var/www:var-www"
    "/your/new/path:remote-name"  # Add this line
)
```

Format: `"local_path:remote_name"`

## Usage

### Manual Execution

```bash
# Normal run
sudo /usr/local/bin/backup.sh

# Verbose mode (detailed logging)
sudo /usr/local/bin/backup.sh -vvv
```

### Testing Configuration

```bash
# Test rclone remotes
rclone lsd g-drive-crypt:
rclone lsd yandex-disk:

# Test Discord webhook
curl -H "Content-Type: application/json" \
     -X POST \
     -d '{"content":"Test notification"}' \
     YOUR_WEBHOOK_URL
```

## Discord Notifications

The script sends notifications for:

- ✅ **Backup Started**: When backup begins
- ⚠️ **Pre-Check Warnings**: If remotes/mounts are unavailable
- ✅ **Backup Completed Successfully**: All operations succeeded
- ⚠️ **Backup Completed with Errors**: Some operations failed

### Notification Details

Each notification includes:
- Start and end time
- Backup sizes for each directory
- Status of each sync operation (✅ Success / ❌ Failed / ⚠️ Skipped)
- Weekly snapshot status (when applicable)

## Safety Features

### 1. Max Delete Protection
```bash
MAX_DELETE_THRESHOLD=50  # Abort if >50 files would be deleted
```
Prevents accidental mass deletion from propagating to cloud.

### 2. Mount Verification
Checks if mount points are accessible before syncing.

### 3. Remote Validation
Verifies cloud remotes are reachable before starting backup.

### 4. Retry Logic
```bash
RCLONE_RETRIES=3
RCLONE_LOW_LEVEL_RETRIES=10
```
Automatically retries failed operations.

### 5. Log Rotation
Automatically rotates logs based on age and size to prevent disk filling.

## Troubleshooting

### Common Issues

#### "Remote check failed"
```bash
# Test remote connectivity
rclone lsd g-drive-crypt:
rclone lsd yandex-disk:

# Check rclone config
rclone config show
```

#### "Nexto mount check failed"
```bash
# Verify mount
mountpoint /path/to/mount

# Check if directory is accessible
ls -la /path/to/mount
```

#### "Bisync failed"
```bash
# Reset bisync (WARNING: This will resync everything)
rclone bisync /path/to/mount yandex-disk:Nexto --resync

# Check bisync listing files
ls -la ~/.cache/rclone/bisync/
```

#### Discord notifications not working
```bash
# Test webhook manually
curl -H "Content-Type: application/json" \
     -X POST \
     -d '{"content":"Test"}' \
     YOUR_WEBHOOK_URL
```

### Logs

Check logs for detailed error information:

```bash
# View recent logs
tail -f /var/log/backup.log

# View cron logs
tail -f /var/log/backup-cron.log

# Search for errors
grep -i error /var/log/backup.log
```

## Recovery

### Restore from Google Drive

```bash
# List available backups
rclone ls g-drive-crypt:home

# Restore specific directory
rclone copy g-drive-crypt:home /home --progress
```

### Restore from Yandex Snapshots

```bash
# List snapshots
rclone lsd yandex-disk:Backups/Snapshots/etc-snapshots

# Restore from specific snapshot
rclone copy yandex-disk:Backups/Snapshots/etc-snapshots/2024-02-09 /etc --progress
```

## Advanced Configuration

### Custom Retention Policies

Different retention for different snapshot types:

```bash
# In the snapshot deletion section, modify:
RETENTION_HOURS=$((SNAPSHOT_RETENTION_DAYS * 24))

# For different retentions, add conditionals:
if [[ "$snapshot_name" == "etc" ]]; then
    RETENTION_HOURS=720  # 30 days for /etc
elif [[ "$snapshot_name" == "DATA" ]]; then
    RETENTION_HOURS=168  # 7 days for /DATA
fi
```

### Email Notifications

Add email alongside Discord:

```bash
# Add after Discord notification
send_email_notification() {
    echo "$2" | mail -s "$1" your@email.com
}
```

### Backup Verification

Add integrity checks:

```bash
# After sync operations
rclone check /home g-drive-crypt:home --one-way
```

## Performance Optimization

### Large Files

For better performance with large files:

```bash
# Add to run_rclone function
local extra_flags="--retries $RCLONE_RETRIES \
                   --low-level-retries $RCLONE_LOW_LEVEL_RETRIES \
                   --transfers 4 \
                   --checkers 8 \
                   --buffer-size 64M"
```

### Bandwidth Limiting

Limit bandwidth during business hours:

```bash
# Add to rclone flags
--bwlimit "08:00,1M 17:00,off"  # 1MB/s from 8am-5pm, unlimited otherwise
```

## Contributing

Contributions welcome! Please:

1. Fork the repository
2. Create a feature branch
3. Make your changes
4. Test thoroughly
5. Submit a pull request

## License

MIT License - see LICENSE file for details

## Support

- **Issues**: [GitHub Issues](https://github.com/mrxehmad/homelab-backup-prod/issues)
- **Rclone Docs**: https://rclone.org/docs/
- **Discord**: Create a webhook at Server Settings → Integrations → Webhooks

## Changelog

### Version 1.0.0
- Initial release
- Google Drive daily sync
- Yandex bidirectional sync
- Weekly snapshots
- Discord notifications
- Safety features and error handling

## Acknowledgments

- [rclone](https://rclone.org/) - Amazing cloud sync tool
- Community contributors and testers

---

**⚠️ Important Security Notes:**
- Keep your `rclone.conf` secure (contains cloud credentials)
- Never commit Discord webhook URLs to public repos
- Test restore procedures regularly
- Monitor backup notifications
- Keep weekly snapshots as recovery safety net
