# shellcheck shell=bash
# ===========================================================================
#  php-switch - switch between PHP versions on Linux and macOS (bash, zsh)
#  https://github.com/samiulislamsharan/php-switch
#
#  install.sh puts this file in ~/.php-switch and loads it from your shell
#  startup file. It finds PHP from Homebrew, apt (Ubuntu/Debian), Remi
#  (Fedora/RHEL) and Alpine, and links each version into
#  ~/.php-switch/versions/<x.y>/bin so they all switch the same way.
#
#    switch-php                 pick a version from a list
#    switch-php 8.3             switch this terminal to PHP 8.3
#    switch-php 8.3 -p          ...and make it the default for new terminals
#    switch-php -l              show installed versions and which one is active
#    install-php 8.4            install PHP 8.4 with Homebrew, apt or dnf
#    install-php -l             show versions you can install
#    remove-php 8.1             uninstall a version
#    php-switch update          get the latest php-switch
#    php-switch uninstall       remove php-switch
# ===========================================================================

PHP_SWITCH_HOME="${PHP_SWITCH_HOME:-$HOME/.php-switch}"
PHP_SWITCH_REPO='https://github.com/samiulislamsharan/php-switch/releases/latest/download'

# Every function starts with `emulate -L sh` under zsh, so the same code runs
# in bash and zsh (word splitting, no "no matches found" errors on globs).

# ---------------------------------------------------------------------------
#  Output
# ---------------------------------------------------------------------------

_phps_say() { # $1 = ANSI color, $2 = text
    if [ -t 1 ]; then printf '\033[%sm%s\033[0m\n' "$1" "$2"; else printf '%s\n' "$2"; fi
}
_phps_ok()   { _phps_say 32 "$*"; }
_phps_note() { _phps_say 90 "$*"; }
_phps_warn() { _phps_say 33 "$*" >&2; }
_phps_err()  { _phps_say 31 "$*" >&2; }

_phps_help() {
    cat <<'EOF'
php-switch: switch between PHP versions on Linux and macOS

  switch-php                 pick a version from a list
  switch-php 8.3             use the newest installed 8.3.x in this terminal
  switch-php 8.3 -p          ...and make it the default for new terminals
  switch-php -l              show installed versions and which one is active
  install-php 8.4            install PHP 8.4 (Homebrew, apt or dnf)
  install-php 8.4 -u         install, then use it in this terminal
  install-php 8.4 -p         install and make it the default
  install-php -l             show versions you can install
  remove-php 8.1             uninstall a version (asks first; -y skips that)
  php-switch update          get the latest php-switch
  php-switch uninstall       remove php-switch (your PHP versions stay)

Long options work too: --persist, --list, --use, --yes, --force.
https://github.com/samiulislamsharan/php-switch
EOF
}

# ---------------------------------------------------------------------------
#  Finding PHP
# ---------------------------------------------------------------------------

_phps_real() { readlink -f "$1" 2>/dev/null || printf '%s\n' "$1"; }

_phps_sudo() {
    if [ "$(id -u)" -eq 0 ]; then "$@"; else sudo "$@"; fi
}

# Links a PHP binary into versions/<x.y>/bin, with phpize and php-config.
# The first install found for a branch wins; folders you made are never touched.
_phps_add() { # $1 = php binary, $2 = where it came from (brew, apt, dnf, apk, system)
    [ -n "${ZSH_VERSION-}" ] && emulate -L sh
    local branch dir bin_dir suffix tool
    [ -x "$1" ] || return 0
    branch=$("$1" -r 'echo PHP_MAJOR_VERSION, ".", PHP_MINOR_VERSION;' 2>/dev/null) || return 0
    case $branch in [0-9]*.[0-9]*) ;; *) return 0 ;; esac
    dir="$PHP_SWITCH_HOME/versions/$branch"
    [ -e "$dir/bin/php" ] && return 0
    [ -d "$dir" ] && [ ! -f "$dir/.source" ] && return 0
    mkdir -p "$dir/bin" || return 0
    rm -f "$dir"/bin/*
    bin_dir=${1%/*}
    suffix=${1##*/php}   # "8.3" for /usr/bin/php8.3, "" for .../bin/php
    ln -s "$1" "$dir/bin/php"
    for tool in phpize php-config; do
        [ -x "$bin_dir/$tool$suffix" ] && ln -s "$bin_dir/$tool$suffix" "$dir/bin/$tool"
    done
    printf '%s\n' "$2" > "$dir/.source"
}

