#!/bin/sh
# php-switch installer for Linux and macOS
# https://github.com/samiulislamsharan/php-switch
#
#   curl -fsSL https://github.com/samiulislamsharan/php-switch/releases/latest/download/install.sh | sh
#
# 1. Saves php-switch.sh to ~/.php-switch
# 2. Adds a few lines to ~/.zshrc and/or ~/.bashrc (~/.bash_profile on macOS)
# 3. Lists the PHP versions it finds
#
# No sudo needed. Run it again to update php-switch.

set -u

repo='https://github.com/samiulislamsharan/php-switch/releases/latest/download'
home_dir="${PHP_SWITCH_HOME:-$HOME/.php-switch}"
script="$home_dir/php-switch.sh"

step()   { printf '\n[%s/3] %s\n' "$1" "$2"; }
detail() { printf '      %s\n' "$1"; }
fail()   { printf '      %s\n' "$1" >&2; exit 1; }

printf '\nphp-switch installer\nSwitch between PHP versions on Linux and macOS from bash or zsh.\n'

os=$(uname -s)
case $os in
    Linux | Darwin) ;;
    *) fail "This installer is for Linux and macOS. On Windows, use install.ps1 (see the README)." ;;
esac

# -- 1. Get the script --------------------------------------------------------
step 1 'Downloading php-switch'
mkdir -p "$home_dir" || fail "Couldn't create $home_dir"
tmp="$home_dir/php-switch.sh.tmp"

# Run from a clone (sh install.sh): use the copy next to it
local_copy=
case $0 in */install.sh | install.sh) local_copy="$(dirname "$0")/php-switch.sh" ;; esac

if [ -n "$local_copy" ] && [ -f "$local_copy" ]; then
    cp "$local_copy" "$tmp" || fail "Couldn't copy $local_copy"
    detail "Using the copy next to this installer: $local_copy"
elif command -v curl >/dev/null 2>&1; then
    curl -fsSL "$repo/php-switch.sh" -o "$tmp" || fail "Couldn't download $repo/php-switch.sh"
elif command -v wget >/dev/null 2>&1; then
    wget -qO "$tmp" "$repo/php-switch.sh" || fail "Couldn't download $repo/php-switch.sh"
else
    fail 'php-switch needs curl or wget to download.'
fi

if ! grep -q '^switch-php()' "$tmp"; then
    rm -f "$tmp"
    fail "The downloaded file isn't a valid php-switch.sh"
fi
mv -f "$tmp" "$script" || fail "Couldn't save $script"
detail "Saved to $script"

# -- 2. Shell startup files ---------------------------------------------------
step 2 'Adding php-switch to your shell'
# Write $HOME, not /home/you, so synced dotfiles work on other machines
case $home_dir in
    "$HOME"/*) rc_dir="\$HOME/${home_dir#"$HOME"/}" ;;
    *) rc_dir=$home_dir ;;
esac
block="# >>> php-switch >>>
case \":\$PATH:\" in *\":$rc_dir/current/bin:\"*) ;; *) export PATH=\"$rc_dir/current/bin:\$PATH\" ;; esac
[ -f \"$rc_dir/php-switch.sh\" ] && . \"$rc_dir/php-switch.sh\"
# <<< php-switch <<<"

# macOS Terminal starts bash as a login shell, which reads ~/.bash_profile
if [ "$os" = Darwin ]; then bash_rc="$HOME/.bash_profile"; else bash_rc="$HOME/.bashrc"; fi
login_shell=${SHELL##*/}
done_rc=

for rc in "$HOME/.zshrc" "$bash_rc"; do
    case $rc in
        *zshrc) want_shell=zsh ;;
        *) want_shell=bash ;;
    esac
    [ -f "$rc" ] || [ "$login_shell" = "$want_shell" ] || continue

    if grep -q '^# >>> php-switch >>>' "$rc" 2>/dev/null; then
        detail "Already in $rc"
    else
        # Don't glue the block onto a last line that has no newline
        if [ -s "$rc" ] && [ -n "$(tail -c 1 "$rc")" ]; then printf '\n' >> "$rc"; fi
        printf '%s\n' "$block" >> "$rc" || fail "Couldn't write to $rc"
        detail "Added to $rc"
    fi
    done_rc="${done_rc:-$rc}"
done

if [ -z "$done_rc" ]; then
    detail "Didn't find a bash or zsh startup file (your shell is ${login_shell:-unknown})."
    detail 'php-switch works in bash and zsh. Add these lines to your startup file:'
    printf '%s\n' "$block" | sed 's/^/        /'
fi

# -- 3. Find PHP --------------------------------------------------------------
step 3 'Finding your PHP versions'
runner=
for sh in bash zsh; do
    if command -v "$sh" >/dev/null 2>&1; then runner=$sh; break; fi
done

if [ -z "$runner" ]; then
    detail 'php-switch needs bash or zsh, and neither is installed.'
elif PHP_SWITCH_HOME="$home_dir" "$runner" -c '. "$1" && switch-php --list' php-switch "$script" < /dev/null; then
    detail 'Make one the default with: switch-php <version> -p'
else
    detail 'Install one with: install-php 8.4'
fi

printf '\nDone. Open a new terminal'
[ -n "$done_rc" ] && printf ' (or run: . %s)' "$done_rc"
printf ', then:\n\n'
printf '  switch-php            pick a PHP version\n'
printf '  switch-php 8.3 -p     use PHP 8.3 here and in new terminals\n'
printf '  install-php 8.4       install PHP 8.4\n'
printf '  php-switch help       everything else\n\n'
