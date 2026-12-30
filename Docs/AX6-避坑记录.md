# Redmi AX6（LibWrt 25.12-nss）避坑记录

本文记录本仓库历次踩坑、已修复 bug、实测结论与维护注意事项，供后续维护者/刷机者避坑。  
目标设备：Redmi AX6（IPQ8071，`qualcommax/ipq807x`，`redmi_ax6-stock`，大分区 SMEM）。  
**当前开发版本：`v1.0`**（开发分支 `exp/v13`，代理方案为 Nikki RS 外壳 + Concord 内核）。自 `v1.0` 起重新统一版本号（Release tag `v1.0`、标题 `Redmi AX6 v1.0`），不再使用早期小模型阶段的 `v11`/`v12`/`v13` 与 `r` 编号；下文中出现的历史版本保留原名并属旧编号记录。

---

## 一、已修复的 bug / 坑

### 1. ttyd 默认自启 + root 空密码 = LAN 免密 root shell
- 现象：`/rom/etc/config/ttyd` 无 `enable` 项，`/etc/init.d/ttyd` 默认 `enable:bool:1`，全新刷机 root 空密码时 7681 端口在 `br-lan` 监听。
- 修复：`Scripts/Handles.sh` 在编译期改写 `feeds/packages/utils/ttyd/files/ttyd.config`，静态写入 `option enable '0'`。
- 使用：ttyd 包和 LuCI 页面保留，需要用网页终端时在 LuCI 启用；不要忘记首次开机先设置 root 密码。

### 2. 上游 SQM hotplug 环境变量泄漏 / wan6 触发误重启
- 现象：标准 `sqm-scripts` 的 `/etc/hotplug.d/iface/11-sqm` 在调用 `/usr/lib/sqm/run.sh` 时未清理 `ACTION/INTERFACE/DEVICE`，`wan6 ifup` 时 `nss-zk.qos` 的 hotplug guard 用 `ifb@wan6` 查队列报 `tc` 错误，并触发整套 SQM 重启。
- 修复：仓库内 `Config/patches/sqm-scripts-11-sqm.patch`，编译期注入 `feeds/packages/net/sqm-scripts/patches/001-ax6-hotplug-env.patch`：
  - 只处理绑定了当前逻辑接口 `$INTERFACE` 的 SQM queue；
  - 子 shell `unset ACTION INTERFACE DEVICE` 后再执行 `run.sh`；
  - 已用 5 个场景 mock 验证（wan ifup/ifdown、wan6 ifup/ifdown、lan ifdown、PPPoE 物理设备名）。

### 3. EasyTier 原 LuCI/init 臃肿与供应链风险
- 现象：`luci-app-easytier` 的 init 约 6 万字节，包含 ghproxy 镜像、`curl -k` 无校验下载、看门狗循环；只被它依赖的 Lua 全家桶也一起进镜像。
- 修复：删除 `luci-app-easytier` 与强选 Lua 依赖，改用仓库内自维护极简包 `Config/easytier`：
  - 仅安装 `easytier-core`、`easytier-cli`、init.d 和两份模板；
  - init 只读取 `/etc/easytier/config.toml`，固定 `-r 127.0.0.1:15888`，缺配置或仍有 `REPLACE_ME` 占位值时拒绝启动；
  - `Config/easytier/Makefile` 固定 EasyTier `2.7.2` + `PKG_HASH`（已与 GitHub Release asset digest 核对一致）。

### 4. EasyTier 预编译二进制 strip / zip 解包路径
- 官方 aarch64 zip 的二进制经 UPX 压缩，不能给 strip；已加 `RSTRIP:=:`。
- zip 顶层目录是 `easytier-linux-aarch64/`，LibWrt 默认 `unzip -d $(PKG_BUILD_DIR)/..` 会解到 `build_dir/easytier-linux-aarch64`；已把 `PKG_BUILD_DIR` 设为 `$(BUILD_DIR)/easytier-linux-aarch64` 对齐，避免找不到二进制。

### 5. mihomo 追最新时 `PKG_MIRROR_HASH:=skip`
- 旧做法在线把 `mihomo-meta/Makefile` 改成最新 tag 并跳过哈希校验，存在供应链风险。
- 修复：改为 GitHub 最新**稳定 Release** 查询 + 失败回退固定版本；argon/Nikki 用 tag commit 校验；EasyTier 用 Release asset SHA256。  
  注意：当前实验分支的 Nikki RS 不再包含 `mihomo-meta`；稳定主线保留原 Nikki 时该逻辑仍适用。

