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
# 原则：只做「不改动服务状态」的基础配置，确保刷机后 100% 能上网
# 注意：uci del_list 不带 =值 不会删任何东西（uci 源码 list.c:660 断言 ptr->value）
#      要删 list 选项必须用 uci delete
UD="$GITHUB_WORKSPACE/wrt/package/base-files/files/etc/uci-defaults"
mkdir -p "$UD"

# --- 90: DNS 基础（全局国内上游 + DHCP 双 DNS + 静态租约）---
cat > "$UD/90-dns-base" <<'UDEOF'
#!/bin/sh
# 全局上游改国内 DNS，保持 DHCP 正常工作
uci -q set dhcp.@dnsmasq[0].noresolv='1'
uci -q delete dhcp.@dnsmasq[0].server
uci -q add_list dhcp.@dnsmasq[0].server='223.5.5.5'
uci -q add_list dhcp.@dnsmasq[0].server='119.29.29.29'
# 不强行缓存 1 小时：CDN 调度和故障切换会被拖慢（dnsmasq 手册明确不建议）
uci -q set dhcp.@dnsmasq[0].min_cache_ttl='0'
# DHCP 下发双 DNS：dnsmasq 挂了设备自动退到 223.5.5.5
uci -q delete dhcp.lan.dhcp_option
uci -q add_list dhcp.lan.dhcp_option='6,192.168.2.1,223.5.5.5'
# 三台绕过设备静态租约：nikki 的 lan_access_control 按 IP 匹配，IP 漂移会失效
add_host() {
	uci -q add dhcp host >/dev/null
	uci -q set dhcp.@host[-1].name="$1"
	uci -q set dhcp.@host[-1].mac="$2"
	uci -q set dhcp.@host[-1].ip="$3"
	uci -q set dhcp.@host[-1].leasetime='infinite'
}
add_host lenovo-c4030  00:25:ab:7e:c2:b6 192.168.2.205
add_host pc-avemujica  00:e0:4c:68:68:9e 192.168.2.226
add_host desktop-k7lc6 74:56:3c:e2:f1:8e 192.168.2.147
uci commit dhcp
exit 0
UDEOF

# --- 91: nikki 参数预置（enabled=0，刷机后填订阅再启用，避免空订阅崩溃）---
cat > "$UD/91-nikki-base" <<'UDEOF'
#!/bin/sh
# 关键：先不启用。订阅链接是敏感信息不进固件，空订阅启动会失败并残留 nft 规则
uci -q set nikki.config.enabled='0'
# tcp_mode/udp_mode 在 proxy 段（不在 mixin），tun_enabled/dns_mode 在 mixin 段
# 默认 tun_enabled=1 / dns_mode=fake-ip / tcp_mode=redirect / udp_mode=tun，全部要显式改
uci -q set nikki.mixin.tun_enabled='0'
uci -q set nikki.mixin.dns_mode='redir-host'
uci -q set nikki.proxy.tcp_mode='tproxy'
uci -q set nikki.proxy.udp_mode='tproxy'
uci -q set nikki.proxy.bypass_china_mainland_ip='1'
uci -q set nikki.proxy.bypass_china_mainland_ip6='1'
# CS2: UDP 27015-27050 永不进代理（hijack.ut 按空格 split，逗号会生成非法 nft）
uci -q set nikki.proxy.proxy_tcp_dport='1-27014 27051-65535'
uci -q set nikki.proxy.proxy_udp_dport='1-27014 27051-65535'
# 内存调优（纯字节，LuCI datatype=uinteger 不接受带单位）
uci -q set nikki.procd.env_go_mem_limit='83886080'
uci -q set nikki.procd.env_go_max_procs='2'
# 三台绕过设备必须排在通配段之前（hijack.ut 按 uci 段顺序遍历并生成 nft 规则）
while uci -q get nikki.@lan_access_control[0] >/dev/null 2>&1; do
	uci -q delete nikki.@lan_access_control[0]
done
add_lan() {
	uci -q add nikki lan_access_control >/dev/null
	uci -q set nikki.@lan_access_control[-1].enabled='1'
	uci -q add_list nikki.@lan_access_control[-1].ip="$1"
	uci -q add_list nikki.@lan_access_control[-1].mac="$2"
	uci -q set nikki.@lan_access_control[-1].proxy='0'
	uci -q set nikki.@lan_access_control[-1].dns='0'
}
add_lan 192.168.2.205 00:25:ab:7e:c2:b6
add_lan 192.168.2.226 00:e0:4c:68:68:9e
add_lan 192.168.2.147 74:56:3c:e2:f1:8e
uci -q add nikki lan_access_control >/dev/null
uci -q set nikki.@lan_access_control[-1].enabled='1'
uci -q set nikki.@lan_access_control[-1].proxy='1'
uci -q set nikki.@lan_access_control[-1].dns='1'
uci commit nikki
exit 0
UDEOF

# --- 92: 系统基础（MTU / 调频 / watchwan / sqm 接口修正）---
cat > "$UD/92-sys-tuning" <<'UDEOF'
#!/bin/sh
# 光猫 PPPoE 拨号，上游 MTU 1492；显式写死防 DHCP 不下发 option 26
uci -q set network.wan.mtu='1492'
uci -q set network.wan6.mtu='1492'
uci commit network
# pbuf(START=95) 会覆盖 cpufreq(START=15)，两处都要写
uci -q set pbuf.opt.scaling_governor='schedutil'
uci -q set cpufreq.cpufreq.governor0='schedutil'
uci commit pbuf
uci commit cpufreq
# 固件默认 sqm 段绑了不存在的 eth1，改成 wan（保持 enabled=0 不自动启用）
if uci -q get sqm.@queue[0] >/dev/null 2>&1; then
	uci -q set sqm.@queue[0].interface='wan'
	uci commit sqm
fi
# watchwan：WAN 协商速率监测（只记日志，不干预）
cat > /etc/watchwan.sh <<'WAN'
#!/bin/sh
sp=$(cat /sys/class/net/wan/speed 2>/dev/null)
[ "$sp" = "-1" ] && exit 0
[ "$sp" = "1000" ] && exit 0
logger -t watchwan "WAN negotiated ${sp:-?} Mb/s (expect 1000)"
echo "$(date '+%F %T') $sp" >> /tmp/watchwan.log
WAN
chmod +x /etc/watchwan.sh
# cron(START=50) 启动时 crontabs 为空会直接 return 1，所以此处必须先写入
mkdir -p /etc/crontabs
printf '*/5 * * * * /etc/watchwan.sh\n' > /etc/crontabs/root
exit 0
UDEOF

echo "AX6 uci-defaults added (90-dns-base / 91-nikki-base / 92-sys-tuning)"

# 27k dnsmasq 分流清单已移除：DNS 分流由 mihomo 的 nameserver-policy（订阅自带 rule-set）承担，
# dnsmasq 只做 DHCP + 转发到 127.0.0.1#1053，不再维护域名表
