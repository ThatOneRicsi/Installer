#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
PANORAMA_ZIP="$SCRIPT_DIR/linux/linux64.zip"
CLIENT_API="https://api.github.com/repos/GlobalRetake/Client/releases/latest"
CSGO_GC_ZIP_URL="https://github.com/mikkokko/csgo_gc/releases/download/continuous/csgo_gc-ubuntu-latest.zip"
STATE_DIR_NAME=".gr-linux-installer"
USER_AGENT="GRLinuxInstaller/1.0"

COMMAND=""
INSTALL_MODE="full"
GAME_DIR=""
TEMP_DIR=""
USE_COLOR=0
C_RESET=""
C_BOLD=""
C_DIM=""
C_RED=""
C_GREEN=""
C_YELLOW=""
C_CYAN=""
C_WHITE=""

setup_ui() {
    if [[ -t 1 && -z "${NO_COLOR:-}" ]]; then
        USE_COLOR=1
        C_RESET=$'\033[0m'
        C_BOLD=$'\033[1m'
        C_DIM=$'\033[2m'
        C_RED=$'\033[31m'
        C_GREEN=$'\033[32m'
        C_YELLOW=$'\033[33m'
        C_CYAN=$'\033[36m'
        C_WHITE=$'\033[97m'
    fi
}

usage() {
    cat <<'EOF'
Usage:
  ./install-linux.sh [--path DIR]

Starts the Linux installer and asks what to do.
EOF
}

die() {
    printf '%serror:%s %s\n' "$C_RED" "$C_RESET" "$*" >&2
    exit 1
}

info() {
    printf '%s\n' "$*"
}

step() {
    printf '  %s>%s %s\n' "$C_CYAN" "$C_RESET" "$*"
}

ok() {
    printf '  %s>%s %s\n' "$C_GREEN" "$C_RESET" "$*"
}

warn() {
    printf '  %s>%s %s\n' "$C_YELLOW" "$C_RESET" "$*"
}

print_header() {
    printf '\n'
    printf '%s  ========================================%s\n' "$C_CYAN" "$C_RESET"
    printf '%s%s   Global Retake Client%s\n' "$C_BOLD" "$C_WHITE" "$C_RESET"
    printf '%s   Linux installer%s\n' "$C_DIM" "$C_RESET"
    printf '%s  ========================================%s\n' "$C_CYAN" "$C_RESET"
}

print_game_folder() {
    printf '\n'
    printf '  %sGame folder%s\n' "$C_DIM" "$C_RESET"
    printf '  %s\n' "$GAME_DIR"
}

need_cmd() {
    command -v "$1" >/dev/null 2>&1 || die "missing required command: $1"
}

cleanup() {
    if [[ -n "${TEMP_DIR}" && -d "${TEMP_DIR}" ]]; then
        rm -rf "${TEMP_DIR}"
    fi
}

trap cleanup EXIT

parse_args() {
    while [[ $# -gt 0 ]]; do
        case "$1" in
            --path)
                [[ $# -ge 2 ]] || die "--path needs a directory"
                GAME_DIR="$2"
                shift
                ;;
            -h|--help)
                usage
                exit 0
                ;;
            *)
                die "unknown argument: $1"
                ;;
        esac
        shift
    done
}

prompt() {
    local message="$1"
    local reply
    if [[ ! -t 0 ]]; then
        die "this installer needs an interactive terminal"
    fi
    printf '%s' "$message" >&2
    read -r reply
    printf '%s\n' "$reply"
}

ask_game_dir() {
    local entered
    entered=$(prompt "  CS:GO folder: ")
    [[ -n "$entered" ]] || die "no game folder given"
    GAME_DIR="$entered"
}

choose_action() {
    local choice
    while true; do
        printf '\n'
        printf '  %s1%s  Full install   %sDownload and install the full client%s\n' "$C_BOLD" "$C_RESET" "$C_DIM" "$C_RESET"
        printf '  %s2%s  Update         %sDownload the smaller update package%s\n' "$C_BOLD" "$C_RESET" "$C_DIM" "$C_RESET"
        printf '  %s3%s  Uninstall      %sRemove GR Client and restore backups%s\n' "$C_BOLD" "$C_RESET" "$C_DIM" "$C_RESET"
        printf '  %s4%s  Exit\n' "$C_BOLD" "$C_RESET"
        printf '\n'
        choice=$(prompt "  Choose an option: ")
        case "$choice" in
            1) INSTALL_MODE="full"; COMMAND="install"; return 0 ;;
            2) INSTALL_MODE="patch"; COMMAND="install"; return 0 ;;
            3) COMMAND="uninstall"; return 0 ;;
            4) COMMAND="exit"; return 0 ;;
            *) warn "Enter 1, 2, 3, or 4." ;;
        esac
    done
}