### 6. `WRT_PACKAGE` 多行输入不会换行
- 现象：手动触发工作流输入的多行配置若用字面 `\n` 分隔，原 `Settings.sh` 直接 `printf` 会变成一行坏配置。
- 修复：`printf '%s\n' "$WRT_PACKAGE" | sed 's/\\n/\n/g' >> ./.config`。

### 7. 第三方 Action / Token 权限
- 删除 `Auto-Clean.yml`（使用第三方 `ophub/delete-releases-workflows@main` 并持 write 权限）；
- 所有 `uses:` 固定到 commit SHA；`checkout` 设 `persist-credentials: false`；
- 移除 job 级 `GITHUB_TOKEN` 环境变量，仅在 `cache-rollover` 和 `Custom Packages` 步骤按需提供；
- `cache-rollover` 单独声明 `contents: read, actions: write`；
- TEST 上传 artifact 名加 `run_attempt` 防重跑冲突。

### 8. SQM fork 与重复副本
- `Config/nss-zk.qos` 是 AX6 fork 优化版（去除 tc 不支持的 ECN 参数，消除启动报错噪音），编译期直接替换 `feeds/sqm_scripts_nss/sqm-scripts-nss/files/nss-zk.qos` 并做 `cmp` 校验。
- 不再复制到 `/usr/share/sqm-ax6/`，也不在首启脚本里再 `cp`。
- 出厂不预置 SQM UCI（`enabled=0`、不写接口/脚本/速率）；启用时在 LuCI 选接口 `wan`、脚本 `nss-zk.qos`。SQM 手动设置已确认可接受。

### 9. 首启脚本与保留配置升级
- `90-ax6-base` 只保留两项：WAN/wan6 MTU 1492、禁用冲突的 `set-irq-affinity`；删除 `.ax6-base.done` 标记和 `sysupgrade.conf` 追加。
- uci-defaults 原生机制会执行后自删；**但保留配置升级时它仍会重跑并覆盖网络/MTU 设置**，所以更新固件请用 `sysupgrade -n` 干净刷机后手动配置。
- LAN `192.168.2.1` 只通过 `Settings.sh` 修改 `config_generate` 默认值，避开光猫 `192.168.1.1`。

### 10. 精简默认组件/内核选项时的坑
- 已裁剪：USB/外接存储相关 kmod、automount、e2fsprogs、f2fs-tools、losetup；`dropbear`（本固件用 ttyd 替代 SSH）；`luci-app-argon-config` 空包；`6rd` 与未使用的 NSS 协议 offload 模块；`luci` 元包改 `luci-light`（去掉 package-manager UI）；内核 `KALLSYMS/DEBUG_INFO/DEBUG_INFO_BTF` 关闭；mihomo/yq 注入 Go `-s -w`。
- **不能乱删的依赖**（实测依赖关系）：
  - `ethtool` 被 `kmod-qca-nss-ecm` 依赖；
  - `libbpf1`/`libelf1` 被 `ip-full` 依赖；
  - `kmod-qrtr*`/`kmod-mhi-bus`/`kmod-qcom-qmi-helpers` 被 `ath11k` 依赖；
  - `kmod-bonding`/`kmod-vxlan`/`kmod-nat46`/`kmod-pptp` 被 ECM /NSS 依赖；
  - `kmod-net-selftests` 被 `kmod-dsa` 依赖；`kmod-nft-fullcone` 被 `firewall4` 依赖；
  - `block-mount` 提供 `/sbin/block`，涉及启动挂载，保留。
- 关 `KALLSYMS` 后内核 oops 无符号栈，调试困难；需要排查内核崩溃时临时改回 `=y`。
- **目标 DEFAULT_PACKAGES 陷阱**：LibWrt 的 `target/linux/qualcommax/Makefile` 把 `autocore/automount/cpufreq/e2fsprogs/f2fs-tools/losetup/luci/uboot-envtools/wpad-openssl/大量 NSS 模块` 等加进默认包。
  - USB 等 `=n` 能成功移除；但 `luci` 若只写 `luci-light=y` 而不显式写 `CONFIG_PACKAGE_luci=n`，会被目标默认包拉回，并顺带带进 `luci-app-package-manager`；
  - `default-settings` 的 `DEPENDS:=+luci` 也会把 luci 元包拉回；`Handles.sh` 已将其改为 `+luci-light`（保留 default-settings-chn 与中文翻译）；
  - `Scripts/Settings.sh` 也会在 GENERAL 之后追加 `CONFIG_PACKAGE_luci=y`，已改为 `luci-light=y` + `luci=n`；
  - `dropbear=n` 在 defconfig 后可能变成 `CONFIG_PACKAGE_dropbear=m`（`=m` 表示编译但不装入镜像，不是 `=y`；对比旧版固件为 `=y` 才真正装入）。

