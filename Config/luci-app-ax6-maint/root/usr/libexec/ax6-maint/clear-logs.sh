#!/bin/sh
# 定时/手动清理系统日志与代理日志
. /lib/functions.sh

FORCE=0
[ "${1:-}" = "--force" ] && FORCE=1

config_load ax6-maint
config_get max_size_kb "logclear" "max_size_kb" "1024"
config_get_bool clear_syslog "logclear" "clear_syslog" 1
config_get_bool clear_nikki_log "logclear" "clear_nikki_log" 1

case "$max_size_kb" in
	''|*[!0-9]*) max_size_kb=1024 ;;
esac
limit_bytes=$((max_size_kb * 1024))

truncate_if_needed() {
	local f="$1"
	[ -f "$f" ] || return 0
	if [ "$FORCE" = 1 ]; then
		: > "$f"
		return 0
	fi
	local sz
	sz=$(wc -c < "$f" 2>/dev/null | tr -d ' ')
	if [ "${sz:-0}" -ge "$limit_bytes" ]; then
		: > "$f"
	fi
}

if [ "$clear_nikki_log" = 1 ]; then
	for f in /var/log/nikki-rs/app.log /var/log/nikki-rs/core.log /var/log/nikki-rs/debug.log; do
		truncate_if_needed "$f"
	done
fi

if [ "$clear_syslog" = 1 ]; then
	for f in /tmp/log/*.log; do
		[ -f "$f" ] && truncate_if_needed "$f"
	done
	/etc/init.d/log restart >/dev/null 2>&1 || true
fi

logger -t ax6-maint "log cleanup completed (force=$FORCE, limit=${max_size_kb}KB)"
exit 0
