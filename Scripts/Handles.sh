#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (C) 2026

set -euo pipefail

# 在 wrt 源码目录执行；feeds 已安装，尚未追加 .config 和 make defconfig。
WRT_DIR="${GITHUB_WORKSPACE}/wrt"
SQM_FORK_SRC="${GITHUB_WORKSPACE}/Config/nss-zk.qos"

[ -d "$WRT_DIR" ] || { echo "ERROR: 未找到源码目录 $WRT_DIR" >&2; exit 1; }
[ -f "$SQM_FORK_SRC" ] || { echo "ERROR: 未找到 $SQM_FORK_SRC" >&2; exit 1; }

# 1. 启用内核 IKCONFIG（GENERAL.txt 写 CONFIG_KERNEL_* 会被 defconfig 丢弃，直接改内核 config 文件）
for KCFG in "$WRT_DIR"/target/linux/generic/config-6.*; do
	[ -f "$KCFG" ] || continue
	sed -i \
		-e 's|^# CONFIG_IKCONFIG is not set|CONFIG_IKCONFIG=y|' \
		-e 's|^# CONFIG_IKCONFIG_PROC is not set|CONFIG_IKCONFIG_PROC=y|' \
		"$KCFG"
	# 若原文件缺少该项则补上，并做最终校验
	grep -q '^CONFIG_IKCONFIG=y' "$KCFG" || echo 'CONFIG_IKCONFIG=y' >> "$KCFG"
	grep -q '^CONFIG_IKCONFIG_PROC=y' "$KCFG" || echo 'CONFIG_IKCONFIG_PROC=y' >> "$KCFG"
	echo "已启用 IKCONFIG: $KCFG"
done

# 2. 删除 argon 登录页大背景图（bg.webp 约 532KB，节省固件空间）
FEED_DIRS=()
[ -d "$WRT_DIR/package" ] && FEED_DIRS+=("$WRT_DIR/package")
[ -d "$WRT_DIR/feeds" ] && FEED_DIRS+=("$WRT_DIR/feeds")
if [ "${#FEED_DIRS[@]}" -gt 0 ]; then
	while IFS= read -r BG; do
		[ -n "$BG" ] || continue
		rm -f "$BG" && echo "已删除 argon 背景图: $BG"
	done < <(find "${FEED_DIRS[@]}" -path '*luci-theme-argon*' -name 'bg.webp' 2>/dev/null || true)
fi

# 3. 首启初始化脚本 90-ax6-base（uci-defaults，首次启动执行成功后由系统自动删除）
#    内嵌 NSS SQM fork 到 base-files 的 /usr/share/sqm-ax6/（不放 /usr/lib/sqm/，避免与 sqm-scripts-nss 包文件所有权冲突导致 apk 报错）
mkdir -p "$WRT_DIR/package/base-files/files/usr/share/sqm-ax6"
cp "$SQM_FORK_SRC" "$WRT_DIR/package/base-files/files/usr/share/sqm-ax6/nss-zk.qos"
chmod 755 "$WRT_DIR/package/base-files/files/usr/share/sqm-ax6/nss-zk.qos"

UD_DIR="$WRT_DIR/package/base-files/files/etc/uci-defaults"
mkdir -p "$UD_DIR"
# 未加引号的 heredoc 让构建期的 ${WRT_IP:-192.168.2.1} 展开固化为默认 LAN IP；脚本内其余内容无 shell 变量
cat > "$UD_DIR/90-ax6-base" <<UDEOF
#!/bin/sh
# AX6 开箱基础配置：由固件首次启动执行一次。
# 幂等保护：保留配置升级（sysupgrade 不带 -n）时跳过，避免覆盖用户已修改的配置；
# 恢复出厂或全新刷机（overlay 全新或标记未备份）时正常执行。
[ -f /etc/.ax6-base.done ] && exit 0

# --- 网络：PPPoE MTU 与 LAN 默认网段 ---
# 光猫 PPPoE 上游 MTU 1492；不设则 IPv6 大包黑洞
uci -q set network.wan.mtu='1492'
uci -q set network.wan6.mtu='1492'
# LAN 默认 ${WRT_IP:-192.168.2.1}/24：避开国内光猫常见的 192.168.1.1 网段冲突
uci -q delete network.lan.ipaddr
uci -q add_list network.lan.ipaddr='${WRT_IP:-192.168.2.1}/24'
uci -q delete network.lan.netmask
uci commit network

# --- 调频与 NSS 收包队列：schedutil 调频 + 增大 core0 n2h 队列防丢包 ---
# pbuf(START=95) 会覆盖 cpufreq(START=15)，两处都写才生效
uci -q set pbuf.opt.scaling_governor='schedutil'
uci -q set pbuf.opt.n2h_queue_limit_core0='1024'
uci -q set cpufreq.cpufreq.governor0='schedutil'
uci commit pbuf
uci commit cpufreq

