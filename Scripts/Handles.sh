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
ARGON_BG=$(find "$PKG_PATH" "$GITHUB_WORKSPACE/wrt/feeds" -path '*luci-theme-argon*' -name 'bg.webp' 2>/dev/null | head -1)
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
uci -q delete network.lan.netmask
# pbuf(START=95) 会把 cpufreq(START=15) 覆盖成 performance，两处都写才生效
uci -q set pbuf.opt.scaling_governor='schedutil'
# NSS core0 收包队列上限 256 -> 1024（实测有 pbuf 分配失败/队列溢出计数，多占约 2MB）
uci -q set pbuf.opt.n2h_queue_limit_core0='1024'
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
# 413MB 无 swap：禁止 core dump 写 tmpfs；socket 缓冲/队列保守调优（都是上限，不占固定内存）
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
# dnsmasq：不强制拉长缓存 TTL（默认 3600 会固化记录），转发并发上限 150->1000
uci -q set dhcp.@dnsmasq[0].min_cache_ttl='0'
uci -q set dhcp.@dnsmasq[0].dnsforwardmax='1000'
uci commit dhcp
# ttyd 默认不自启（省 4.3MB 常驻内存），需要网页终端时在 LuCI 终端页或 /etc/init.d/ttyd start 手动启动
uci -q set ttyd.@ttyd[0].enable='0'
uci commit ttyd
# 禁用 set-irq-affinity（它会把 rps_cpus 写成 f，与 NSS 绑核冲突；保留 smp_affinity 的 edma 绑核）
/etc/init.d/set-irq-affinity disable 2>/dev/null || rm -f /etc/rc.d/S99set-irq-affinity
# 确保 NSS SQM 使用内嵌的 fork 版（兜底；构建时已替换 feeds 源文件）
[ -f /usr/share/sqm-ax6/nss-zk.qos ] && cp /usr/share/sqm-ax6/nss-zk.qos /usr/lib/sqm/nss-zk.qos
# LibWrt 默认启用了 cake 软件队列（在 NSS 上走 CPU），改为 NSS 硬件队列脚本
# 精调：4400kbps 上行时脚本自动算的 limit 只有 5p 被 MINLIMIT=200 抬到 200p（约 550ms 缓冲），
# 显式 elimit=48 把最坏队列压到约 132ms；interval 50ms 让 CoDel 反应更快；target 4ms（单包串行 2.8ms，不宜再低）
# 注意：以后上行带宽恢复变大（如 >20Mbps）时需相应调大 elimit，或删掉 elimit 让脚本按 MAXQLIMIT_MS 自动算
if uci -q get sqm.@queue[0] >/dev/null 2>&1; then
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

# v8: 直接把 fork 版 nss-zk.qos 替换进 feeds 源文件，包内即 fork 版（apk 升级/保留配置都不会回退到旧 7 层脚本）
SQM_SRC=$(find "$GITHUB_WORKSPACE/wrt/feeds" -path "*sqm-scripts-nss*" -name "nss-zk.qos" 2>/dev/null | head -1)
if [ -n "$SQM_SRC" ]; then
	cp "$GITHUB_WORKSPACE/Config/nss-zk.qos" "$SQM_SRC"
	echo "SQM NSS fork replaced in feed: $SQM_SRC"
else
	echo "WARNING: 未找到 feeds 中 sqm-scripts-nss 的 nss-zk.qos，跳过替换（首启兜底拷贝仍生效）"
fi
