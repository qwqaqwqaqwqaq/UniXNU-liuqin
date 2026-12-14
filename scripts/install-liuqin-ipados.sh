#!/usr/bin/env bash
# Interactive, safety-checked installer for Xiaomi Pad 6 Pro (liuqin, 12+256 GB)
# running native iPadOS 18.7.10 via UniXNU-liuqin.
#
# Subcommands:
#   preflight       Verify host tools, boot image PONGFAT1 CRC32, and connected device
#   backup          Back up original boot_a (192 MiB) and /metadata/vold/userdata_backup_sb in Recovery
#   flash-userdata  Safely wipe Android userdata (/dev/block/sda35), clear userdata_backup_sb,
#                   stream iPadOS userdata parts, and verify SHNGROOT 1 MiB header on disk
#   boot-temp       Verify PONGFAT1 CRC32 and RAM-only boot via `fastboot boot`
#   flash-boot      Permanently flash verified boot image to `boot_a` (with backup & slot guards)
#   restore-boot    Restore previously backed up original `boot_a` via Fastboot

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

ADB_BIN="${ADB:-adb}"
FASTBOOT_BIN="${FASTBOOT:-fastboot}"
PYTHON_BIN="${PYTHON3:-python3}"
SERIAL=""
ADB_PORT="${ADB_PORT:-5037}"
BOOT_IMG=""
DESCRIBE_JSON=""
PARTS_DIR=""
BACKUP_DIR="./liuqin-backup"
INSTALL_LOG_DIR=""

RED='\033[0;31m'
YELLOW='\033[1;33m'
GREEN='\033[0;32m'
CYAN='\033[0;36m'
NC='\033[0m'

info()  { printf "${CYAN}[INFO]${NC} %s\n" "$*"; }
ok()    { printf "${GREEN}[ OK ]${NC} %s\n" "$*"; }
warn()  { printf "${YELLOW}[WARN]${NC} %s\n" "$*"; }
die()   { printf "${RED}[ERR ]${NC} %s\n" "$*" >&2; exit 1; }

usage() {
  cat <<'EOF'
Usage:
  install-liuqin-ipados.sh <command> [options]

Commands:
  preflight       Check host tools, boot image PONGFAT1 CRC32, and device state
  backup          In Recovery: back up original boot_a and userdata_backup_sb
  flash-userdata  In Recovery: wipe userdata, remove userdata_backup_sb, flash iPadOS
                  rootfs parts, and readback-verify the 1 MiB SHNGROOT header
  boot-temp       In Fastboot: verify CRC32 and RAM-boot image (`fastboot boot`)
  flash-boot      In Fastboot: permanently flash verified image to `boot_a`
  restore-boot    In Fastboot: restore backed-up original `boot_a`

Options:
  --boot-img <path>       Path to liuqin-xnu-initial*.img
  --describe <path>       Path to userdata-image.json (for flash-userdata)
  --parts-dir <dir>       Directory containing pong-ipados18-userdata.img.part*
  --backup-dir <dir>      Backup directory (default: ./liuqin-backup)
  --install-log-dir <dir> Directory for install-userdata-image.py state JSON
  --serial <serial>       Target device serial (auto-detected if only 1 device)
  --adb <path>            Path to adb binary (default: adb)
  --fastboot <path>       Path to fastboot binary (default: fastboot)
  --python <path>         Path to python3 binary (default: python3)
  --port <port>           ADB server port (default: 5037)
  -h, --help              Show this help message

Examples:
  bash scripts/install-liuqin-ipados.sh preflight --boot-img ./liuqin-xnu-initial.img
  bash scripts/install-liuqin-ipados.sh backup --backup-dir ./liuqin-backup
  bash scripts/install-liuqin-ipados.sh flash-userdata \
    --describe ./userdata-decrypted/userdata-image.json \
    --parts-dir ./userdata-decrypted/out/ipados18/ufs \
    --backup-dir ./liuqin-backup
  bash scripts/install-liuqin-ipados.sh boot-temp --boot-img ./liuqin-xnu-initial.img
  bash scripts/install-liuqin-ipados.sh flash-boot \
    --boot-img ./liuqin-xnu-initial.img --backup-dir ./liuqin-backup
EOF
}

require_cmd() {
  command -v "$1" >/dev/null 2>&1 || die "Required tool not found: $1"
}