_phps_detect() {
    [ -n "${ZSH_VERSION-}" ] && emulate -L sh
    local prefix bin src=system
    # Homebrew: php@8.3 and php (the newest) from homebrew/core or shivammathur/php
    for prefix in "${HOMEBREW_PREFIX-}" /opt/homebrew /usr/local /home/linuxbrew/.linuxbrew; do
        [ -n "$prefix" ] || continue
        for bin in "$prefix"/opt/php@*/bin/php "$prefix"/opt/php/bin/php; do _phps_add "$bin" brew; done
    done
    # Remi (Fedora, RHEL)
    for bin in /opt/remi/php*/root/usr/bin/php; do _phps_add "$bin" dnf; done
    # php8.3 (Ubuntu/Debian, ondrej/sury) or php83 (Alpine, Remi)
    if command -v dpkg >/dev/null 2>&1; then src=apt
    elif command -v apk >/dev/null 2>&1; then src=apk
    elif command -v dnf >/dev/null 2>&1; then src=dnf
    fi
    for bin in /usr/bin/php[0-9]*; do _phps_add "$bin" "$src"; done
    _phps_add /usr/bin/php system
}

# Prints "version|name|folder" for each installed PHP, newest first.
_phps_installs() {
    [ -n "${ZSH_VERSION-}" ] && emulate -L sh
    local d v
    _phps_detect
    for d in "$PHP_SWITCH_HOME"/versions/*; do
        [ -d "$d" ] || continue
        if [ ! -e "$d/bin/php" ]; then
            # Its package was uninstalled: drop the links php-switch made
            [ -f "$d/.source" ] && rm -rf "$d"
            continue
        fi
        v=$("$d/bin/php" -r 'echo PHP_VERSION;' 2>/dev/null) || continue
        printf '%s|%s|%s\n' "$v" "${d##*/}" "$d"
    done | sort -t . -k1,1nr -k2,2nr -k3,3nr
}

# Filters installs on stdin: "8.3" matches 8.3.x, "8" matches 8.x, or a folder name.
_phps_match() { # $1 = version or folder name
    [ -n "${ZSH_VERSION-}" ] && emulate -L sh
    local want=${1#php} v name dir
    want=${want#-}; want=${want#v}
    while IFS='|' read -r v name dir; do
        case $v in
            "$want" | "$want".*) printf '%s|%s|%s\n' "$v" "$name" "$dir" ;;
            *) [ "$name" = "$1" ] && printf '%s|%s|%s\n' "$v" "$name" "$dir" ;;
        esac
    done
}

# The folder name new terminals use, or nothing if no default is set.
_phps_default() {
    [ -e "$PHP_SWITCH_HOME/current/bin/php" ] || return 0
    readlink "$PHP_SWITCH_HOME/current" | sed 's#.*/##'
}

_phps_label() { # $1 = "version|name|folder", $2 = real path of this terminal's php, $3 = default name
    [ -n "${ZSH_VERSION-}" ] && emulate -L sh
    local v=${1%%|*} rest=${1#*|} name dir where tags=
    name=${rest%%|*}; dir=${rest#*|}
    where=$(readlink "$dir/bin/php" 2>/dev/null) || where=$dir
    [ "$(_phps_real "$dir/bin/php")" = "$2" ] && tags='this terminal'
    [ "$name" = "$3" ] && tags="${tags:+$tags, }default"
    printf '%-10s %s%s\n' "$v" "$where" "${tags:+   ($tags)}"
}

_phps_labels() { # $1 = installs
    [ -n "${ZSH_VERSION-}" ] && emulate -L sh
    local line active default
    active=$(command -v php 2>/dev/null) && active=$(_phps_real "$active")
    default=$(_phps_default)
    printf '%s\n' "$1" | while IFS= read -r line; do _phps_label "$line" "$active" "$default"; done
}

# Shows a numbered list on stderr and prints the number picked.
_phps_choose() { # $1 = title, $2 = labels, one per line
    [ -n "${ZSH_VERSION-}" ] && emulate -L sh
    local count answer
    count=$(printf '%s\n' "$2" | wc -l | tr -d ' ')
    printf '%s\n' "$1" >&2
    printf '%s\n' "$2" | awk '{ printf "  %2d) %s\n", NR, $0 }' >&2
    while :; do
        printf 'Choose (1-%s, Enter = cancel): ' "$count" >&2
        IFS= read -r answer || return 1
        case $answer in
            '' | q) return 1 ;;
            *[!0-9]*) ;;
            *) if [ "$answer" -ge 1 ] && [ "$answer" -le "$count" ]; then printf '%s\n' "$answer"; return 0; fi ;;
        esac
        printf '  Please type a number from 1 to %s.\n' "$count" >&2
    done
}

