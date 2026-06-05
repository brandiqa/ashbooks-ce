#!/usr/bin/env bash
# ==============================================================================
# ASHBOOKS DEVELOPMENT SANDBOX
# Uses bubblewrap (bwrap) to create an isolated development environment.
#
# Usage: cd /path/to/ashbooks && ./sandbox/shell.sh
#
# Requirements:
#   - Linux only (WSL supported, macOS not supported)
#   - zsh >= 5.8.1
#   - bubblewrap >= 0.11.2
#   - deno >= 2.8.0  (expected at ~/.deno/bin/deno)
#   - starship >= 1.25.0 (optional, expected at /usr/local/bin/starship)
# ==============================================================================

set -euo pipefail

# ==============================================================================
# 0. RESOLVE SCRIPT LOCATION
# All relative paths are anchored to the project root (one level up from
# sandbox/). The caller is expected to run: ./sandbox/shell.sh from root.
# ==============================================================================

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
SANDBOX_DIR="${SCRIPT_DIR}"

# ==============================================================================
# 1. LOAD CONFIGURATION
# ==============================================================================

CONF="${SANDBOX_DIR}/sandbox.conf"
if [[ ! -f "${CONF}" ]]; then
    echo "Error: sandbox/sandbox.conf not found." >&2
    echo "       Are you running from the project root?" >&2
    exit 1
fi
# shellcheck source=sandbox/sandbox.conf
source "${CONF}"

# ==============================================================================
# 2. PLATFORM CHECK
# ==============================================================================

if [[ "$(uname -s)" != "Linux" ]]; then
    echo "Error: This sandbox only supports Linux." >&2
    echo "       macOS is not supported. Windows users should use WSL." >&2
    exit 1
fi

# ==============================================================================
# 3. PREREQUISITE VERSION CHECKS
# ==============================================================================

# --- Helper: compare semver-style versions ---
# Returns 0 if actual >= required, 1 otherwise.
version_gte() {
    local required="$1"
    local actual="$2"
    # Feed both to sort -V and check which comes first
    printf '%s\n%s\n' "${required}" "${actual}" \
        | sort -V \
        | head -n1 \
        | grep -qx "${required}"
}

# --- zsh ---
if ! command -v zsh &>/dev/null; then
    echo "Error: zsh is not installed." >&2
    echo "       Install it with: sudo apt install zsh" >&2
    exit 1
fi
ZSH_VERSION_ACTUAL="$(zsh --version | awk '{print $2}')"
if ! version_gte "5.8.1" "${ZSH_VERSION_ACTUAL}"; then
    echo "Error: zsh >= 5.8.1 required, found ${ZSH_VERSION_ACTUAL}." >&2
    exit 1
fi

# --- bubblewrap ---
if ! command -v bwrap &>/dev/null; then
    echo "Error: bubblewrap (bwrap) is not installed." >&2
    echo "       Install it with: sudo apt install bubblewrap" >&2
    exit 1
fi
BWRAP_VERSION_ACTUAL="$(bwrap --version | awk '{print $2}')"
if ! version_gte "0.11.2" "${BWRAP_VERSION_ACTUAL}"; then
    echo "Error: bubblewrap >= 0.11.2 required, found ${BWRAP_VERSION_ACTUAL}." >&2
    exit 1
fi

# --- deno ---
DENO_BIN="${HOME}/.deno/bin/deno"
if [[ ! -x "${DENO_BIN}" ]]; then
    echo "Error: deno binary not found at ${DENO_BIN}." >&2
    echo "       Install deno from: https://deno.land" >&2
    exit 1
fi
DENO_VERSION_ACTUAL="$("${DENO_BIN}" --version | head -n1 | awk '{print $2}')"
if ! version_gte "2.8.0" "${DENO_VERSION_ACTUAL}"; then
    echo "Error: deno >= 2.8.0 required, found ${DENO_VERSION_ACTUAL}." >&2
    exit 1
fi