### 12. uboot-envtools 不能删（S99bootcount 需要 fw_setenv）
- 首次刷入 Nikki RS 实验固件日志出现：`/etc/rc.d/S99bootcount: /etc/rc.common: line 28: fw_setenv: not found`（两次）。
- 原因：LibWrt 的 `target/linux/qualcommax/ipq807x/base-files/etc/init.d/bootcount` 对 `redmi,ax6-stock` 执行 `fw_setenv flag_ota_reboot 0` 和 `fw_setenv flag_boot_success 1`；删掉 `uboot-envtools` 后脚本仍在但命令缺失。
- 修复：`Config/GENERAL.txt` 重新保留 `CONFIG_PACKAGE_uboot-envtools=y`（约 33KB），不要为省体积删它。

### 13. Nikki RS / clash-rs 不支持 rcode:// DNS 策略
- 现象：启用 Nikki RS 并选择 Kitty 订阅后，`core.log` 报：
  `dns.nameserver-policy['rule-set:route-reject,adblock,category-ads-all']: DNS nameserver [0] unsupported scheme: rcode`
  导致 `clash-rs` 启动失败、服务退出。
- 原因：订阅 YAML 的 `dns.nameserver-policy` 使用 mihomo 专属 `rcode://success`，clash-rs 不支持该 scheme。
- 临时修复（实测生效）：
  - `/etc/nikki-rs/mixin.yaml` 覆盖该 key：
    ```yaml
    dns:
      nameserver-policy:
        "rule-set:route-reject,adblock,category-ads-all":
          - 223.5.5.5
    ```
  - UCI 设置 `nikki-rs.mixin.mixin_file_content=1`、`nikki-rs.config.profile=subscription:<订阅section名>`、`enabled=1`、`boot_start=1`；
  - 重启后 `clash-rs` 正常运行，DNS 返回 fake-IP（198.18.0.3）、google/cloudflare HTTP 200、7890 代理 HTTP 200。
- 注意：订阅每次启动会重新下载并带回归属 rcode 的策略；mixin 覆盖会保留，但若删除 mixin 或更新订阅后未覆盖会复现。等 clash-rs 支持 rcode 或改用无 rcode 的订阅后可去掉此覆盖。

### 11. 无线与 HTTPS 行为变化
- 按用户要求无线保持 LibWrt 上游默认：**radio 开启、SSID `LibWrt`、无密码**。公开固件首次开机请务必设置 WPA2/WPA3 密码。
- 已移除自签 HTTPS、`redirect_https` 和 `px5g-openssl`，保持上游 HTTP 默认。
- 默认不编入 dropbear SSH；应急管理只能用 LuCI + ttyd（或重新加回 `CONFIG_PACKAGE_dropbear=y`）。

---

### 14. EasyTier 默认 info 日志会把完整配置（含 network_secret）打到 syslog
- 现象：`easytier-core` 启动时默认 info 级别打印完整 TOML，包含 `network_secret` 明文，出现在 `logread`/syslog。
- 修复：`Config/easytier/files/etc/init.d/easytier` 的 procd command 增加 `--console-log-level warn`，避免启动配置明文入日志。
- 注意：刷入旧版/未修固件后若已启动过 EasyTier，`logread` 里可能已有一条含密钥的日志，导出日志/发论坛前先清理或避免贴出；必要时更换 network_secret。

## 二、实测结论（AX6 现网）

- **MTU**：WAN 为 1492 时 IPv4/IPv6 大包均可通；临时改成 1500 时 1500 字节包 100% 静默丢包（无 ICMP 报错），1492 包正常。结论：PPPoE/光猫链路必须保留 1492，不能依赖默认 1500。测试后已恢复 1492。
- **DNS 链路**：`nft` 的 `lan_dns_hijack` 将局域网 53 重定向到 `mihomo :1053`；mihomo DNS 已启用缓存和 `nameserver-policy`；dnsmasq 仅供本机/例外。无需 SmartDNS/MosDNS 等额外 DNS 插件。
- **Nikki 模式**：现网为 `tcp_mode=tproxy`、`udp_mode=tproxy`、IPv4/IPv6 代理和 DNS 劫持开启、TUN 关闭；负载正常。继续使用 TPROXY，不建议开 TUN（413MB 内存/CPU/gVisor 成本更高）。
- **内存/体积**（旧固件实测）：`/rom` 40.5M 已 100% 占满；`mihomo` 60M、`yq` 12.2M、`easytier-core` 6M、`easytier-cli` 2M、`/lib/modules` 9.3M。后续裁剪主要目标就是这些大头。
- **EasyTier 配置模板**：路由器端用 `router.toml.example`（`use_smoltcp = true` 免防火墙 zone），手机/电脑端用 `phone.toml.example`；`REPLACE_ME_NETWORK_NAME`/`REPLACE_ME_NETWORK_SECRET`/`REPLACE_ME_PUBLIC_NODE` 必须替换，且两端网络名、密钥、对等节点列表一致，虚拟 IP 同网段不同地址。

