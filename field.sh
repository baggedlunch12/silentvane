#!/usr/bin/env bash
# Field mode: use SilentVane away from home, with no internet and no keyboard or screen.
#
#   silentvane field on        set it up (asks for your password, and for one for its Wi-Fi)
#   silentvane field now       switch to its own Wi-Fi now, even in reach of a known network
#   silentvane field home      go back to the known network
#   silentvane field off       undo it all
#   silentvane field           what it is doing
#
# With it on, the computer starts SilentVane and collecting when it gets power. Where none of its
# known Wi-Fi networks is in reach, it makes its own, called SilentVane. Join that with a phone and
# open http://10.42.0.1:9393 or the app. The phone also sets the clock, and can shut the computer
# down. With no phone on it for ten minutes, it looks for a known network again for half a minute.
#
# Needs NetworkManager and systemd: Raspberry Pi OS has both.
set -euo pipefail
export LC_ALL=C         # letter ranges and nmcli's answers depend on the language otherwise

NAME=silentvane-field                   # its NetworkManager connection and its service
SSID=SilentVane
PAGE=http://10.42.0.1:9393
ASK=/run/silentvane                     # here the page, which is not root, asks to shut down

say() { printf '\n== %s\n' "$*"; }
die() { printf '%s\n' "$*" >&2; exit 1; }
wifi() { nmcli -t -f DEVICE,TYPE,STATE device 2>/dev/null | grep -v ':unmanaged$' | sed -n 's/:wifi:.*$//p' | head -n 1; }
current() { nmcli -g GENERAL.CONNECTION device show "$1" 2>/dev/null || true; }

# Five seconds, unless the page asks to shut down.
rest() {
    local i
    for i in 1 2 3 4 5; do
        if [[ -e $ASK/off ]]; then
            echo "shutting down, as asked on the page"
            rm -f "$ASK/off" || true
            systemctl poweroff || true
        fi
        sleep 1
    done
}

# The service, as root: own Wi-Fi when no known network is in reach, and shutting down.
keep() {
    local dev lost=0 alone=0 now phones user
    user=$(systemctl show -P User silentvane.service || true)
    if [[ -n $user ]]; then
        rm -rf "$ASK"                   # with any request from before
        install -d -m 755 -o "$user" "$ASK"
    fi
    while :; do
        dev=$(wifi)
        if [[ -z $dev ]]; then rest; continue; fi
        now=$(current "$dev")
        if [[ -e /run/silentvane-field-now ]]; then
            lost=0 alone=0
            [[ $now == "$NAME" ]] || nmcli -w 20 connection up "$NAME" ifname "$dev" || true
        elif [[ $now == "$NAME" ]]; then
            phones=$(iw dev "$dev" station dump 2>/dev/null | grep -c ^Station || true)
            if ((phones)); then alone=0; else alone=$((alone + 5)); fi
            if ((alone >= ${ALONE_S:-600})); then
                echo "no phone for a while: looking for a known network"
                nmcli -w 10 connection down "$NAME" || true
                lost=0 alone=0
            fi
        elif [[ -n $now && $(nmcli -g GENERAL.STATE device show "$dev") == 100* ]]; then
            lost=0
        else
            lost=$((lost + 5))
            if ((lost >= ${LOST_S:-30})); then
                echo "no known network: making $SSID"
                nmcli -w 20 connection up "$NAME" ifname "$dev" || true
                lost=0 alone=0
            fi
        fi
        rest
    done
}

password() {                            # into $pass; empty keeps the one there
    local again
    while :; do
        printf 'Password for its Wi-Fi, 8 to 63 characters%s: ' "${1:+ (empty keeps the one it has)}" > /dev/tty
        IFS= read -rs pass < /dev/tty; echo > /dev/tty
        [[ -n $pass || -z ${1:-} ]] || return 0
        if [[ ! $pass =~ ^[!-~][\ -~]{6,61}[!-~]$ || $pass == *\\* ]]; then
            echo "Use 8 to 63 plain letters, digits and signs, without a backslash." > /dev/tty
            continue
        fi
        printf 'Again: ' > /dev/tty
        IFS= read -rs again < /dev/tty; echo > /dev/tty
        [[ $pass != "$again" ]] || return 0
        echo "They differ. Try again." > /dev/tty
    done
}

