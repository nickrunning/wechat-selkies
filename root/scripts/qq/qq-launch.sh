#!/bin/bash
# Installed as /usr/bin/qq. QQ reads the X keymap once at startup, so it starts only once keymap-reserve has pinned
# Meta_R and Hyper_R to keycodes of their own (see /etc/service/keymap-reserve/run), or after 10 s.
for _ in $(seq 1 100); do
  keys=$(xmodmap -pke 2>/dev/null)
  [ "$(grep -cE ' (Meta_R|Hyper_R)( |$)' <<<"$keys")" = 2 ] && grep -q '^keycode 205 = Meta_R' <<<"$keys" && break
  sleep 0.1
done
exec -a /usr/bin/qq /opt/QQ/qq "$@"