adb_cmd() {
  local args=(-P "$ADB_PORT")
  if [[ -n "$SERIAL" ]]; then
    args+=(-s "$SERIAL")
  fi
  "$ADB_BIN" "${args[@]}" "$@"
}

fb_cmd() {
  local args=()
  if [[ -n "$SERIAL" ]]; then
    args+=(-s "$SERIAL")
  fi
  "$FASTBOOT_BIN" "${args[@]}" "$@"
}

detect_adb_recovery() {
  require_cmd "$ADB_BIN"
  if [[ -z "$SERIAL" ]]; then
    local lines
    lines="$("$ADB_BIN" -P "$ADB_PORT" devices | awk 'NR>1 && $2=="recovery" {print $1}')"
    local count
    count="$(printf '%s\n' "$lines" | sed '/^$/d' | wc -l | tr -d ' ')"
    if [[ "$count" -eq 0 ]]; then
      die "No device detected in Recovery mode. Boot tablet into TWRP/OrangeFox Recovery and reconnect USB."
    elif [[ "$count" -gt 1 ]]; then
      die "Multiple Recovery devices detected; specify one with --serial."
    fi
    SERIAL="$(printf '%s\n' "$lines" | head -n1)"
  fi
  local state
  state="$(adb_cmd get-state 2>/dev/null || true)"
  [[ "$state" == "recovery" ]] || die "Device $SERIAL is in state '$state', expected 'recovery'."
  ok "Connected to Recovery device: $SERIAL"
}

detect_fastboot() {
  require_cmd "$FASTBOOT_BIN"
  if [[ -z "$SERIAL" ]]; then
    local lines
    lines="$("$FASTBOOT_BIN" devices | awk '$2=="fastboot" {print $1}')"
    local count
    count="$(printf '%s\n' "$lines" | sed '/^$/d' | wc -l | tr -d ' ')"
    if [[ "$count" -eq 0 ]]; then
      die "No Fastboot device detected. (On Intel Mac, switch to a USB 2.0 port/cable/hub and re-enter Fastboot.)"
    elif [[ "$count" -gt 1 ]]; then
      die "Multiple Fastboot devices detected; specify one with --serial."
    fi
    SERIAL="$(printf '%s\n' "$lines" | head -n1)"
  fi
  ok "Connected to Fastboot device: $SERIAL"
}

verify_boot_img() {
  local img="$1"
  [[ -n "$img" ]] || die "Missing --boot-img <path>"
  [[ -f "$img" ]] || die "Boot image not found: $img"
  require_cmd "$PYTHON_BIN"
  local crc_script="$REPO_ROOT/scripts/check-pongfat-crc.py"
  [[ -f "$crc_script" ]] || die "Missing $crc_script"
  info "Checking PONGFAT1 CRC32 on $img ..."
  "$PYTHON_BIN" "$crc_script" "$img" || die "PONGFAT1 CRC32 check failed! Run: $PYTHON_BIN $crc_script --fix $img"
  local img_size
  img_size="$("$PYTHON_BIN" -c 'import os,sys; print(os.path.getsize(sys.argv[1]))' "$img")"
  if (( img_size > 201326592 )); then
    die "Boot image size ($img_size B) exceeds liuqin boot_a capacity (192 MiB = 201326592 B)."
  fi
  ok "Boot image verified ($img_size bytes, PONGFAT1 CRC OK)"
}

sha256_file() {
  if command -v shasum >/dev/null 2>&1; then
    shasum -a 256 "$1" | awk '{print $1}'
  elif command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | awk '{print $1}'
  else
    "$PYTHON_BIN" -c 'import hashlib,sys; print(hashlib.sha256(open(sys.argv[1],"rb").read()).hexdigest())' "$1"
  fi
}

cmd_preflight() {
  info "Checking host tools..."
  require_cmd "$ADB_BIN"
  require_cmd "$FASTBOOT_BIN"
  require_cmd "$PYTHON_BIN"
  ok "adb: $(command -v "$ADB_BIN")"
  ok "fastboot: $(command -v "$FASTBOOT_BIN")"
  ok "python3: $(command -v "$PYTHON_BIN")"

  if [[ -n "$BOOT_IMG" ]]; then
    verify_boot_img "$BOOT_IMG"
  else
    warn "No --boot-img supplied; skipping PONGFAT1 CRC32 check."
  fi

  info "Checking attached devices..."
  "$ADB_BIN" -P "$ADB_PORT" devices -l || true
  "$FASTBOOT_BIN" devices || true
}