---

## 三、构建维护注意事项

1. `Packages.sh` 默认按 GitHub 最新稳定 Release 拉取 argon/Nikki RS（实验分支），失败回退固定版本；本地调试可 `TRACK_LATEST=0` 强制固定。
2. `Packages.sh` 用 `git ls-remote` 校验 tag commit；若上游移动 tag 会报错退出；EasyTier 使用 Release asset 的 `digest` 更新 `PKG_HASH`，拿不到 digest 则回退固定版本（不会跳过哈希）。
3. `Handles.sh` 顺序依赖 `Packages.sh` 已克隆好第三方包（目前给 `yq` 注入 `GO_PKG_LDFLAGS:=-s -w`；若切回 mihomo 主线也会自动匹配 `mihomo-meta/Makefile`）。
4. 实验分支 Nikki RS：`Config/GENERAL.txt` 使用 `luci-app-nikki-rs`/`nikki-rs`/`clash-rs`，去掉了 `luci-app-nikki`/`nikki`/`mihomo-meta`；Nikki RS 仍依赖 `yq`。`clash-rs/Makefile` 下载的 minimal 预编译二进制带 SHA256，已在 Makefile 里固定。
5. 不要同时编进 Nikki/Clashoo/HomeProxy 等多个透明代理插件；它们会争抢 fw4/nftables 链和 DNS 端口。
6. `Config/easytier/` 与 `Config/patches/` 是新增目录，提交/推送时必须 `git add`；`.gitignore` 若忽略需检查。
7. 未经过完整编译验证前不要直接发布 Release；至少先跑 `TEST=true` 核对 `.config`，再完整编译检查镜像大小/启动日志/RSS。

---

## 四、发布前验证清单

- [ ] `TEST=true` 成功，`Config-*.txt` 包含预期包，无 Nikki/mihomo 残留（实验分支应为 `nikki-rs`/`clash-rs`）。
- [ ] 完整编译成功，确认 `clash-rs` minimal 下载 hash 校验通过、SQM patch 自动应用、ttyd 默认 `enable=0`。
- [ ] 刷机（`sysupgrade -n`）后：LAN 192.168.2.1、WAN MTU 1492、无线默认开启、LuCI 正常、root 密码先设置。
- [ ] Nikki RS 加订阅后 TPROXY/DNS 正常，`clash-rs` RSS 明显低于旧 mihomo 74MB；确认订阅节点协议/规则兼容。
- [ ] SQM 启用选 `wan`+`nss-zk.qos`，填写 500000/4400 或实际带宽，检查无 `tc` 报错。
- [ ] EasyTier 两份模板填好并启动，`easytier-cli node/peer/route` 正常，手机经 `router.toml` 的 `use_smoltcp=true` 访问内网。
- [ ] 内存/`dmesg`/负载正常，NSS/ECM 无崩溃；如禁用 KALLSYMS 导致排障困难，临时恢复内核符号配置。


---

## 五、Nikki RS 实验构建记录（旧编号归档）

- 分支：`exp/nikki-rs`
- 最终完整编译 run：`52527018292`（成功）
- Release：`v2026.12.29-r38`（旧编号 v11 / r38）
- 固件体积：sysupgrade 旧版（旧编号 `v2026.12.27`）48,118,031 字节 → 新版 38,441,231 字节（约 -9.7MB / -20%）
- `.config` 已确认：`luci-light=y`、`luci=m`、`luci-app-package-manager=m`、`dropbear=m`、`nikki-rs=y`、`clash-rs=y`、`luci-app-nikki-rs=y`、`yq=y`；旧 `nikki`/`mihomo-meta` 未选中
- LuCI 插件清单：`luci-app-cpufreq`、`luci-app-firewall`、`luci-app-nikki-rs`、`luci-app-sqm`、`luci-app-ttyd`、`luci-theme-argon`、`luci-theme-bootstrap`
- 刷机后待验证：你的 Clash/Clash YAML 订阅在 `clash-rs` 下节点协议与策略组兼容性、`clash-rs` 实际 RSS vs 旧 mihomo 约 74MB、Nikki RS 的 TPROXY/DNS 规则与 EasyTier 共存
- 失败回退：用 `main` 的稳定 Nikki 固件重新刷回（`sysupgrade -n`）
