#!/bin/sh
# Installs arm64 and x86_64 Homebrew LuaJIT so Makefile.mac can lipo a universal utunws2.
set -eu

brew install luajit

if [ "$(uname -m)" != "arm64" ]; then
    exit 0
fi

if [ -f /usr/local/opt/luajit/lib/libluajit-5.1.a ]; then
    exit 0
fi

if [ -x /usr/local/bin/brew ]; then
    arch -x86_64 /usr/local/bin/brew install luajit
    exit 0
fi

echo "Installing x86_64 Homebrew for universal utunws2 (one-time on this runner)…" >&2
arch -x86_64 /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)" </dev/null
arch -x86_64 /usr/local/bin/brew install luajit