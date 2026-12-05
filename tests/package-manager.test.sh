#!/usr/bin/env bash
# Installs, switches to and removes a real PHP with this machine's package
# manager (brew, apt or dnf). It really installs and uninstalls packages, so
# run it only on a throwaway machine such as CI.
#   bash tests/package-manager.test.sh 8.3

set -u
branch=${1:?usage: bash tests/package-manager.test.sh <x.y>}
here=$(cd "$(dirname "$0")/.." && pwd)
fail() { printf 'FAIL: %s\n' "$1" >&2; exit 1; }

export PHP_SWITCH_HOME="$HOME/.php-switch-test"
PATH="$PHP_SWITCH_HOME/current/bin:$PATH"
. "$here/php-switch.sh" < /dev/null

install-php -l || fail 'install-php -l'

# < <(yes) answers the package manager's prompts and, unlike a pipe, keeps the
# function in this shell so its PATH change sticks
install-php "$branch" -p < <(yes) || fail "install-php $branch -p"
[ "$(php -r 'echo PHP_MAJOR_VERSION, ".", PHP_MINOR_VERSION;')" = "$branch" ] ||
    fail "php is not $branch: $(command -v php)"
[ "$(readlink "$PHP_SWITCH_HOME/current")" = "versions/$branch" ] || fail "$branch is not the default"
php -m | grep -qi '^mbstring$' || fail 'mbstring is missing'
switch-php -l

remove-php "$branch" -y -f < <(yes) || fail "remove-php $branch"
[ ! -e "$PHP_SWITCH_HOME/versions/$branch" ] || fail "versions/$branch is still there"
case $(command -v php) in "$PHP_SWITCH_HOME"/*) fail 'this shell still uses the removed PHP' ;; esac

printf 'PASS: installed, switched to and removed PHP %s\n' "$branch"