on() {                                  # as root, for user $1, whose SilentVane is in $2
    local user=$1 dir=$2 dev pass= had=
    dev=$(wifi)
    [[ -n $dev ]] || die "NetworkManager has no Wi-Fi here, so field mode cannot be used."
    [[ $(nmcli -g WIFI-PROPERTIES.AP device show "$dev") == yes ]] || die "This Wi-Fi ($dev) cannot make a network of its own."
    if [[ -f /etc/NetworkManager/system-connections/silentvane-field.nmconnection ]]; then had=1; fi
    password "$had"

    say "Setting up"
    if ! command -v iw > /dev/null || ! command -v nft > /dev/null || ! command -v dnsmasq > /dev/null; then
        apt-get install -y -q iw nftables dnsmasq-base < /dev/null
    fi
    if [[ -n $pass ]]; then
        (umask 077; cat > /etc/NetworkManager/system-connections/silentvane-field.nmconnection) << EOF
[connection]
id=$NAME
type=wifi
autoconnect=false

[wifi]
mode=ap
ssid=$SSID
band=bg
channel=6

[wifi-security]
key-mgmt=wpa-psk
proto=rsn
pairwise=ccmp
group=ccmp
pmf=1
psk=$pass

[ipv4]
method=shared
address1=10.42.0.1/24

[ipv6]
method=disabled
EOF
        nmcli connection load /etc/NetworkManager/system-connections/silentvane-field.nmconnection
    fi
    install -D -m 755 "$dir/field.sh" /usr/local/lib/silentvane/field.sh     # what root runs, only root can change
    cat > /etc/systemd/system/silentvane.service << EOF
[Unit]
Description=SilentVane, collecting from power-up

[Service]
Type=oneshot
RemainAfterExit=yes
User=$user
AmbientCapabilities=CAP_SYS_TIME
ExecStart="$dir/silentvane" start --no-browser --collect --wait
ExecStop="$dir/silentvane" stop
TimeoutStartSec=180

[Install]
WantedBy=multi-user.target
EOF
    cat > /etc/systemd/system/silentvane-field.service << EOF
[Unit]
Description=SilentVane's own Wi-Fi where no known network is in reach
After=NetworkManager.service

[Service]
ExecStart=/usr/local/lib/silentvane/field.sh keep
Restart=always
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF
    systemctl daemon-reload
    systemctl enable -q silentvane.service silentvane-field.service
    sudo -u "$user" "$dir/silentvane" stop > /dev/null
    systemctl restart silentvane.service silentvane-field.service
    say "Field mode is on"
    echo "SilentVane is running, and starts by itself when this computer gets power."
    echo "Away from known Wi-Fi it makes its own, called $SSID, about a minute after power-up."
    echo "On the phone: join it, stay on it without internet, and open $PAGE or the app."
    echo "To try that here:  silentvane field now"
}

off() {
    systemctl disable -q --now silentvane-field.service silentvane.service 2> /dev/null || true
    nmcli connection delete "$NAME" > /dev/null 2>&1 || true
    rm -f /run/silentvane-field-now
    rm -rf "$ASK"
    rm -f /etc/systemd/system/silentvane.service
    rm -f /etc/systemd/system/silentvane-field.service
    rm -f /usr/local/lib/silentvane/field.sh
    systemctl daemon-reload
    echo "Field mode is off. To start SilentVane:  silentvane start"
}

is_on() { [[ -f /etc/systemd/system/silentvane-field.service ]] || die "Field mode is off. To set it up:  silentvane field on"; }

here=$(readlink -f "${BASH_SOURCE[0]}")
case ${1:-status} in
    on)
        command -v nmcli > /dev/null && [[ -d /run/systemd/system ]] || die "Field mode needs NetworkManager and systemd."
        ((EUID)) || die "Run it without sudo. It asks for your password when it needs it."
        exec sudo bash "$here" root-on "$(id -un)" "$(dirname "$here")" ;;
    off) exec sudo bash "$here" root-off ;;
    now)
        is_on
        sudo touch /run/silentvane-field-now
        echo "In a few seconds this computer leaves its network and makes $SSID. Join that, then open $PAGE"
        echo "It goes back at the next power-up, or with:  silentvane field home" ;;
    home)
        is_on
        echo "Going back to a known network. If none is in reach, it makes $SSID again in half a minute."
        sudo bash "$here" root-home ;;
    status)
        is_on
        if [[ $(current "$(wifi)") == "$NAME" ]]; then
            echo "Field mode is on, and so is its own Wi-Fi, $SSID: $PAGE"
        else
            echo "Field mode is on. Its own Wi-Fi is off: this computer is on a known network, or still looking for one."
        fi ;;
    keep) keep ;;
    root-on) on "$2" "$3" ;;
    root-off) off ;;
    root-home)
        rm -f /run/silentvane-field-now
        systemctl restart silentvane-field.service
        nmcli connection down "$NAME" > /dev/null 2>&1 || true ;;
    *) sed -n '2,16s/^# \{0,1\}//p' "$here" ;;
esac