# --- starship (optional) ---
STARSHIP_BIN="/usr/local/bin/starship"
STARSHIP_AVAILABLE=false
if [[ -x "${STARSHIP_BIN}" ]]; then
    STARSHIP_VERSION_ACTUAL="$("${STARSHIP_BIN}" --version | head -n1 | awk '{print $2}')"
    if version_gte "1.25.0" "${STARSHIP_VERSION_ACTUAL}"; then
        STARSHIP_AVAILABLE=true
    else
        echo "Warning: starship >= 1.25.0 recommended, found ${STARSHIP_VERSION_ACTUAL}." >&2
        echo "         Falling back to basic PS1 prompt." >&2
    fi
fi

# ==============================================================================
# 4. LOCKFILE — PREVENT CONCURRENT SANDBOX INSTANCES
# ==============================================================================

LOCKFILE="${SANDBOX_DIR}/shell.lock"
touch "${LOCKFILE}"

# FD 9 is arbitrary; just needs to be unused.
exec 9>"${LOCKFILE}"
if ! flock --nonblock 9; then
    echo "Error: Another sandbox instance is already running." >&2
    echo "       If this is wrong, delete ${LOCKFILE} and retry." >&2
    exit 1
fi

# ==============================================================================
# 5. PREPARE PERSISTENT HOST DIRECTORIES
# ==============================================================================

BWRAP_BASE="${HOME}/.bwrap"
SANDBOX_HOME="${BWRAP_BASE}/home"           # maps to /home/user inside sandbox
DENO_CACHE="${SANDBOX_HOME}/.cache/deno"    # shared across projects

mkdir -p "${SANDBOX_HOME}"
mkdir -p "${DENO_CACHE}"
mkdir -p "${SANDBOX_HOME}/.deno/bin"
mkdir -p "${SANDBOX_HOME}/.config"

# ==============================================================================
# 6. GENERATE SYNTHETIC /etc/passwd AND /etc/group
# Bubblewrap preserves the real UID/GID. We provide a minimal passwd so that
# tools (zsh, git) can resolve the username instead of showing "I have no name!"
# ==============================================================================

SANDBOX_ETC="${BWRAP_BASE}/etc"
mkdir -p "${SANDBOX_ETC}"

cat > "${SANDBOX_ETC}/passwd" <<EOF
root:x:0:0:root:/root:/bin/bash
user:x:1000:1000::/home/user:/bin/zsh
EOF

cat > "${SANDBOX_ETC}/group" <<EOF
root:x:0:
user:x:1000:
EOF

# ==============================================================================
# 7. GENERATE .zshrc (FIRST RUN ONLY)
# ==============================================================================

ZSHRC="${SANDBOX_HOME}/.zshrc"

if [[ ! -f "${ZSHRC}" ]]; then
    echo "→ Generating sandbox .zshrc for the first time..."

    cat > "${ZSHRC}" <<'ZSHRC_EOF'
# ==============================================================================
# ASHBOOKS SANDBOX .zshrc — auto-generated by sandbox/shell.sh
# Edit this file to customise your sandbox shell environment.
# ==============================================================================

# --- History ---
HISTFILE=/home/user/.zsh_history
HISTSIZE=10000
SAVEHIST=10000
setopt HIST_IGNORE_DUPS
setopt SHARE_HISTORY
setopt APPEND_HISTORY

# --- Completion ---
autoload -Uz compinit && compinit

# --- Key bindings (emacs-style, standard for most terminals) ---
bindkey -e

# --- Useful options ---
setopt AUTO_CD
setopt CORRECT
setopt NO_BEEP

# --- Environment ---
export DENO_DIR="/home/user/.cache/deno"
export PATH="/home/user/.deno/bin:$PATH"

# --- Aliases file ---
[[ -f /home/user/.zsh_aliases ]] && source /home/user/.zsh_aliases

# --- Prompt ---
# Starship is initialised below if available; otherwise fall back to PS1.
ZSHRC_EOF

    if [[ "${STARSHIP_AVAILABLE}" == true ]]; then
        cat >> "${ZSHRC}" <<'STARSHIP_EOF'