confirm_uninstall() {
    local answer
    printf '\n'
    answer=$(prompt "  Uninstall GR Client from this folder? [y/N] ")
    case "$answer" in
        y|Y|yes|YES) return 0 ;;
        *)
            printf '\n'
            info "  Uninstall cancelled."
            exit 0
            ;;
    esac
}

require_tools() {
    need_cmd bash
    need_cmd curl
    need_cmd unzip
    need_cmd python3
    need_cmd find
    need_cmd mktemp
    need_cmd df
}

steam_roots() {
    local home="${HOME}"
    local xdg_data="${XDG_DATA_HOME:-$home/.local/share}"
    local roots=(
        "${STEAM_DIR:-}"
        "$home/.steam/steam"
        "$home/.steam/root"
        "$home/.local/share/Steam"
        "$xdg_data/Steam"
        "$home/.var/app/com.valvesoftware.Steam/.local/share/Steam"
        "$home/.var/app/com.valvesoftware.Steam/data/Steam"
        "$home/snap/steam/common/.local/share/Steam"
        "$home/.steam/debian-installation"
    )
    local root
    for root in "${roots[@]}"; do
        if [[ -n "$root" && -d "$root" ]]; then
            printf '%s\n' "$root"
        fi
    done
    return 0
}

detect_game_dir() {
    python3 - "$1" <<'PY'
import os, re, sys
from pathlib import Path

explicit = sys.argv[1].strip()
home = Path.home()

def looks_like_csgo(path: Path) -> bool:
    return path.is_dir() and (path / "csgo").is_dir() and (
        (path / "csgo_linux64").exists() or (path / "csgo.sh").exists()
    )

def add_unique(items, value):
    value = str(Path(value).expanduser())
    if value not in items:
        items.append(value)

roots = []
if explicit:
    path = Path(explicit).expanduser()
    if looks_like_csgo(path):
        print(path.resolve())
        raise SystemExit(0)
    raise SystemExit(f"not a CS:GO folder: {path}")

candidates = []
for raw in os.environ.get("GR_STEAM_ROOTS", "").splitlines():
    if raw.strip():
        add_unique(candidates, raw.strip())

libraries = []
for root in candidates:
    root_path = Path(root)
    add_unique(libraries, root_path)
    vdf = root_path / "steamapps" / "libraryfolders.vdf"
    if not vdf.is_file():
        continue
    text = vdf.read_text(errors="replace")
    for match in re.finditer(r'"path"\s+"([^"]+)"', text):
        add_unique(libraries, match.group(1).replace("\\\\", "/"))

found = []
for library in libraries:
    library_path = Path(library)
    steamapps = library_path / "steamapps"
    manifest = steamapps / "appmanifest_4465480.acf"
    install_names = ["csgo legacy", "Counter-Strike Global Offensive"]
    if manifest.is_file():
        text = manifest.read_text(errors="replace")
        match = re.search(r'"installdir"\s+"([^"]+)"', text)
        if match:
            install_names.insert(0, match.group(1))
    for name in install_names:
        game = steamapps / "common" / name
        if looks_like_csgo(game):
            resolved = str(game.resolve())
            if resolved not in found:
                found.append(resolved)

if not found:
    raise SystemExit("could not find a native Linux CS:GO install")

print(found[0])
if len(found) > 1:
    print("other installs:", file=sys.stderr)
    for path in found[1:]:
        print(f"  {path}", file=sys.stderr)
PY
}

