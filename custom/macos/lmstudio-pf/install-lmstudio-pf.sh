#!/bin/sh
set -eu

if [ "$(/usr/bin/id -u)" -ne 0 ]; then
  echo "Run this installer with sudo." >&2
  exit 1
fi

source_dir=$(/usr/bin/dirname "$0")

/sbin/pfctl -n -a com.apple/000.HermesLMStudio -f "$source_dir/lmstudio-pf.conf"
/sbin/pfctl -n -a com.apple -f /etc/pf.anchors/com.apple
/usr/bin/install -d -o root -g wheel -m 755 /etc/pf.anchors /usr/local/libexec
/usr/bin/install -o root -g wheel -m 644 "$source_dir/lmstudio-pf.conf" /etc/pf.anchors/hermes-lmstudio
/usr/bin/install -o root -g wheel -m 755 "$source_dir/lmstudio-pf-load.sh" /usr/local/libexec/hermes-lmstudio-pf-load
/usr/bin/install -o root -g wheel -m 644 "$source_dir/com.hermes.lmstudio-pf.plist" /Library/LaunchDaemons/com.hermes.lmstudio-pf.plist

if ! /usr/bin/grep -Fq 'anchor "000.HermesLMStudio"' /etc/pf.anchors/com.apple; then
  backup=/etc/pf.anchors/com.apple.pre-hermes-lmstudio
  if [ ! -e "$backup" ]; then
    /bin/cp -p /etc/pf.anchors/com.apple "$backup"
  fi
  temp=$(/usr/bin/mktemp /tmp/com.apple.hermes-pf.XXXXXX)
  trap '/bin/rm -f "$temp"' EXIT
  /usr/bin/awk '
    /^anchor "200\.AirDrop\/\*"$/ && !inserted {
      print "anchor \"000.HermesLMStudio\""
      inserted=1
    }
    { print }
    END { if (!inserted) exit 1 }
  ' /etc/pf.anchors/com.apple > "$temp"
  /usr/bin/install -o root -g wheel -m 644 "$temp" /etc/pf.anchors/com.apple
  /bin/rm -f "$temp"
  trap - EXIT
fi

/sbin/pfctl -a com.apple -f /etc/pf.anchors/com.apple
/sbin/pfctl -a com.apple/000.HermesLMStudio -f /etc/pf.anchors/hermes-lmstudio

/bin/launchctl bootout system/com.hermes.lmstudio-pf >/dev/null 2>&1 || true
/bin/launchctl bootstrap system /Library/LaunchDaemons/com.hermes.lmstudio-pf.plist

echo "Installed persistent PF rule for LM Studio port 1165."
/sbin/pfctl -a com.apple/000.HermesLMStudio -sr