_phps_status() { # $1 = installs
    [ -n "${ZSH_VERSION-}" ] && emulate -L sh
    local active default
    active=$(command -v php 2>/dev/null) || active='(no php on PATH)'
    default=$(_phps_default)
    printf '\n  This terminal:  %s\n' "$active"
    if [ -n "$default" ]; then
        printf '  New terminals:  %s\n\n' "$PHP_SWITCH_HOME/versions/$default/bin/php"
    else
        printf '  New terminals:  whichever php your PATH finds (no default set; use switch-php <version> -p)\n\n'
    fi
    _phps_labels "$1" | sed 's/^/    /'
    printf '\n'
}

# Puts $1 first on PATH (if given) and drops other php-switch versions from it.
_phps_use() {
    [ -n "${ZSH_VERSION-}" ] && emulate -L sh
    local entry rest= IFS=:
    for entry in $PATH; do
        case $entry in
            '' | "$PHP_SWITCH_HOME"/versions/*) ;;
            *) rest="${rest:+$rest:}$entry" ;;
        esac
    done
    if [ -n "$1" ]; then PATH="$1${rest:+:$rest}"; else PATH=$rest; fi
    export PATH
    hash -r 2>/dev/null
}

# ---------------------------------------------------------------------------
#  switch-php
# ---------------------------------------------------------------------------

switch-php() {
    [ -n "${ZSH_VERSION-}" ] && emulate -L sh
    local want= persist= list= arg installs target n v rest name dir ini
    for arg in "$@"; do
        case $arg in
            -p | --persist | -Persist | -g | --global | -Global) persist=1 ;;
            -l | --list | -List) list=1 ;;
            -h | --help) _phps_help; return 0 ;;
            -*) _phps_err "Unknown option: $arg (see switch-php --help)"; return 2 ;;
            *) want=$arg ;;
        esac
    done

    installs=$(_phps_installs)
    if [ -z "$installs" ]; then
        _phps_err "No PHP versions found. Install one with: install-php 8.4"
        return 1
    fi

    if [ -n "$list" ] || { [ -z "$want" ] && [ ! -t 0 ]; }; then
        _phps_status "$installs"
        return 0
    fi

    if [ -n "$want" ]; then
        target=$(printf '%s\n' "$installs" | _phps_match "$want" | head -n 1)
        if [ -z "$target" ]; then
            _phps_err "PHP $want isn't installed. Installed: $(printf '%s\n' "$installs" | cut -d '|' -f 1 | tr '\n' ' ')"
            return 1
        fi
    else
        n=$(_phps_choose 'Installed PHP versions:' "$(_phps_labels "$installs")") || return 0
        target=$(printf '%s\n' "$installs" | sed -n "${n}p")
    fi

    v=${target%%|*}; rest=${target#*|}; name=${rest%%|*}; dir=${rest#*|}

    _phps_use "$dir/bin"
    _phps_ok "PHP $v is now active in this terminal"
    _phps_note "  $(php -v 2>/dev/null | head -n 1)"
    ini=$(php --ini 2>/dev/null | sed -n 's/^Loaded Configuration File:[[:space:]]*//p')
    if [ "$ini" = '(none)' ]; then
        _phps_warn "  No php.ini loaded. php --ini shows where PHP looks for one."
    elif [ -n "$ini" ]; then
        _phps_note "  php.ini: $ini"
    fi

    if [ -n "$persist" ]; then
        ln -sfn "versions/$name" "$PHP_SWITCH_HOME/current" || return 1
        _phps_ok "PHP $v is now the default for new terminals"
        case ":$PATH:" in
            *":$PHP_SWITCH_HOME/current/bin:"*) ;;
            *) _phps_warn "  New terminals only use it once php-switch is in your shell startup file. Run the installer again to add it." ;;
        esac
    elif [ "$name" != "$(_phps_default)" ]; then
        _phps_note "  Tip: add -p to use this version in new terminals too."
    fi
}

