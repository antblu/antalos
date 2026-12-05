#!/system/bin/sh
set -eu

tag=vegas26-wifi-reconnect

until [ "$(getprop sys.boot_completed)" = 1 ]; do
    sleep 2
done

# /dev is recreated at boot. Hold the lock for the lifetime of the monitor.
umask 077
exec 9>/dev/vegas26-wifi-reconnect.lock
flock -n 0 <&9 || exit 0

has_wifi_route() {
    ip -4 route show table all default dev wlan0 2>/dev/null |
        grep -q '^default '
}

missed_checks=0
scan_requested=false
log -t "$tag" 'Monitoring the Wi-Fi default route.'
while sleep 10; do
    if has_wifi_route; then
        if "$scan_requested"; then
            log -t "$tag" 'Wi-Fi default route recovered.'
        fi
        missed_checks=0
        scan_requested=false
        continue
    fi

    missed_checks=$((missed_checks + 1))
    # Allow Android 30 seconds to reconnect on its own. Retry once a minute.
    if [ "$missed_checks" -lt 3 ] || [ "$(((missed_checks - 3) % 6))" -ne 0 ]; then
        continue
    fi
    if ! timeout 5 cmd wifi status 2>/dev/null | grep -qx 'Wifi is enabled'; then
        continue
    fi
    if has_wifi_route; then
        continue
    fi

    log -t "$tag" 'Wi-Fi route missing. Waking the phone and requesting a scan.'
    timeout 5 input keyevent KEYCODE_WAKEUP || log -t "$tag" 'Wake request failed.'
    if timeout 8 cmd wifi start-scan; then
        scan_requested=true
    else
        log -t "$tag" 'Wi-Fi scan request failed.'
    fi
done
