#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (C) 2026

PKG_PATH="$GITHUB_WORKSPACE/wrt/package/"

#预置HomeProxy数据
if [ -d *"homeproxy"* ]; then
	echo " "

	HP_RULE="surge"
	HP_PATH="homeproxy/root/etc/homeproxy"

	rm -rf ./$HP_PATH/resources/*

	git clone -q --depth=1 --single-branch --branch "release" "https://github.com/Loyalsoldier/surge-rules.git" ./$HP_RULE/
	cd ./$HP_RULE/ && RES_VER=$(git log -1 --pretty=format:'%s' | grep -o "[0-9]*")

	echo $RES_VER | tee china_ip4.ver china_ip6.ver china_list.ver gfw_list.ver
	awk -F, '/^IP-CIDR,/{print $2 > "china_ip4.txt"} /^IP-CIDR6,/{print $2 > "china_ip6.txt"}' cncidr.txt
	sed 's/^\.//g' direct.txt > china_list.txt ; sed 's/^\.//g' gfw.txt > gfw_list.txt
	mv -f ./{china_*,gfw_list}.{ver,txt} ../$HP_PATH/resources/

	cd .. && rm -rf ./$HP_RULE/

	cd $PKG_PATH && echo "homeproxy date has been updated!"
fi

#启用内核 IKCONFIG (Config-kernel.in 未声明 KERNEL_IKCONFIG, 写 GENERAL.txt 会被 defconfig 丢弃)
KCFG=$(ls "$GITHUB_WORKSPACE/wrt/target/linux/generic/config-6."* 2>/dev/null | head -1)
if [ -f "$KCFG" ]; then
	sed -i 's|^# CONFIG_IKCONFIG is not set|CONFIG_IKCONFIG=y|; s|^# CONFIG_IKCONFIG_PROC is not set|CONFIG_IKCONFIG_PROC=y|' "$KCFG"
	grep -q '^CONFIG_IKCONFIG=y' "$KCFG" && echo "ikconfig enabled (/proc/config.gz)"
fi

#引入 luci-app-oxidns —— v6 已移除（DNS 分流由 dnsmasq 承担）

#删除 argon 登录页大背景图 (bg.webp 532KB)
ARGON_BG=$(find "$PKG_PATH" ../feeds -path '*luci-theme-argon*' -name 'bg.webp' 2>/dev/null | head -1)
if [ -n "$ARGON_BG" ]; then
	rm -f "$ARGON_BG" && echo "argon bg.webp removed: $ARGON_BG"
fi

#v7: 内嵌 AX6 最小开箱配置（uci-defaults，首次启动自动执行一次）
# 只固化「不设就出真问题」的两项；其余全部刷机后手动配
UD="$GITHUB_WORKSPACE/wrt/package/base-files/files/etc/uci-defaults"
mkdir -p "$UD"

cat > "$UD/90-ax6-base" <<'UDEOF'
#!/bin/sh
# 光猫 PPPoE 拨号，上游 MTU 1492；不设则 IPv6 大包黑洞（支付宝/HTTPS 大响应卡死）
uci -q set network.wan.mtu='1492'
uci -q set network.wan6.mtu='1492'
# LAN 默认 192.168.2.1：国内光猫普遍是 192.168.1.1，若 LAN 也用 192.168.1.x 会导致 WAN/LAN 同网段路由冲突
uci -q delete network.lan.ipaddr
uci -q add_list network.lan.ipaddr='192.168.2.1/24'
# pbuf(START=95) 会把 cpufreq(START=15) 覆盖成 performance，两处都写才生效
uci -q set pbuf.opt.scaling_governor='schedutil'
uci -q set cpufreq.cpufreq.governor0='schedutil'
uci commit network
uci commit pbuf
uci commit cpufreq
# LuCI 自带自签证书 HTTPS（px5g-openssl 5KB 已编入），防明文 Cookie 嗅探
uci -q delete uhttpd.main.listen_https
uci -q add_list uhttpd.main.listen_https='0.0.0.0:443'
uci -q add_list uhttpd.main.listen_https='[::]:443'
uci -q set uhttpd.main.redirect_https='1'
uci commit uhttpd
# 413MB 无 swap：禁止 core dump 写 tmpfs；关闭无用的 conntrack helper
mkdir -p /etc/sysctl.d
cat > /etc/sysctl.d/99-ax6.conf <<'SYS'
kernel.core_pattern=/dev/null
fs.suid_dumpable=0
net.netfilter.nf_conntrack_helper=0
SYS
# ttyd 默认不自启（省 4.3MB 常驻内存），需要网页终端时在 LuCI 终端页或 /etc/init.d/ttyd start 手动启动
uci -q set ttyd.@ttyd[0].enable='0'
uci commit ttyd
# 确保 NSS SQM 使用内嵌的 fork 版（编译期 sqm-scripts-nss 包可能覆盖 /usr/lib/sqm/nss-zk.qos）
[ -f /usr/share/sqm-ax6/nss-zk.qos ] && cp /usr/share/sqm-ax6/nss-zk.qos /usr/lib/sqm/nss-zk.qos
# LibWrt 默认启用了 cake 软件队列（在 NSS 上走 CPU），改为 NSS 硬件队列脚本；速率保留固件默认或用户自调
if uci -q get sqm.@queue[0] >/dev/null 2>&1; then
	uci -q set sqm.@queue[0].interface='wan'
	uci -q set sqm.@queue[0].qdisc='fq_codel'
	uci -q set sqm.@queue[0].script='nss-zk.qos'
	uci commit sqm
fi
exit 0
UDEOF

echo "AX6 uci-defaults added (90-ax6-base: mtu/schedutil/HTTPS/sysctl/SQM)"

# v8: 不预置 DNS 代理/分流（由用户按需配置），固件只保留最简 dnsmasq

# v8: 内嵌 JuliusBairaktaris/sqm-scripts-nss fork 20260216（替代 qosmio 原版 7 层队列）
# 注意：只放 /usr/share/sqm-ax6/，绝不放 /usr/lib/sqm/ —— 后者归 sqm-scripts-nss 包所有，
# 若 base-files 也提供同路径文件，apk 安装会报 "trying to overwrite ... owned by base-files"。
# 由 90-ax6-base 在首次开机复制到 /usr/lib/sqm/nss-zk.qos（pre-init，S50sqm 之前）。
mkdir -p "$GITHUB_WORKSPACE/wrt/package/base-files/files/usr/share/sqm-ax6"
cp "$GITHUB_WORKSPACE/Config/nss-zk.qos" "$GITHUB_WORKSPACE/wrt/package/base-files/files/usr/share/sqm-ax6/nss-zk.qos"
chmod 755 "$GITHUB_WORKSPACE/wrt/package/base-files/files/usr/share/sqm-ax6/nss-zk.qos"
echo "SQM NSS fork embedded (version 20260216, via /usr/share/sqm-ax6)"