# ---------------------------------------------------------------------------
#  install-php
# ---------------------------------------------------------------------------

_phps_pm() {
    [ -n "${ZSH_VERSION-}" ] && emulate -L sh
    local pm
    if [ "$(uname -s)" = Darwin ]; then
        command -v brew >/dev/null 2>&1 && echo brew && return 0
        return 1
    fi
    for pm in apt-get dnf brew; do
        if command -v "$pm" >/dev/null 2>&1; then echo "${pm%-get}"; return 0; fi
    done
    return 1
}

# Prints the PHP branches the package manager can install, newest first.
_phps_available() { # $1 = package manager
    [ -n "${ZSH_VERSION-}" ] && emulate -L sh
    local tap
    case $1 in
        brew)
            brew tap shivammathur/php >/dev/null || return 1
            tap=$(brew --repository shivammathur/php) || return 1
            ls "$tap/Formula" | sed -n 's/^php@\([0-9]*\.[0-9]*\)\.rb$/\1/p'
            ;;
        apt)
            apt-cache search --names-only '^php[0-9.]*-cli$' | sed -n 's/^php\([0-9]*\.[0-9]*\)-cli .*/\1/p'
            ;;
        dnf)
            dnf -q list 'php[0-9][0-9]-php-cli' 2>/dev/null | sed -n 's/^php\([0-9]\)\([0-9]*\)-php-cli\..*/\1.\2/p'
            ;;
    esac | sort -t . -k1,1nr -k2,2nr -u
}

_phps_repo_hint() { # $1 = package manager
    case $1 in
        apt) _phps_note "  More versions: on Ubuntu run sudo add-apt-repository ppa:ondrej/php, on Debian see https://packages.sury.org/php/" ;;
        dnf) _phps_note "  More versions: add the Remi repository, see https://rpms.remirepo.net/" ;;
    esac
}

install-php() {
    [ -n "${ZSH_VERSION-}" ] && emulate -L sh
    local want= use= persist= list= arg pm branches branch n x ext
    for arg in "$@"; do
        case $arg in
            -u | --use | -Use) use=1 ;;
            -p | --persist | -Persist | -g | --global | -Global) persist=1 ;;
            -l | --list | -List) list=1 ;;
            -h | --help) _phps_help; return 0 ;;
            -*) _phps_err "Unknown option: $arg (see install-php --help)"; return 2 ;;
            *) want=$arg ;;
        esac
    done

    if ! pm=$(_phps_pm); then
        _phps_err "install-php works with Homebrew, apt (Ubuntu, Debian) and dnf (Fedora, RHEL)."
        _phps_err "Install PHP with your package manager instead; switch-php will find it."
        return 1
    fi

    branches=$(_phps_available "$pm")
    if [ -z "$branches" ]; then
        _phps_err "Couldn't get the list of PHP versions from $pm."
        _phps_repo_hint "$pm"
        return 1
    fi

    if [ -n "$list" ] || { [ -z "$want" ] && [ ! -t 0 ]; }; then
        printf 'PHP versions you can install with %s:\n' "$pm"
        printf '%s\n' "$branches" | sed 's/^/  /'
        _phps_repo_hint "$pm"
        return 0
    fi

    if [ -n "$want" ]; then
        want=${want#php}; want=${want#-}; want=${want#v}
        # Package managers carry one release per branch: 8.3.10 means "8.3"
        x=${want#*.}
        case $want in *.*.*)
            want="${want%%.*}.${x%%.*}"
            _phps_note "Package managers only carry the newest release of each branch, so this installs the newest PHP $want."
            ;;
        esac
        branch=$(printf '%s\n' "$branches" | while IFS= read -r x; do
            # The leading ( lets bash 3.2 (macOS) parse a case inside $( )
            case $x in ("$want" | "$want".*) printf '%s\n' "$x" ;; esac
        done | head -n 1)
        if [ -z "$branch" ]; then
            _phps_err "PHP $want isn't available from $pm. Available: $(printf '%s\n' "$branches" | tr '\n' ' ')"
            _phps_repo_hint "$pm"
            return 1
        fi
    else
        n=$(_phps_choose "PHP versions you can install with $pm:" "$branches") || return 0
        branch=$(printf '%s\n' "$branches" | sed -n "${n}p")
    fi

    case $pm in
        brew)
            _phps_note "Running: brew install shivammathur/php/php@$branch"
            brew install "shivammathur/php/php@$branch"
            ;;
        apt)
            # The extensions Laravel and Composer usually need
            set -- "php$branch-cli"
            for ext in curl gd intl mbstring mysql sqlite3 xml zip; do set -- "$@" "php$branch-$ext"; done
            _phps_note "Running: sudo apt-get install $*"
            _phps_sudo apt-get install "$@"
            ;;
        dnf)
            x=$(printf '%s' "$branch" | tr -d .)
            set -- "php$x-php-cli"
            for ext in gd intl mbstring mysqlnd pdo xml pecl-zip; do set -- "$@" "php$x-php-$ext"; done
            _phps_note "Running: sudo dnf install $*"
            _phps_sudo dnf install "$@"
            ;;
    esac || { _phps_err "Installing PHP $branch failed."; return 1; }
    hash -r 2>/dev/null

    if [ -n "$use" ] || [ -n "$persist" ]; then
        switch-php "$branch" ${persist:+-p}
    else
        _phps_note "  Use it with: switch-php $branch   (add -p to make it the default)"
    fi
}

