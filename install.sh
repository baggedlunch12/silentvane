#!/usr/bin/env bash
# Installs SilentVane on a Raspberry Pi, or another Debian or Ubuntu computer. Run it again to update.
#
#   curl -fsSL https://raw.githubusercontent.com/baggedlunch12/silentvane/main/install.sh | bash
#
# It installs the packages SilentVane needs (it asks for your password for that), downloads SilentVane
# into ~/silentvane, builds it, lets you use the radio without being root, and adds the `silentvane`
# command. The KrakenSDR, RTL-SDR and HackRF are covered. The B205mini's driver is large, so it is
# only added when one is plugged in, or with:  ... | bash -s -- --b205
#
# Run from inside a downloaded copy of SilentVane, it sets up that copy instead.
set -euo pipefail

say() { printf '\n== %s\n' "$*"; }
die() { printf '\nSilentVane was not installed: %s\n' "$*" >&2; exit 1; }

main() {
    local repo=https://github.com/baggedlunch12/silentvane.git
    local dir=$HOME/silentvane here b205= relogin= sudo=sudo me arg p
    for arg; do
        case $arg in
            --b205) b205=1 ;;
            *) die "unknown option $arg (the only one is --b205)" ;;
        esac
    done
    command -v apt-get > /dev/null || die "this needs Raspberry Pi OS, Debian or Ubuntu (it uses apt)."
    if ((EUID == 0)); then
        [[ -z ${SUDO_USER:-} ]] || die "run it without sudo. It asks for your password when it needs it."
        sudo=
    fi
    here=$(cd "$(dirname "${BASH_SOURCE[0]:-/}")" && pwd)
    [[ ! -f $here/web.py || ! -f $here/kernel.c ]] || dir=$here
    [[ ! -e $dir || -f $dir/web.py ]] || die "$dir is already there and is not SilentVane. Move it away first."
    if grep -qsx 2500 /sys/bus/usb/devices/*/idVendor; then b205=1; fi

    say "Installing the packages it needs"
    $sudo apt-get update -q
    local pkgs=(ca-certificates curl git gcc libc6-dev make procps libfftw3-dev python3 python3-numpy
                python3-scipy python3-cryptography python3-soapysdr soapysdr-module-hackrf)
    for p in librtlsdr0 librtlsdr2; do          # its name depends on the system
        if apt-cache show "$p" > /dev/null 2>&1; then pkgs+=("$p"); break; fi
    done
    [[ -z $b205 ]] || pkgs+=(uhd-host python3-uhd)
    $sudo apt-get install -y -q --no-install-recommends "${pkgs[@]}" < /dev/null
    [[ -z $b205 ]] || $sudo uhd_images_downloader -t b2xx

    if [[ -d $dir/.git ]]; then
        say "Updating SilentVane in $dir"
        git -C "$dir" pull -q --ff-only || echo "It could not be updated (see above), so the version there stays."
    elif [[ ! -e $dir ]]; then
        say "Downloading SilentVane into $dir"
        git clone -q --depth 1 "$repo" "$dir"
    fi

    say "Building it"
    make -B -C "$dir" kernel.so
    $sudo ln -sfn "$dir/silentvane" /usr/local/bin/silentvane

    if [[ -f /usr/local/lib/silentvane/field.sh ]]; then       # the copy field mode runs as root
        $sudo install -m 755 "$dir/field.sh" /usr/local/lib/silentvane/field.sh
        $sudo systemctl try-restart silentvane-field.service
    fi

    # The packages' rules let the plugdev group use the radio. Apply them to one already plugged in.
    if [[ -d /run/udev ]]; then
        $sudo udevadm control --reload
        $sudo udevadm trigger --subsystem-match=usb
        $sudo udevadm settle -t 10 || true
    fi
    me=$(id -un)
    if ((EUID)) && getent group plugdev > /dev/null && [[ " $(id -nG "$me") " != *" plugdev "* ]]; then
        $sudo usermod -aG plugdev "$me"
        relogin=1
    fi

    say "Checking it"
    (cd "$dir" && python3 -c 'import web, kraken; kraken.library()') || die "the check above failed."
    echo "Everything it needs is there."

    say "SilentVane is installed"
    [[ -z $relogin ]] || echo "Log out and in again first, so that you may use the radio."
    if [[ $(silentvane status 2> /dev/null) == *"is running"* ]]; then
        echo "It is running the version from before. To switch to this one:  silentvane restart"
    else
        echo "Plug in the radio, then:     silentvane start"
        echo "To try it without a radio:   silentvane start --demo"
    fi
}

main "$@"; exit          # only runs once the whole script has arrived
