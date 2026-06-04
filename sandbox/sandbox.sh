#!/usr/bin/env bash

# Check if zsh is installed on the host system
if ! command -v zsh &> /dev/null; then
    echo "Error: Zsh is required for this development environment."
    exit 1
fi


# Check if bubblewrap is installed on the host system
if ! command -v bwrap &> /dev/null; then
    echo "Error: bubblewrap is not installed."
    exit 1
fi

# Determine the absolute path of the project directory
PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Internal sandbox home (this path exists only inside the sandbox)
SANDBOX_HOME="/home/user"

# Create a temporary home for this session (isolated, destroyed on exit)
TMP_HOME="${HOME}/.bwrap/tmp_home_$$"
mkdir -p "${TMP_HOME}"

# Cleanup function
cleanup() {
    rm -rf "${TMP_HOME}"
}
trap cleanup EXIT

# Shared caches (reused across sandboxed projects)
SHARED_DENO_CACHE="${HOME}/.bwrap/deno_cache"
mkdir -p "${SHARED_DENO_CACHE}"

# Build optional binds dynamically
BWRAP_BINDS=()
[ -f "${HOME}/.zshrc" ]       && BWRAP_BINDS+=(--ro-bind "${HOME}/.zshrc" "${SANDBOX_HOME}/.zshrc")
[ -f "${HOME}/.p10k.zsh" ]    && BWRAP_BINDS+=(--ro-bind "${HOME}/.p10k.zsh" "${SANDBOX_HOME}/.p10k.zsh")
[ -f "${HOME}/.gitconfig" ]   && BWRAP_BINDS+=(--ro-bind "${HOME}/.gitconfig" "${SANDBOX_HOME}/.gitconfig")
[ -f "${HOME}/.bash_aliases" ] && BWRAP_BINDS+=(--ro-bind "${HOME}/.bash_aliases" "${SANDBOX_HOME}/.bash_aliases")
[ -d "${HOME}/.oh-my-zsh" ]   && BWRAP_BINDS+=(--ro-bind "${HOME}/.oh-my-zsh" "${SANDBOX_HOME}/.oh-my-zsh")
[ -d "${HOME}/.deno" ]        && BWRAP_BINDS+=(--ro-bind "${HOME}/.deno" "${SANDBOX_HOME}/.deno")

# History (optional but recommended so you don't lose it every session)
[ -f "${HOME}/.zsh_history" ] && BWRAP_BINDS+=(--bind "${HOME}/.zsh_history" "${SANDBOX_HOME}/.zsh_history")

# Before the bwrap command
cp -L /etc/resolv.conf "${TMP_HOME}/.resolv.conf" 2>/dev/null || true
echo "copying /etc/resolv.conf "

exec bwrap \
    --ro-bind /usr /usr \
    --ro-bind /lib /lib \
    --ro-bind /lib64 /lib64 \
    --ro-bind /bin /bin \
    --ro-bind /etc /etc \
    --bind "${TMP_HOME}/.resolv.conf" /etc/resolv.conf \
    --proc /proc \
    --dev /dev \
    --tmpfs /tmp \
    --tmpfs /var/tmp \
    --tmpfs /run \
    --bind "${PROJECT_DIR}" "${PROJECT_DIR}" \
    --bind "${HOME}/.cache" "${SANDBOX_HOME}/.cache" \
    --bind "${SHARED_DENO_CACHE}" "${SANDBOX_HOME}/.cache/deno" \
    --bind "${TMP_HOME}" "${SANDBOX_HOME}" \
    "${BWRAP_BINDS[@]}" \
    --unshare-all \
    --share-net \
    --die-with-parent \
    --setenv DENO_DIR "${SANDBOX_HOME}/.cache/deno" \
    --setenv HOME "${SANDBOX_HOME}" \
    --setenv PATH "/usr/local/bin:/usr/bin:/bin:${SANDBOX_HOME}/.deno/bin" \
    --chdir "${PROJECT_DIR}" \
    zsh -i