# ---------------------------------------------------------------------------
#  remove-php
# ---------------------------------------------------------------------------

remove-php() {
    [ -n "${ZSH_VERSION-}" ] && emulate -L sh
    local want= force= yes= arg installs found target n v rest name dir src where real pkgs answer
    for arg in "$@"; do
        case $arg in
            -f | --force | -Force) force=1 ;;
            -y | --yes) yes=1 ;;
            -h | --help) _phps_help; return 0 ;;
            -*) _phps_err "Unknown option: $arg (see remove-php --help)"; return 2 ;;
            *) want=$arg ;;
        esac
    done

    installs=$(_phps_installs)
    if [ -z "$installs" ]; then
        _phps_err "No PHP versions found."
        return 1
    fi

    found=$installs
    if [ -n "$want" ]; then
        found=$(printf '%s\n' "$installs" | _phps_match "$want")
        if [ -z "$found" ]; then
            _phps_err "PHP $want isn't installed. Installed: $(printf '%s\n' "$installs" | cut -d '|' -f 1 | tr '\n' ' ')"
            return 1
        fi
    fi

    if [ "$(printf '%s\n' "$found" | wc -l | tr -d ' ')" -eq 1 ]; then
        target=$found
    elif [ -t 0 ]; then
        n=$(_phps_choose 'Which PHP version do you want to remove?' "$(_phps_labels "$found")") || return 0
        target=$(printf '%s\n' "$found" | sed -n "${n}p")
    else
        _phps_err "More than one PHP $want is installed ($(printf '%s\n' "$found" | cut -d '|' -f 1 | tr '\n' ' ')). Give the full version."
        return 1
    fi

    v=${target%%|*}; rest=${target#*|}; name=${rest%%|*}; dir=${rest#*|}
    src=$(cat "$dir/.source" 2>/dev/null)
    where=$(readlink "$dir/bin/php" 2>/dev/null) || where=$dir

    if [ "$name" = "$(_phps_default)" ] && [ -z "$force" ]; then
        _phps_err "PHP $v is the default for new terminals. Make another version the default first (switch-php <version> -p), or add -f."
        return 1
    fi

    case $src in
        apk | system)
            _phps_err "PHP $v ($where) came from your system's package manager. Remove it with that."
            return 1
            ;;
    esac

    if [ -z "$yes" ]; then
        printf 'Remove PHP %s (%s)? [y/N] ' "$v" "$where"
        IFS= read -r answer
        case $answer in y | Y | yes) ;; *) return 0 ;; esac
    fi

    case $src in
        brew)
            real=$(_phps_real "$dir/bin/php")
            pkgs=$(printf '%s\n' "$real" | sed -n 's#.*/Cellar/\([^/]*\)/.*#\1#p')
            if [ -z "$pkgs" ]; then _phps_err "Couldn't tell which Homebrew formula $real belongs to."; return 1; fi
            _phps_note "Running: brew uninstall $pkgs"
            brew uninstall "$pkgs"
            ;;
        apt)
            pkgs=$(dpkg-query -W -f '${Package} ${Status}\n' "php$name*" 2>/dev/null | awk '$NF == "installed" { print $1 }')
            if [ -z "$pkgs" ]; then _phps_err "No installed php$name packages found."; return 1; fi
            set -- $pkgs
            _phps_note "Running: sudo apt-get remove $*"
            _phps_sudo apt-get remove "$@"
            ;;
        dnf)
            n=$(printf '%s' "$name" | tr -d .)
            _phps_note "Running: sudo dnf remove php$n-*"
            _phps_sudo dnf remove "php$n-*"
            ;;
        *)  # A folder you put in versions/ yourself
            rm -rf "$dir"
            ;;
    esac || { _phps_err "Removing PHP $v failed."; return 1; }

    if [ -e "$dir/bin/php" ]; then
        _phps_warn "PHP $v is still there ($where)."
        return 1
    fi
    rm -rf "$dir"
    _phps_ok "Removed PHP $v"

    case ":$PATH:" in
        *":$dir/bin:"*)
            _phps_use ''
            _phps_warn "  This terminal was using it. Run switch-php to pick another version."
            ;;
    esac
    if [ "$name" = "$(readlink "$PHP_SWITCH_HOME/current" 2>/dev/null | sed 's#.*/##')" ]; then
        rm -f "$PHP_SWITCH_HOME/current"
        _phps_warn "  That was your default PHP. Set a new one with: switch-php <version> -p"
    fi
}