# --- uhttpd：启用自带证书 HTTPS 并跳转，防明文 Cookie 嗅探 ---
uci -q delete uhttpd.main.listen_https
uci -q add_list uhttpd.main.listen_https='0.0.0.0:443'
uci -q add_list uhttpd.main.listen_https='[::]:443'
uci -q set uhttpd.main.redirect_https='1'
uci commit uhttpd

# --- sysctl：关闭 core dump（无 swap 防写满 tmpfs）+ socket 缓冲/队列保守调优（上限值不占固定内存） ---
mkdir -p /etc/sysctl.d
cat > /etc/sysctl.d/99-ax6.conf <<'SYS'
kernel.core_pattern=/dev/null
fs.suid_dumpable=0
net.core.rmem_max=4194304
net.core.wmem_max=4194304
net.ipv4.tcp_rmem=4096 131072 4194304
net.ipv4.tcp_wmem=4096 16384 4194304
net.core.netdev_max_backlog=4096
net.ipv4.tcp_max_syn_backlog=1024
net.ipv4.tcp_mtu_probing=1
net.ipv4.tcp_slow_start_after_idle=0
net.ipv4.ip_local_port_range=16384 65535
SYS

# --- dnsmasq：不拉长缓存 TTL，转发并发上限 150 -> 1000 ---
uci -q set dhcp.@dnsmasq[0].min_cache_ttl='0'
uci -q set dhcp.@dnsmasq[0].dnsforwardmax='1000'
uci commit dhcp

# --- ttyd：默认不自启省内存（保留链接，用户在 LuCI 或 init.d 手动启用后重启有效） ---
uci -q set ttyd.@ttyd[0].enable='0'
uci commit ttyd

# --- 禁用 set-irq-affinity：避免它把 rps_cpus 写成 f 与 NSS 绑核冲突 ---
/etc/init.d/set-irq-affinity disable 2>/dev/null || rm -f /etc/rc.d/S99set-irq-affinity

# --- SQM：内嵌 fork 兜底拷贝；默认关闭，仅预置 NSS fq_codel 参数供用户按需开启 ---
# 关于启动日志中 'tc: Illegal, ECN not supported' 及随后的 Retry：属预期无害重试。
# fork 脚本会先带 ecn/noecn 参数调 tc，原版 iproute2 不支持该参数时自动去掉重试即成功；
# NSS 固件实测只丢包不做 ECN 标记，因此不强行设置 IECN/EECN，保持脚本默认回退。
[ -f /usr/share/sqm-ax6/nss-zk.qos ] && cp -f /usr/share/sqm-ax6/nss-zk.qos /usr/lib/sqm/nss-zk.qos
if uci -q get sqm.@queue[0] >/dev/null 2>&1; then
	uci -q set sqm.@queue[0].enabled='0'
	uci -q set sqm.@queue[0].interface='wan'
	uci -q set sqm.@queue[0].qdisc='fq_codel'
	uci -q set sqm.@queue[0].script='nss-zk.qos'
	uci -q set sqm.@queue[0].download='500000'
	uci -q set sqm.@queue[0].upload='4400'
	uci -q set sqm.@queue[0].etarget='4ms'
	uci -q set sqm.@queue[0].eqdisc_opts='interval 50ms'
	uci -q set sqm.@queue[0].elimit='48'
	uci -q set sqm.@queue[0].itarget='4ms'
	uci -q set sqm.@queue[0].iqdisc_opts='interval 50ms'
	uci commit sqm
fi

touch /etc/.ax6-base.done
# 让标记文件随保留配置升级一起备份（恢复出厂 -n 不备份，标记随之消失）
grep -qxF '/etc/.ax6-base.done' /etc/sysupgrade.conf 2>/dev/null || echo '/etc/.ax6-base.done' >> /etc/sysupgrade.conf
exit 0
UDEOF
chmod 755 "$UD_DIR/90-ax6-base"
echo "已生成首启脚本: $UD_DIR/90-ax6-base (LAN=${WRT_IP:-192.168.2.1})"

# 4. 将 fork 版 nss-zk.qos 直接替换进 feeds 源文件，包内即 fork 版（升级/保留配置不回退）
FEED_SQM="$WRT_DIR/feeds/sqm_scripts_nss/sqm-scripts-nss/files/nss-zk.qos"
if [ ! -f "$FEED_SQM" ]; then
	FEED_SQM=$(find "$WRT_DIR/feeds" \( -path "*sqm-scripts-nss*" -o -path "*sqm_scripts_nss*" \) -name 'nss-zk.qos' -print -quit 2>/dev/null || true)
fi
if [ -z "$FEED_SQM" ] || [ ! -f "$FEED_SQM" ]; then
	echo "ERROR: 未找到 feeds 中 sqm-scripts-nss 的 nss-zk.qos，拒绝静默跳过" >&2
	exit 1
fi

cp "$SQM_FORK_SRC" "$FEED_SQM"
if ! cmp -s "$SQM_FORK_SRC" "$FEED_SQM"; then
	echo "ERROR: 替换后 $FEED_SQM 与 $SQM_FORK_SRC 不一致" >&2
	exit 1
fi
echo "已替换并校验 feeds SQM 脚本: $FEED_SQM"
