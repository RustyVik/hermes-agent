#!/bin/sh
set -eu

pf_info=$(/sbin/pfctl -s info 2>/dev/null || true)
case "$pf_info" in
  *"Status: Enabled"*) ;;
  *) /sbin/pfctl -E >/dev/null ;;
esac

/sbin/pfctl -a com.apple/000.HermesLMStudio -f /etc/pf.anchors/hermes-lmstudio
