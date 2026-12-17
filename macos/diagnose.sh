#!/bin/bash
# Read-only. No process arguments, environment dumps, log contents or game launches.
export LC_ALL=C
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
exec 2>/dev/null
if [[ $(uname -s) != Darwin ]]; then
    echo "This diagnostic requires macOS."
    exit 1
fi
shopt -s nocasematch
user=$(id -un)
# Keep only known structural components. Unknown directory names may be personal.
display_path() {
    local path="$1" part result="" IFS=/
    if [[ $path == "$HOME/"* ]]; then
        result='~'
        path=${path#"$HOME/"}
    fi
    while [[ -n $path ]]; do
        part=${path%%/*}
        if [[ $path == */* ]]; then path=${path#*/}; else path=; fi
        case "$part" in
            '') continue ;;
            Applications|Library|'Application Support'|Contents|MacOS|Resources|SharedSupport|Frameworks|Bottles|CrossOver|CrossOver.app|wine|wine64|wine64-preloader|wineserver|cxstart|cxrun|drive_c|ProgramData|'Program Files'|'Program Files (x86)'|'KingsIsle Entertainment'|KingsIsle|Wizard101|Wizard101.app|'Wizard101(EN)'|'Wizard101 EU'|'Wizard101 EU.app'|Pirate101|Pirate101.app|Steam|steamapps|common|bin|logs|WizardGraphicalClient.exe|Wizard101.exe|Pirate.exe|Pirate101.exe|WizardClient.log|Captains.log|revision.dat|cxbottle.conf) ;;
            *) part='<other>' ;;
        esac
        if [[ $part == "$user" || $part == "${HOME##*/}" ]]; then part='<private>'; fi
        result="$result/$part"
    done
    printf '%s\n' "$result"
}
metadata() {
    local key value
    for key in CFBundleIdentifier CFBundleExecutable; do
        value=$(/usr/libexec/PlistBuddy -c "Print :$key" "$1/Contents/Info.plist")
        if [[ $value =~ ^[a-zA-Z0-9._-]+$ && $value != *"$user"* && $value != *"${HOME##*/}"* ]]; then
            printf '  %s = %s\n' "$key" "$value"
        else
            printf '  %s unavailable or redacted\n' "$key"
        fi
    done
}
scan() {
    local path arch
    [[ -d $1 ]] || return
    find -P "$1" \( -iname 'WizardGraphicalClient.exe' -o -iname 'Wizard101.exe' -o -iname 'Pirate.exe' -o -iname 'Pirate101.exe' -o -iname 'WizardClient.log' -o -iname 'Captains.log' -o -iname 'revision.dat' -o -iname 'cxbottle.conf' -o -iname 'wine' -o -iname 'wine64' -o -iname 'wine64-preloader' -o -iname 'wineserver' -o -iname 'cxstart' -o -iname 'cxrun' -o -iname 'drive_c' \) -print0 |
    while IFS= read -r -d '' path; do
        [[ $path == *wizard101* || $path == *pirate101* || $path == *kingsisle* || $path == */CrossOver.app/* || $path == *WizardGraphicalClient.exe || $path == */Pirate.exe ]] || continue
        display_path "$path"
        case "${path##*/}" in
            wine|wine64|wine64-preloader|cxstart|cxrun|wineserver)
                [[ -f $path && ! -L $path ]] || continue
                arch=$(file -b "$path" | grep -Eo "arm64|x86_64|i386" | sort -u | paste -sd " " -)
                [[ $arch =~ ^(arm64|x86_64|i386)(\ (arm64|x86_64|i386))*$ ]] && printf '  architectures = %s\n' "$arch" ;;
        esac
    done
}
printf 'macOS %s, shell architecture %s, hardware arm64 flag %s\n' "$(sw_vers -productVersion)" "$(uname -m)" "$(sysctl -n hw.optional.arm64 || echo unknown)"
for root in /Applications "$HOME/Applications" "$@"; do
    [[ $root == /* && -d $root ]] || continue
    find -P "$root" -type d -iname '*.app' -prune -print0 |
    while IFS= read -r -d '' app; do
        case "${app##*/}" in
            *wizard101*|*pirate101*|*kingsisle*|CrossOver.app) display_path "$app"; metadata "$app"; scan "$app" ;;
        esac
    done
done
for root in "$HOME/Library/Application Support" "/Library/Application Support"; do
    for dir in "$root"/*; do
        case "${dir##*/}" in
            *wizard101*|*pirate101*|*kingsisle*|CrossOver|Steam) scan "$dir" ;;
        esac
    done
done
echo 'Finished. Missing results can mean an unrecognized location or limited access.'