cmd_backup() {
  detect_adb_recovery
  mkdir -p "$BACKUP_DIR"

  local boot_out="$BACKUP_DIR/tablet_boot_a.img"
  if [[ -f "$boot_out" ]]; then
    warn "Backup already exists at $boot_out (keeping existing file)."
  else
    info "Backing up /dev/block/by-name/boot_a (192 MiB) -> $boot_out ..."
    adb_cmd shell 'dd if=/dev/block/by-name/boot_a bs=1048576 2>/dev/null' > "$boot_out"
    local size
    size="$("$PYTHON_BIN" -c 'import os,sys; print(os.path.getsize(sys.argv[1]))' "$boot_out")"
    [[ "$size" -eq 201326592 ]] || die "Unexpected boot_a backup size: $size bytes (expected 201326592)."
    ok "Saved boot_a backup ($size bytes, sha256=$(sha256_file "$boot_out"))"
  fi

  if adb_cmd shell 'test -f /metadata/vold/userdata_backup_sb' 2>/dev/null; then
    local sb_out="$BACKUP_DIR/userdata_backup_sb.bin"
    info "Backing up /metadata/vold/userdata_backup_sb -> $sb_out ..."
    adb_cmd pull /metadata/vold/userdata_backup_sb "$sb_out" >/dev/null
    ok "Saved userdata_backup_sb backup -> $sb_out"
  else
    info "/metadata/vold/userdata_backup_sb is not present on tablet."
  fi
}

