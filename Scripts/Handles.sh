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
KCFG="$GITHUB_WORKSPACE/wrt/target/linux/generic/config-6.12"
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

#v6: 内嵌 AX6 开箱配置（uci-defaults，首次启动自动执行一次）
UD="$GITHUB_WORKSPACE/wrt/package/base-files/files/etc/uci-defaults"
mkdir -p "$UD"

# --- 90: DNS 分流（27k 清单 + 国内上游 + DHCP 双 DNS）---
cat > "$UD/90-dns-split" <<'UD EOF'
#!/bin/sh
# 全局默认上游 = 国内 DNS；墙域名由清单分流到 mihomo:1053
uci -q set dhcp.@dnsmasq[0].noresolv='1'
uci -q del_list dhcp.@dnsmasq[0].server
uci -q add_list dhcp.@dnsmasq[0].server='223.5.5.5'
uci -q add_list dhcp.@dnsmasq[0].server='119.29.29.29'
# 27k 分流清单（编译期内嵌）
mkdir -p /etc/dnsmasq.d
[ -f /usr/share/dnsmasq-ax6/proxy-domains.conf ] && \
	cp /usr/share/dnsmasq-ax6/proxy-domains.conf /etc/dnsmasq.d/proxy-domains.conf
grep -q '^conf-dir=/etc/dnsmasq.d' /etc/dnsmasq.conf 2>/dev/null || \
	echo 'conf-dir=/etc/dnsmasq.d' >> /etc/dnsmasq.conf
# DHCP 下发双 DNS（dnsmasq 挂了设备自退 223.5.5.5）
uci -q del_list dhcp.lan.dhcp_option
uci -q add_list dhcp.lan.dhcp_option='6,192.168.2.1,223.5.5.5'
uci commit dhcp
exit 0
UD EOF

# --- 91: nikki TPROXY 调优（订阅需刷机后手填）---
cat > "$UD/91-nikki-base" <<'UD EOF'
#!/bin/sh
uci -q set nikki.config.enabled='1'
uci -q set nikki.proxy.tcp_mode='tproxy'
uci -q set nikki.proxy.udp_mode='tproxy'
# CS2: UDP 27015-27050 永不进代理（SDR 防踢）
uci -q set nikki.proxy.proxy_tcp_dport='1-27014,27051-65535'
uci -q set nikki.proxy.proxy_udp_dport='1-27014,27051-65535'
# 三台绕过设备（必须在通配代理之前）
uci -q del nikki.@lan_access_control
uci -q add nikki lan_access_control
uci -q set nikki.@lan_access_control[-1].enabled='1'
uci -q set nikki.@lan_access_control[-1].ip='192.168.2.205'
uci -q set nikki.@lan_access_control[-1].mac='00:25:ab:7e:c2:b6'
uci -q set nikki.@lan_access_control[-1].proxy='0'
uci -q set nikki.@lan_access_control[-1].dns='0'
uci -q add nikki lan_access_control
uci -q set nikki.@lan_access_control[-1].enabled='1'
uci -q set nikki.@lan_access_control[-1].ip='192.168.2.226'
uci -q set nikki.@lan_access_control[-1].mac='00:e0:4c:68:68:9e'
uci -q set nikki.@lan_access_control[-1].proxy='0'
uci -q set nikki.@lan_access_control[-1].dns='0'
uci -q add nikki lan_access_control
uci -q set nikki.@lan_access_control[-1].enabled='1'
uci -q set nikki.@lan_access_control[-1].ip='192.168.2.147'
uci -q set nikki.@lan_access_control[-1].mac='74:56:3c:e2:f1:8e'
uci -q set nikki.@lan_access_control[-1].proxy='0'
uci -q set nikki.@lan_access_control[-1].dns='0'
# mihomo 内存调优
uci -q set nikki.procd.env_go_mem_limit='83886080'
uci -q set nikki.procd.env_go_max_procs='2'
uci -q set nikki.main.rlimit_nofile='65536'
uci commit nikki
exit 0
UD EOF