resolve_game_dir() {
    local roots
    roots=$(steam_roots || true)
    if [[ -n "$GAME_DIR" ]]; then
        local requested="$GAME_DIR"
        GAME_DIR=$(detect_game_dir "$requested") || die "not a CS:GO folder: $requested"
    else
        if ! GAME_DIR=$(GR_STEAM_ROOTS="$roots" detect_game_dir ""); then
            warn "CS:GO was not found automatically."
            ask_game_dir
            local requested="$GAME_DIR"
            GAME_DIR=$(detect_game_dir "$requested") || die "not a CS:GO folder: $requested"
        fi
    fi
    GAME_DIR=$(cd "$GAME_DIR" && pwd)
    [[ -w "$GAME_DIR" ]] || die "game folder is not writable: $GAME_DIR"
}

state_dir() {
    printf '%s\n' "$GAME_DIR/$STATE_DIR_NAME"
}

backup_dir() {
    printf '%s\n' "$(state_dir)/backup"
}

state_file() {
    printf '%s\n' "$(state_dir)/state.json"
}

download() {
    local url="$1"
    local dest="$2"
    step "Downloading $(basename "$dest")"
    curl --fail --location --progress-bar --user-agent "$USER_AGENT" --output "$dest" "$url"
}

fetch_client_release() {
    python3 - "$CLIENT_API" "$INSTALL_MODE" <<'PY'
import json, sys, urllib.request

api, mode = sys.argv[1], sys.argv[2]
req = urllib.request.Request(
    api,
    headers={
        "User-Agent": "GRLinuxInstaller/1.0",
        "Accept": "application/vnd.github+json",
    },
)
with urllib.request.urlopen(req) as response:
    release = json.load(response)

token = "-full-windows-latest" if mode == "full" else "-patch-windows-latest"
asset = None
for item in release.get("assets") or []:
    name = item.get("name") or ""
    if name.lower().endswith(".zip") and token in name.lower() and "windows" in name.lower():
        asset = item
        break

if asset is None:
    label = "full" if mode == "full" else "update"
    raise SystemExit(f"latest GR Client release is missing a {label} zip")

print(release.get("tag_name") or "")
print(asset["browser_download_url"])
print(asset.get("name") or "client.zip")
print(asset.get("size") or 0)
PY
}