# --- Starship prompt ---
export STARSHIP_CONFIG="/home/user/.config/starship.toml"
eval "$(/usr/local/bin/starship init zsh)"
STARSHIP_EOF
    else
        cat >> "${ZSHRC}" <<'PS1_EOF'
# --- Fallback PS1 prompt ---
autoload -Uz colors && colors
PS1="%F{cyan}[${PROJECT_NAME:-ashbooks}-sandbox]%f %F{blue}%3~%f %# "
PS1_EOF
    fi
fi

# ==============================================================================
# 8. MOUNT STARSHIP CONFIG FROM PROJECT (if starship available)
# ==============================================================================

SANDBOX_STARSHIP_CONF="${SANDBOX_HOME}/.config/starship.toml"
PROJECT_STARSHIP_CONF="${SANDBOX_DIR}/starship.toml"

if [[ "${STARSHIP_AVAILABLE}" == true ]]; then
    if [[ ! -f "${PROJECT_STARSHIP_CONF}" ]]; then
        echo "Warning: sandbox/starship.toml not found." >&2
        echo "         Starship will use its defaults inside the sandbox." >&2
    fi
fi

# ==============================================================================
# 9. CONDITIONAL BIND HELPER
# Appends --ro-bind or --bind args to BWRAP_ARGS only if the path exists.
# Usage:
#   bind_ro_if_exists  /host/path  /sandbox/path
#   bind_rw_if_exists  /host/path  /sandbox/path
# ==============================================================================

BWRAP_ARGS=()

bind_ro_if_exists() {
    local host_path="$1"
    local sandbox_path="$2"
    if [[ -e "${host_path}" ]]; then
        BWRAP_ARGS+=(--ro-bind "${host_path}" "${sandbox_path}")
    fi
}

bind_rw_if_exists() {
    local host_path="$1"
    local sandbox_path="$2"
    if [[ -e "${host_path}" ]]; then
        BWRAP_ARGS+=(--bind "${host_path}" "${sandbox_path}")
    fi
}

# ==============================================================================
# 10. BUILD BWRAP ARGUMENT LIST
# ==============================================================================

# --- Standard API filesystems ---
BWRAP_ARGS+=(
    --proc /proc
    --dev /dev
    --tmpfs /tmp
    --tmpfs /run
)

# --- Core system directories (read-only) ---
BWRAP_ARGS+=(
    --ro-bind /usr /usr
    --ro-bind /bin /bin
    --ro-bind /sbin /sbin
    --ro-bind /lib /lib
)

# --- /usr/lib64 and /lib64 (x86_64 dynamic linker) ---
# /lib64 on Zorin OS 17.3 is a relative symlink; bwrap cannot follow it.
# We bind /usr/lib64 directly and create the /lib64 symlink via --symlink.
if [[ -d /usr/lib64 ]]; then
    BWRAP_ARGS+=(
        --ro-bind /usr/lib64 /usr/lib64
        --symlink usr/lib64 /lib64
    )
fi

# --- Networking ---
BWRAP_ARGS+=(--share-net)

# --- /etc: whitelist only what is needed ---
BWRAP_ARGS+=(--tmpfs /etc)
bind_ro_if_exists /etc/resolv.conf      /etc/resolv.conf
bind_ro_if_exists /etc/hosts            /etc/hosts
bind_ro_if_exists /etc/hostname         /etc/hostname
bind_ro_if_exists /etc/localtime        /etc/localtime
bind_ro_if_exists /etc/ssl              /etc/ssl
bind_ro_if_exists /etc/ca-certificates  /etc/ca-certificates
bind_ro_if_exists /etc/alternatives     /etc/alternatives
bind_ro_if_exists /etc/zsh              /etc/zsh
bind_ro_if_exists /etc/os-release       /etc/os-release
# --- Locale data (required for UTF-8 prompt rendering) ---
bind_ro_if_exists /usr/lib/locale        /usr/lib/locale
bind_ro_if_exists /usr/share/locale      /usr/share/locale

# --- Terminfo (required for backspace, arrow keys, colours) ---
bind_ro_if_exists /usr/share/terminfo    /usr/share/terminfo
bind_ro_if_exists /lib/terminfo          /lib/terminfo
bind_ro_if_exists /usr/lib/terminfo      /usr/lib/terminfo

