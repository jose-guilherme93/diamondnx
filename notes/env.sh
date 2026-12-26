#!/usr/bin/env bash
# Local devkitPro/devkitA64 switch toolchain environment (no sudo, all inside project).
# Usage: source notes/env.sh
_ENV_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export DEVKITPRO="$_ENV_DIR/tools-local/devkitpro"
export DEVKITARM="$DEVKITPRO/devkitARM"
export DEVKITPPC="$DEVKITPRO/devkitPPC"
export DEVKITA64="$DEVKITPRO/devkitA64"
export PORTLIBS_ROOT="$DEVKITPRO/portlibs"
export PORTLIBS_PREFIX="$PORTLIBS_ROOT/switch"
export PATH="$DEVKITPRO/tools/bin:$DEVKITA64/bin:$PORTLIBS_PREFIX/bin:$PATH"
unset _ENV_DIR