cmd_flash_userdata() {
  [[ -n "$DESCRIBE_JSON" ]] || die "Missing --describe <userdata-image.json>"
  [[ -f "$DESCRIBE_JSON" ]] || die "Describe JSON not found: $DESCRIBE_JSON"
  [[ -n "$PARTS_DIR" ]] || die "Missing --parts-dir <dir>"
  [[ -d "$PARTS_DIR" ]] || die "Parts directory not found: $PARTS_DIR"

  local part0="$PARTS_DIR/pong-ipados18-userdata.img.part00"
  [[ -f "$part0" ]] || die "Missing first part: $part0"

  detect_adb_recovery
  require_cmd "$PYTHON_BIN"

  local real_dev size_bytes expected_bytes
  real_dev="$(adb_cmd shell 'readlink -f /dev/block/by-name/userdata' | tr -d '\r')"
  size_bytes="$(adb_cmd shell 'blockdev --getsize64 /dev/block/by-name/userdata' | tr -d '\r')"
  expected_bytes="$("$PYTHON_BIN" -c 'import json,sys; print(json.load(open(sys.argv[1]))["partition_capacity_bytes"])' "$DESCRIBE_JSON")"

  [[ "$real_dev" == "/dev/block/sda35" ]] || die "Unexpected userdata block device: $real_dev (expected /dev/block/sda35)"
  if [[ "$size_bytes" != "$expected_bytes" ]]; then
    die "Partition capacity mismatch! Tablet userdata=$size_bytes B, image expects=$expected_bytes B. Do NOT flash mismatched SKU!"
  fi
  ok "Verified userdata geometry: $real_dev ($size_bytes bytes)"

  warn "====================================================================="
  warn "WARNING: This will PERMANENTLY WIPE ALL Android/HyperOS data on:"
  warn "  Device: $SERIAL ($real_dev, $size_bytes bytes)"
  warn "Make sure you have backed up all personal files AND boot_a first!"
  warn "====================================================================="
  printf "Type WIPE-USERDATA to continue: "
  local confirm
  read -r confirm
  [[ "$confirm" == "WIPE-USERDATA" ]] || die "Aborted by user."

  mkdir -p "$BACKUP_DIR"
  if [[ ! -f "$BACKUP_DIR/tablet_boot_a.img" ]]; then
    info "No boot_a backup found yet; backing up boot_a automatically before flashing..."
    cmd_backup
  fi

  # Remove Xiaomi HyperOS userdata_backup_sb so Android vold cannot overwrite SHNGROOT later
  if adb_cmd shell 'test -f /metadata/vold/userdata_backup_sb' 2>/dev/null; then
    if [[ ! -f "$BACKUP_DIR/userdata_backup_sb.bin" ]]; then
      adb_cmd pull /metadata/vold/userdata_backup_sb "$BACKUP_DIR/userdata_backup_sb.bin" >/dev/null
    fi
    info "Removing /metadata/vold/userdata_backup_sb to prevent HyperOS vold from overwriting SHNGROOT..."
    adb_cmd shell 'rm -f /metadata/vold/userdata_backup_sb && sync'
    ok "Removed /metadata/vold/userdata_backup_sb"
  fi

  info "Unmounting /sdcard, /data and detaching dm-userdata holder..."
  adb_cmd shell '
set -e
for m in /sdcard /data/media/0 /data/media /data; do
  if mountpoint -q "$m" 2>/dev/null || grep -q " $m " /proc/mounts; then
    umount "$m" || umount -l "$m" || true
  fi
done
if dmctl list devices 2>/dev/null | grep -q "^userdata[[:space:]]"; then
  dmctl delete userdata
fi
test -z "$(ls -A /sys/class/block/sda35/holders)"
'
  ok "sda35 holders cleared"

  local log_dir="${INSTALL_LOG_DIR:-$BACKUP_DIR/install-log}"
  mkdir -p "$log_dir"
  rm -f "$log_dir/userdata-image-install.json"

  info "Streaming 20.8 GB iPadOS userdata image to $real_dev (this takes ~3-5 minutes)..."
  "$PYTHON_BIN" -u "$REPO_ROOT/scripts/install-userdata-image.py" \
    --describe "$DESCRIBE_JSON" \
    --parts-dir "$PARTS_DIR" \
    --adb "$ADB_BIN" \
    --serial "$SERIAL" \
    --port "$ADB_PORT" \
    --output-dir "$log_dir"

  # Explicitly rewrite & verify the first 1 MiB (SHNGROOT directory + padding) via adb push + dd
  # to eliminate any small-stdin EOF race in `adb shell -T` on macOS.
  info "Writing and readback-verifying first 1 MiB (SHNGROOT directory)..."
  local tmp_head
  tmp_head="$(mktemp "${TMPDIR:-/tmp}/shngroot_head_1m.XXXXXX")"
  trap 'rm -f "$tmp_head"' EXIT
  dd if="$part0" of="$tmp_head" bs=4096 count=256 status=none
  local local_sha dev_sha
  local_sha="$(sha256_file "$tmp_head")"

  adb_cmd push "$tmp_head" /tmp/shngroot_head_1m.bin >/dev/null
  adb_cmd shell '
set -e
dd if=/tmp/shngroot_head_1m.bin of=/dev/block/sda35 bs=4096 count=256 conv=notrunc,fsync status=none
sync
blockdev --flushbufs /dev/block/sda35
blockdev --flushbufs /dev/block/sda
echo 3 > /proc/sys/vm/drop_caches
rm -f /tmp/shngroot_head_1m.bin
'
  dev_sha="$(adb_cmd shell 'dd if=/dev/block/sda35 bs=4096 count=256 2>/dev/null | sha256sum' | awk '{print $1}')"
  rm -f "$tmp_head"
  trap - EXIT

  if [[ "$local_sha" != "$dev_sha" ]]; then
    die "SHNGROOT 1 MiB readback mismatch! local=$local_sha device=$dev_sha"
  fi
  ok "SHNGROOT 1 MiB header verified on disk (sha256=$dev_sha)"
  ok "userdata installation complete! Reboot to Fastboot and run 'boot-temp' next."
}

cmd_boot_temp() {
  verify_boot_img "$BOOT_IMG"
  detect_fastboot
  info "RAM-booting $BOOT_IMG (temporary, does NOT modify boot partition)..."
  fb_cmd boot "$BOOT_IMG"
  ok "Boot command sent! First iPadOS boot may take 1-2 minutes."
}