skip_client_entry() {
    local rel="$1"
    case "$rel" in
        *.exe|*.dll|*.EXE|*.DLL) return 0 ;;
        sdk_content|sdk_content/*|sdk_tools|sdk_tools/*) return 0 ;;
        bin|bin/*) return 0 ;;
        csgo.exe) return 0 ;;
    esac
    return 1
}

ensure_dir() {
    local dir="$1"
    [[ -d "$dir" ]] && return 0
    mkdir -p "$dir"
    CREATED_DIRS+=("$dir")
}

backup_existing() {
    local rel="$1"
    local dest="$GAME_DIR/$rel"
    local backup
    backup="$(backup_dir)/$rel"
    if [[ -e "$dest" && ! -e "$backup" ]]; then
        mkdir -p "$(dirname "$backup")"
        cp -a "$dest" "$backup"
        BACKED_UP+=("$rel")
    fi
}

install_file() {
    local src="$1"
    local rel="$2"
    local dest="$GAME_DIR/$rel"
    ensure_dir "$(dirname "$dest")"
    backup_existing "$rel"
    cp -a "$src" "$dest"
    INSTALLED_FILES+=("$rel")
}

copy_tree_filtered() {
    local src_root="$1"
    local file rel
    while IFS= read -r -d '' file; do
        rel="${file#"$src_root"/}"
        if skip_client_entry "$rel"; then
            continue
        fi
        install_file "$file" "$rel"
    done < <(find "$src_root" -type f -print0)
}

check_disk_space() {
    local need_kb="$1"
    local avail_kb
    avail_kb=$(df -Pk "$GAME_DIR" | awk 'NR==2 {print $4}')
    if [[ "$avail_kb" -lt "$need_kb" ]]; then
        die "not enough free space in $GAME_DIR"
    fi
    avail_kb=$(df -Pk "${TMPDIR:-/tmp}" | awk 'NR==2 {print $4}')
    if [[ "$avail_kb" -lt "$need_kb" ]]; then
        die "not enough free space in ${TMPDIR:-/tmp}"
    fi
}

write_state() {
    local tag="$1"
    python3 - "$(state_file)" "$tag" "$INSTALL_MODE" "$GAME_DIR" <<'PY'
import json, os, sys
from datetime import datetime, timezone
from pathlib import Path

state_path, tag, mode, game_dir = sys.argv[1:5]
installed = [line for line in os.environ.get("GR_INSTALLED_FILES", "").splitlines() if line]
created = [line for line in os.environ.get("GR_CREATED_DIRS", "").splitlines() if line]
backed = [line for line in os.environ.get("GR_BACKED_UP", "").splitlines() if line]

previous = {}
path = Path(state_path)
if path.is_file():
    previous = json.loads(path.read_text())

def merge(old, new):
    seen = []
    for item in list(old or []) + list(new or []):
        if item not in seen:
            seen.append(item)
    return seen

state = {
    "release_tag": tag,
    "mode": mode,
    "installed_at_utc": datetime.now(timezone.utc).isoformat(),
    "game_dir": game_dir,
    "installed_files": merge(previous.get("installed_files"), installed),
    "created_directories": merge(previous.get("created_directories"), created),
    "backed_up_files": merge(previous.get("backed_up_files"), backed),
}
path.parent.mkdir(parents=True, exist_ok=True)
path.write_text(json.dumps(state, indent=2) + "\n")
PY
}

load_state_field() {
    python3 - "$(state_file)" "$1" <<'PY'
import json, sys
from pathlib import Path
path = Path(sys.argv[1])
field = sys.argv[2]
if not path.is_file():
    raise SystemExit(1)
state = json.loads(path.read_text())
value = state.get(field) or []
if isinstance(value, list):
    for item in value:
        print(item)
else:
    print(value)
PY
}

install_panorama() {
    [[ -f "$PANORAMA_ZIP" ]] || die "missing $PANORAMA_ZIP"
    local extract="$TEMP_DIR/panorama"
    mkdir -p "$extract"
    unzip -q "$PANORAMA_ZIP" -d "$extract"
    [[ -f "$extract/panorama_client.so" ]] || die "linux64.zip is missing panorama_client.so"
    [[ -f "$extract/panorama_gl_client.so" ]] || die "linux64.zip is missing panorama_gl_client.so"
    install_file "$extract/panorama_client.so" "bin/linux64/panorama_client.so"
    install_file "$extract/panorama_gl_client.so" "bin/linux64/panorama_gl_client.so"
    chmod +x "$GAME_DIR/bin/linux64/panorama_client.so" "$GAME_DIR/bin/linux64/panorama_gl_client.so"
}

install_csgo_gc() {
    local zip="$TEMP_DIR/csgo_gc.zip"
    local extract="$TEMP_DIR/csgo_gc"
    download "$CSGO_GC_ZIP_URL" "$zip"
    mkdir -p "$extract"
    unzip -q "$zip" -d "$extract"
    [[ -f "$extract/csgo_linux64" ]] || die "csgo_gc zip is missing csgo_linux64"
    install_file "$extract/csgo_linux64" "csgo_linux64"
    chmod +x "$GAME_DIR/csgo_linux64"
    if [[ -f "$extract/srcds_linux" ]]; then
        install_file "$extract/srcds_linux" "srcds_linux"
        chmod +x "$GAME_DIR/srcds_linux"
    fi
    local name
    for name in config.txt items_extra.txt price_sheet.txt inventory.txt; do
        if [[ -f "$extract/csgo_gc/$name" && ! -f "$GAME_DIR/csgo_gc/$name" ]]; then
            install_file "$extract/csgo_gc/$name" "csgo_gc/$name"
        fi
    done
}

run_install() {
    local release_info tag url asset_name asset_size
    local client_zip extract_dir need_kb

    [[ -f "$PANORAMA_ZIP" ]] || die "missing $PANORAMA_ZIP"
    resolve_game_dir

    if [[ "$INSTALL_MODE" == "patch" && ! -f "$(state_file)" ]]; then
        warn "No previous install found, using a full install."
        INSTALL_MODE="full"
    fi

    release_info=$(fetch_client_release)
    tag=$(printf '%s\n' "$release_info" | sed -n '1p')
    url=$(printf '%s\n' "$release_info" | sed -n '2p')
    asset_name=$(printf '%s\n' "$release_info" | sed -n '3p')
    asset_size=$(printf '%s\n' "$release_info" | sed -n '4p')
    [[ -n "$tag" && -n "$url" ]] || die "could not read the latest GR Client release"

    need_kb=$(( (asset_size / 1024) * 3 + 512000 ))
    check_disk_space "$need_kb"

    TEMP_DIR=$(mktemp -d "${TMPDIR:-/tmp}/gr-linux-installer.XXXXXX")
    client_zip="$TEMP_DIR/$asset_name"
    extract_dir="$TEMP_DIR/client"

    printf '\n'
    step "Latest release: $tag"
    download "$url" "$client_zip"
    mkdir -p "$extract_dir"
    step "Extracting client files"
    unzip -q "$client_zip" -d "$extract_dir"

    INSTALLED_FILES=()
    CREATED_DIRS=()
    BACKED_UP=()
    mkdir -p "$(state_dir)" "$(backup_dir)"

    step "Installing client files"
    copy_tree_filtered "$extract_dir"
    step "Installing patched panorama libraries"
    install_panorama
    step "Installing patched launcher"
    install_csgo_gc

    GR_INSTALLED_FILES=$(printf '%s\n' "${INSTALLED_FILES[@]}")
    GR_CREATED_DIRS=$(printf '%s\n' "${CREATED_DIRS[@]}")
    GR_BACKED_UP=$(printf '%s\n' "${BACKED_UP[@]}")
    export GR_INSTALLED_FILES GR_CREATED_DIRS GR_BACKED_UP
    write_state "$tag"

    printf '\n'
    ok "Installed GR Client $tag"
    info "  Launch CS:GO from Steam."
    printf '\n'
}

run_uninstall() {
    resolve_game_dir
    [[ -f "$(state_file)" ]] || die "no Linux install state found in $GAME_DIR"

    local rel dest backup
    printf '\n'
    step "Removing GR Client"

    while IFS= read -r rel; do
        [[ -n "$rel" ]] || continue
        dest="$GAME_DIR/$rel"
        backup="$(backup_dir)/$rel"
        if [[ -e "$backup" ]]; then
            mkdir -p "$(dirname "$dest")"
            rm -f "$dest"
            cp -a "$backup" "$dest"
        elif [[ -e "$dest" ]]; then
            rm -f "$dest"
        fi
    done < <(load_state_field installed_files)

    while IFS= read -r rel; do
        [[ -n "$rel" ]] || continue
        dest="$GAME_DIR/$rel"
        backup="$(backup_dir)/$rel"
        if [[ -e "$backup" && ! -e "$dest" ]]; then
            mkdir -p "$(dirname "$dest")"
            cp -a "$backup" "$dest"
        fi
    done < <(load_state_field backed_up_files)

    while IFS= read -r dest; do
        [[ -n "$dest" && -d "$dest" ]] || continue
        rmdir "$dest" 2>/dev/null || true
    done < <(python3 - "$(state_file)" <<'PY'
import json, sys
from pathlib import Path
state = json.loads(Path(sys.argv[1]).read_text())
dirs = state.get("created_directories") or []
for path in sorted(dirs, key=len, reverse=True):
    print(path)
PY
)

    rm -rf "$(state_dir)"
    printf '\n'
    ok "Uninstall finished."
    printf '\n'
}

main() {
    setup_ui
    parse_args "$@"
    require_tools
    print_header
    resolve_game_dir
    print_game_folder
    choose_action
    case "$COMMAND" in
        install) run_install ;;
        uninstall)
            confirm_uninstall
            run_uninstall
            ;;
        exit)
            printf '\n'
            info "  Nothing changed."
            printf '\n'
            ;;
        *) die "unknown command: $COMMAND" ;;
    esac
}

main "$@"
