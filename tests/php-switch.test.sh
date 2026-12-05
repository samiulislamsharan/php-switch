#!/usr/bin/env bash
# Tests php-switch.sh against fake Homebrew installs in a temp folder.
#   bash tests/php-switch.test.sh
#   zsh  tests/php-switch.test.sh
# Exits non-zero on the first failure.

set -u
here=$(cd "$(dirname "$0")/.." && pwd)
root=$(mktemp -d)
trap 'rm -rf "$root"' EXIT

fail() { printf 'FAIL: %s\n' "$1" >&2; exit 1; }
check() { [ "$2" = "$3" ] || fail "$1: expected [$3], got [$2]"; }

# A fake php that reports $1 as its version
fake_php() { # $1 = version, $2 = Cellar formula
    local dir="$root/brew/Cellar/$2/$1/bin" branch=${1%.*}
    mkdir -p "$dir"
    printf '#!/bin/sh\ncase "$*" in\n  *MAJOR*) printf %s ;;\n  *PHP_VERSION*) printf %s ;;\n  -v) echo "PHP %s (cli)" ;;\n  --ini) echo "Loaded Configuration File: /etc/php.ini" ;;\nesac\n' \
        "$branch" "$1" "$1" > "$dir/php"
    chmod +x "$dir/php"
    mkdir -p "$root/brew/opt"
    ln -s "../Cellar/$2/$1" "$root/brew/opt/$2"
}
fake_php 8.4.1 php
fake_php 8.3.14 php@8.3

# A fake brew that uninstalls by deleting the Cellar folder
mkdir -p "$root/bin"
printf '#!/bin/sh\necho "$@" >> "%s/brew.log"\n[ "$1" = uninstall ] && rm -rf "%s/brew/Cellar/$2" "%s/brew/opt/$2"\n' \
    "$root" "$root" "$root" > "$root/bin/brew"
chmod +x "$root/bin/brew"

export HOME="$root/home" PHP_SWITCH_HOME="$root/home/.php-switch" HOMEBREW_PREFIX="$root/brew"
mkdir -p "$HOME"
PATH="$PHP_SWITCH_HOME/current/bin:$root/bin:/usr/bin:/bin"
. "$here/php-switch.sh" < /dev/null

# Only look at the fake Homebrew, not PHP installed on this machine
_phps_detect() {
    [ -n "${ZSH_VERSION-}" ] && emulate -L sh
    local bin
    for bin in "$HOMEBREW_PREFIX"/opt/php@*/bin/php "$HOMEBREW_PREFIX"/opt/php/bin/php; do _phps_add "$bin" brew; done
}

# Finds both versions, newest first, linked by branch
check 'installs' "$(_phps_installs | cut -d '|' -f 1,2 | tr '\n' ' ')" '8.4.1|8.4 8.3.14|8.3 '
[ -L "$PHP_SWITCH_HOME/versions/8.3/bin/php" ] || fail 'versions/8.3/bin/php is not a link'

# Switching this terminal
switch-php 8.3 > /dev/null
check 'switch 8.3' "$(php -r 'echo PHP_VERSION;')" '8.3.14'
switch-php 8 > /dev/null
check 'switch 8' "$(php -r 'echo PHP_VERSION;')" '8.4.1'
switch-php php-8.3 > /dev/null
check 'switch php-8.3' "$(php -r 'echo PHP_VERSION;')" '8.3.14'
check 'one php-switch entry on PATH' "$(printf '%s\n' "$PATH" | tr ':' '\n' | grep -c versions/)" '1'
switch-php 9 2> /dev/null && fail 'switch-php 9 should fail'

# Default for new terminals
switch-php 8.4 -p > /dev/null
check 'current link' "$(readlink "$PHP_SWITCH_HOME/current")" 'versions/8.4'
check 'default' "$(_phps_default)" '8.4'
switch-php --list | grep -q '8.4.1 .*(this terminal, default)' || fail 'list should mark 8.4.1 as this terminal and default'

# remove-php: refuses the default, removes others through brew
remove-php 8.4 -y 2> /dev/null && fail 'remove-php should refuse the default'
remove-php 8.3 -y > /dev/null || fail 'remove-php 8.3 failed'
grep -q '^uninstall php@8.3$' "$root/brew.log" || fail 'brew uninstall php@8.3 was not called'
[ -e "$PHP_SWITCH_HOME/versions/8.3" ] && fail 'versions/8.3 should be gone'
check 'after remove' "$(_phps_installs | cut -d '|' -f 1 | tr '\n' ' ')" '8.4.1 '

# A folder you add yourself is listed and never relinked
mkdir -p "$PHP_SWITCH_HOME/versions/custom/bin"
cp "$root/brew/Cellar/php/8.4.1/bin/php" "$PHP_SWITCH_HOME/versions/custom/bin/php"
switch-php custom > /dev/null
check 'custom' "$(command -v php)" "$PHP_SWITCH_HOME/versions/custom/bin/php"

printf 'All tests passed (%s)\n' "${ZSH_VERSION:+zsh $ZSH_VERSION}${BASH_VERSION:+bash $BASH_VERSION}"