cmd_flash_boot() {
  verify_boot_img "$BOOT_IMG"
  local backup_boot="$BACKUP_DIR/tablet_boot_a.img"
  if [[ ! -f "$backup_boot" ]]; then
    die "Refusing to flash boot_a without an existing backup at $backup_boot. Run 'backup' in Recovery first!"
  fi
  detect_fastboot

  local slot slot_ok boot_size unlocked
  slot="$(fb_cmd getvar current-slot 2>&1 | awk -F': ' '/current-slot:/ {print $2}' | tr -d '\r' | tail -n1)"
  slot_ok="$(fb_cmd getvar slot-successful:a 2>&1 | awk -F': ' '/slot-successful:a:/ {print $2}' | tr -d '\r' | tail -n1)"
  boot_size="$(fb_cmd getvar partition-size:boot_a 2>&1 | awk -F': ' '/partition-size:boot_a:/ {print $2}' | tr -d '\r' | tail -n1)"
  unlocked="$(fb_cmd getvar unlocked 2>&1 | awk -F': ' '/unlocked:/ {print $2}' | tr -d '\r' | tail -n1)"

  info "Fastboot check: unlocked=$unlocked current-slot=$slot slot-successful:a=$slot_ok partition-size:boot_a=$boot_size"
  [[ "$unlocked" == "yes" ]] || die "Bootloader is not unlocked (unlocked=$unlocked)."
  [[ "$slot" == "a" ]] || die "Current slot is '$slot', expected 'a'."
  [[ "$slot_ok" == "yes" ]] || warn "slot-successful:a is '$slot_ok' (expected 'yes' to avoid A/B retry rollback)."

  warn "====================================================================="
  warn "WARNING: This will PERMANENTLY FLASH boot_a on device $SERIAL!"
  warn "  Image : $BOOT_IMG"
  warn "  Backup: $backup_boot"
  warn "Make sure you have ALREADY verified this exact image with 'boot-temp'."
  warn "====================================================================="
  printf "Type FLASH-BOOT-A to continue: "
  local confirm
  read -r confirm
  [[ "$confirm" == "FLASH-BOOT-A" ]] || die "Aborted by user."

  info "Flashing $BOOT_IMG -> boot_a ..."
  fb_cmd flash boot_a "$BOOT_IMG"
  ok "boot_a flashed successfully! Run 'fastboot reboot' (or reboot manually) to test offline boot."
}

cmd_restore_boot() {
  local backup_boot="$BACKUP_DIR/tablet_boot_a.img"
  [[ -f "$backup_boot" ]] || die "Original boot_a backup not found at $backup_boot"
  detect_fastboot
  warn "Restoring original boot_a from $backup_boot onto device $SERIAL..."
  printf "Type RESTORE-BOOT-A to continue: "
  local confirm
  read -r confirm
  [[ "$confirm" == "RESTORE-BOOT-A" ]] || die "Aborted by user."

  fb_cmd flash boot_a "$backup_boot"
  ok "Original boot_a restored! To return to Android/HyperOS, boot Recovery and Format Data."
}

main() {
  [[ $# -ge 1 ]] || { usage; exit 1; }
  local cmd="$1"
  shift
  case "$cmd" in
    -h|--help) usage; exit 0 ;;
  esac

  while [[ $# -gt 0 ]]; do
    case "$1" in
      --boot-img)        BOOT_IMG="$2"; shift 2 ;;
      --describe)        DESCRIBE_JSON="$2"; shift 2 ;;
      --parts-dir)       PARTS_DIR="$2"; shift 2 ;;
      --backup-dir)      BACKUP_DIR="$2"; shift 2 ;;
      --install-log-dir) INSTALL_LOG_DIR="$2"; shift 2 ;;
      --serial)          SERIAL="$2"; shift 2 ;;
      --adb)             ADB_BIN="$2"; shift 2 ;;
      --fastboot)        FASTBOOT_BIN="$2"; shift 2 ;;
      --python)          PYTHON_BIN="$2"; shift 2 ;;
      --port)            ADB_PORT="$2"; shift 2 ;;
      -h|--help)         usage; exit 0 ;;
      *)                 die "Unknown option: $1 (use --help)" ;;
    esac
  done

  case "$cmd" in
    preflight)      cmd_preflight ;;
    backup)         cmd_backup ;;
    flash-userdata) cmd_flash_userdata ;;
    boot-temp)      cmd_boot_temp ;;
    flash-boot)     cmd_flash_boot ;;
    restore-boot)   cmd_restore_boot ;;
    *)              die "Unknown command: $cmd (use --help)" ;;
  esac
}

main "$@"