# ---------------------------------------------------------------------------
#  Update and uninstall
# ---------------------------------------------------------------------------

php-switch() {
    [ -n "${ZSH_VERSION-}" ] && emulate -L sh
    local rc d
    case ${1-} in
        update)
            if command -v curl >/dev/null 2>&1; then
                curl -fsSL "$PHP_SWITCH_REPO/install.sh" | sh
            else
                wget -qO- "$PHP_SWITCH_REPO/install.sh" | sh
            fi
            ;;
        uninstall)
            for rc in "$HOME/.bashrc" "$HOME/.bash_profile" "$HOME/.zshrc"; do
                grep -q '^# >>> php-switch >>>' "$rc" 2>/dev/null || continue
                awk '/^# >>> php-switch >>>/ { skip = 1 } !skip { print } /^# <<< php-switch <<</ { skip = 0 }' "$rc" > "$rc.php-switch.tmp" &&
                    cat "$rc.php-switch.tmp" > "$rc" && rm -f "$rc.php-switch.tmp" &&
                    printf 'Removed from %s\n' "$rc"
            done
            for d in "$PHP_SWITCH_HOME"/versions/*; do
                [ -f "$d/.source" ] && rm -rf "$d"
            done
            rm -f "$PHP_SWITCH_HOME/current" "$PHP_SWITCH_HOME/php-switch.sh"
            rmdir "$PHP_SWITCH_HOME/versions" "$PHP_SWITCH_HOME" 2>/dev/null
            [ -d "$PHP_SWITCH_HOME/versions" ] && printf 'Kept the folders you added in %s\n' "$PHP_SWITCH_HOME/versions"
            _phps_use ''
            _phps_ok 'php-switch is uninstalled. Your PHP versions were not touched. Open a new terminal to finish.'
            ;;
        *) _phps_help ;;
    esac
}

# ---------------------------------------------------------------------------
#  Tab completion: switch-php <Tab> and remove-php <Tab> list installed versions
# ---------------------------------------------------------------------------

_phps_names() { ls "$PHP_SWITCH_HOME/versions" 2>/dev/null; }

if [ -n "${ZSH_VERSION-}" ]; then
    _phps_zsh_complete() { compadd -- $(_phps_names); }
    if whence compdef >/dev/null 2>&1; then compdef _phps_zsh_complete switch-php remove-php; fi
elif [ -n "${BASH_VERSION-}" ]; then
    _phps_bash_complete() { COMPREPLY=($(compgen -W "$(_phps_names)" -- "${COMP_WORDS[COMP_CWORD]}")); }
    complete -F _phps_bash_complete switch-php remove-php
fi