# Synthetic passwd/group (generated in step 6)
BWRAP_ARGS+=(
    --ro-bind "${SANDBOX_ETC}/passwd" /etc/passwd
    --ro-bind "${SANDBOX_ETC}/group"  /etc/group
)

# --- Sandbox home (persistent, read-write) ---
BWRAP_ARGS+=(--bind "${SANDBOX_HOME}" /home/user)

# --- Deno binary (read-only) ---
BWRAP_ARGS+=(--ro-bind "${DENO_BIN}" /home/user/.deno/bin/deno)

# --- Starship binary (read-only, if available) ---
if [[ "${STARSHIP_AVAILABLE}" == true ]]; then
    BWRAP_ARGS+=(--ro-bind "${STARSHIP_BIN}" /usr/local/bin/starship)
fi

# --- Starship config from project (read-only, if available) ---
# if [[ "${STARSHIP_AVAILABLE}" == true ]]; then
#     bind_ro_if_exists "${PROJECT_STARSHIP_CONF}" /home/user/.config/starship.toml
# fi

# LATE BINDS: Mounts that must be applied AFTER the sandbox home bind
LATE_BIND_ARGS=()
if [[ -f "${HOME}/.zsh_aliases" ]]; then
    LATE_BIND_ARGS+=(--ro-bind "${HOME}/.zsh_aliases" /home/user/.zsh_aliases)
fi
if [[ "${STARSHIP_AVAILABLE}" == true && -f "${PROJECT_STARSHIP_CONF}" ]]; then
    LATE_BIND_ARGS+=(--ro-bind "${PROJECT_STARSHIP_CONF}" /home/user/.config/starship.toml)
fi

# --- Project workspace (read-write) ---
BWRAP_ARGS+=(--bind "${PROJECT_ROOT}" "${SANDBOX_WORKSPACE}")

# ==============================================================================
# 11. LAUNCH
# ==============================================================================

echo ""
echo "  ┌─────────────────────────────────────────┐"
echo "  │  ${PROJECT_NAME} Development Sandbox           │"
echo "  │  Workspace: ${SANDBOX_WORKSPACE}                  │"
echo "  │  Type 'exit' to leave the sandbox       │"
echo "  └─────────────────────────────────────────┘"
echo ""

exec env -i bwrap \
    --proc /proc \
    --dev /dev \
    --tmpfs /tmp \
    --tmpfs /run \
    --ro-bind /usr /usr \
    --ro-bind /bin /bin \
    --ro-bind /sbin /sbin \
    --ro-bind /lib /lib \
    --ro-bind /usr/lib64 /usr/lib64 \
    --symlink usr/lib64 /lib64 \
    --share-net \
    --tmpfs /etc \
    "${BWRAP_ARGS[@]}" \
    --ro-bind "${SANDBOX_ETC}/passwd"  /etc/passwd \
    --ro-bind "${SANDBOX_ETC}/group"   /etc/group \
    --bind    "${SANDBOX_HOME}"        /home/user \
    --ro-bind "${DENO_BIN}"            /home/user/.deno/bin/deno \
    "${LATE_BIND_ARGS[@]}" \
    --bind    "${PROJECT_ROOT}"        "${SANDBOX_WORKSPACE}" \
    --chdir   "${SANDBOX_WORKSPACE}" \
    --setenv HOME         /home/user \
    --setenv USER         user \
    --setenv LOGNAME      user \
    --setenv SHELL        /bin/zsh \
    --setenv TERM         "${TERM}" \
    --setenv COLORTERM    "${COLORTERM:-truecolor}" \
    --setenv LANG         en_US.UTF-8 \
    --setenv LC_ALL       en_US.UTF-8 \
    --setenv DENO_DIR     /home/user/.cache/deno \
    --setenv PATH         /home/user/.deno/bin:/usr/local/bin:/usr/bin:/bin \
    --setenv PROJECT_NAME "${PROJECT_NAME}" \
    /bin/zsh --login