# --- 92: 系统基础（MTU/调频对齐/cron+watchwan）---
cat > "$UD/92-sys-tuning" <<'UD EOF'
#!/bin/sh
# WAN MTU 1492 显式写死（防 DHCP 不下发 option 26）
uci -q set network.wan.mtu='1492'
uci -q set network.wan6.mtu='1492'
uci commit network
# pbuf 与 cpufreq 调频对齐（否则 pbuf 开机覆盖成 performance）
uci -q set pbuf.opt.scaling_governor='schedutil'
uci -q set cpufreq.cpufreq.governor0='schedutil'
uci commit pbuf; uci commit cpufreq
# watchwan：WAN 速率监测（只记日志，不干预）
cat > /etc/watchwan.sh <<'WAN'
#!/bin/sh
sp=$(cat /sys/class/net/wan/speed 2>/dev/null)
[ "$sp" = "1000" ] && exit 0
logger -t watchwan "WAN 协商 ${sp:-?} Mb/s（应 1000）"
echo "$(date '+%F %T') $sp" >> /tmp/watchwan.log
WAN
chmod +x /etc/watchwan.sh
mkdir -p /etc/crontabs
printf '*/5 * * * * /etc/watchwan.sh\n' > /etc/crontabs/root
/etc/init.d/cron restart 2>/dev/null
exit 0
UD EOF

echo "AX6 uci-defaults added (90-dns-split / 91-nikki-base / 92-sys-tuning)"

# --- 27k 分流清单内嵌（只读出厂副本，uci-defaults 复制到 /etc/dnsmasq.d）---
SDIR="$GITHUB_WORKSPACE/wrt/package/base-files/files/usr/share/dnsmasq-ax6"
mkdir -p "$SDIR"
if [ -f "$GITHUB_WORKSPACE/Config/proxy-domains.conf" ]; then
	cp "$GITHUB_WORKSPACE/Config/proxy-domains.conf" "$SDIR/proxy-domains.conf"
	echo "proxy-domains.conf embedded: $(wc -l < "$SDIR/proxy-domains.conf") lines"
else
	echo "WARN: Config/proxy-domains.conf missing, DNS split disabled"
fi

#修改argon主题字体和颜色
if [ -d *"luci-theme-argon"* ]; then
	echo " " && cd ./luci-theme-argon/

	sed -i "s/primary '.*'/primary '#31a1a1'/; s/'0.2'/'0.5'/; s/'none'/'bing'/; s/'600'/'normal'/" ./luci-app-argon-config/root/etc/config/argon

	cd $PKG_PATH && echo "theme-argon has been fixed!"
fi

#修改aurora菜单式样
if [ -d *"luci-app-aurora-config"* ]; then
	echo " " && cd ./luci-app-aurora-config/

	sed -i "s/nav_type '.*'/nav_type 'dropdown'/g" $(find ./root/usr/share/aurora/ -type f -name "*.template")

	cd $PKG_PATH && echo "theme-aurora has been fixed!"
fi

#修改mini-diskmanager菜单位置
if [ -d *"luci-app-mini-diskmanager"* ]; then
	echo " " && cd ./luci-app-mini-diskmanager/

	sed -i "s/services/system/g" ./luci-app-mini-diskmanager/root/usr/share/luci/menu.d/luci-app-mini-diskmanager.json

	cd $PKG_PATH && echo "mini-diskmanager has been fixed!"
fi

#修复TailScale配置文件冲突
TS_FILE=$(find ../feeds/packages/ -maxdepth 3 -type f -wholename "*/tailscale/Makefile")
if [ -f "$TS_FILE" ]; then
	echo " "

	sed -i '/\/files/d' $TS_FILE

	cd $PKG_PATH && echo "tailscale has been fixed!"
fi

#修复Rust编译失败
RUST_FILE=$(find ../feeds/packages/ -maxdepth 3 -type f -wholename "*/rust/Makefile")
if [ -f "$RUST_FILE" ]; then
	echo " "

	sed -i 's/ci-llvm=true/ci-llvm=false/g' $RUST_FILE

	cd $PKG_PATH && echo "rust has been fixed!"
fi
