# Redmi AX6 LibWrt 固件构建（LiBwrt-CI）

本仓库仅用于 **Redmi AX6**（IPQ8071，target `qualcommax/ipq807x`）的固件编译：基于 [LibWrt](https://github.com/LiBwrt/LibWrt) `25.12-nss` 分支，启用 Qualcomm NSS 硬件加速。固件**仅手动触发编译**，没有每天自动编译任务。

避坑与历次 bug 记录见 [Docs/AX6-避坑记录.md](Docs/AX6-避坑记录.md)。

> 当前 `exp/nikki-concord` 实验分支：保留 Nikki RS 外壳（UCI/LuCI/nftables/TPROXY），核心由 clash-rs 换为 **Concord 0.1.1.3（aarch64 musl）**，默认关闭、无订阅/密钥；与 `exp/nikki-rs`（Nikki RS/clash-rs）和稳定主线分开。设计/测试/风险见 [Docs/Nikki-Concord实验.md](Docs/Nikki-Concord实验.md)。

## 固件特性与默认配置

- **默认 LAN**：`192.168.2.1`（避开国内光猫常见的 `192.168.1.1` 网段冲突），WAN 侧 MTU 设为 1492 以适配 PPPoE。
- **LuCI 与密码**：argon 主题、简体中文；root 默认无密码，首次登录后请立即设置密码。保持 LibWrt 上游默认仅 HTTP（未预置自签 HTTPS 与 `px5g`，需要时可自行开启）；不编入 dropbear SSH，使用 LuCI 的 ttyd 网页终端管理。
- **WiFi 默认值**：保持 LibWrt 上游固件默认（不固化个人 SSID/密码）。**注意：上游默认开启无线、SSID `LibWrt` 且无密码（`encryption='none'`），首次开机后请立即在 LuCI「网络 → 无线」设置 WPA2/WPA3 密码或关闭不用的频段。**
- **默认开启**：LuCI、NSS 硬件加速、cpufreq `schedutil` 调频（pbuf 收包队列已调优）。
- **默认关闭 / 未启用**：
  - **SQM**：内嵌 AX6 fork 优化版 `nss-zk.qos`（去除 tc 不支持的 ECN 报错噪音），默认关闭且不预置接口/脚本/速率；启用时在 LuCI 选接口 `wan`、脚本 `nss-zk.qos`，并填写自家上下行带宽。
  - **nikki-rs + concord**：Nikki RS 外壳 + Concord 实验内核，默认不启用，按需配置后开启（仅 `exp/nikki-concord` 实验线）。
  - **easytier**：已编入极简命令行包（无 LuCI），默认不启用；参考 `/etc/easytier/router.toml.example`（路由器）和 `phone.toml.example`（手机等）生成 `/etc/easytier/config.toml`，再执行 `/etc/init.d/easytier enable && /etc/init.d/easytier start`。
  - **ttyd**（网页终端）：默认不自启以省内存；可在 LuCI 中启用后直接使用网页终端（无需 SSH）。

## 手动触发编译

### 命令行（GitHub CLI）

在仓库目录下执行：

```bash
# 正常编译 AX6 固件（main 分支）
gh workflow run QCA-ALL.yml --ref main

# 可选：追加 CONFIG 配置，或只生成配置文件不编译固件
gh workflow run QCA-ALL.yml --ref main -f PACKAGE="CONFIG_PACKAGE_xxx=y"
gh workflow run QCA-ALL.yml --ref main -f TEST=true
```

### GitHub 网页

进入仓库 **Actions → QCA-ALL → Run workflow**，选择 `main` 分支运行。`PACKAGE` 用于临时追加软件包 `.config` 项，`TEST` 为 `true` 时只输出配置文件、不编译固件。

## 目录结构

```text
.github/
  workflows/
    QCA-ALL.yml       # 唯一编译入口：AX6 参数矩阵、并发锁与最小权限，调用 WRT-CORE
    WRT-CORE.yml      # 可复用编译核心：环境准备、拉源码、定制、编译、打包与 Release、缓存轮换
    Cache-Clean.yml   # 手动清空全部 Actions 缓存（无定时，谨慎使用）
  scripts/            # 编译宿主工具链、Rust 预编译复用、i2c-tools 修正与构建报告脚本
Config/               # IPQ807X-WIFI-YES.txt（仅选 redmi_ax6-stock）、GENERAL.txt（通用包配置）、nss-zk.qos、easytier/、patches/
Scripts/              # Packages.sh（拉取 argon/nikki-rs 并复制本地 easytier/concord 包）、Handles.sh（AX6 定制）、Settings.sh（默认 IP/WiFi/主题）
README.md             # 本说明
```

## Release 产物选择说明

每次发布会自动打上 `IPQ807X-WIFI-YES-LiBwrt-25.12-nss-<日期时间>` 标签。由于 `Config/IPQ807X-WIFI-YES.txt` 只勾选 `redmi_ax6-stock`，Release 只上传该设备的 sysupgrade / factory 固件、`Config-*.txt`（配置备份）和 `SHA256SUMS` 校验文件。

- **已刷机日常升级**：选 **`redmi_ax6-stock-squashfs-sysupgrade`**（完整文件名形如 `qualcommax-ipq807x-redmi_ax6-stock-squashfs-sysupgrade-LiBwrt-...bin`），在 LuCI 或命令行 `sysupgrade` 升级。
- **大分区 U-Boot 说明**：`redmi_ax6-stock` 采用 SMEM 动态分区表，不写死旧分区偏移，**兼容已扩容大分区的 U-Boot**（大分区 U-Boot 下 rootfs 可用空间更大，UBI 动态划分）。刷入大分区 U-Boot 后的首次刷机或 U-Boot 恢复用 `redmi_ax6-stock-squashfs-factory.ubi`。
- **刷机安全提醒**：刷 U-Boot / 切换分区布局属底层高风险操作，务必先备份 ART（无线校准/授权信息）等关键分区；从非 SMEM 动态分区布局的旧固件迁移时，请按对应刷机教程核对分区表，不要直接盲刷。

### 校验和验证

将固件与 `SHA256SUMS` 下载到同一目录后执行：

```bash
sha256sum -c --ignore-missing SHA256SUMS
```

## 常用运维命令

```bash
# 查看最近编译状态 / 跟踪当前运行
gh run list --workflow=QCA-ALL.yml --limit 5
gh run watch

# 查看失败日志
gh run view --log-failed

# 查看历史 Release
gh release list

# 手动清空编译缓存（清空后下次全量重编约需 100 分钟，慎用）
gh workflow run Cache-Clean.yml --ref main
```

## 版本号与内置默认值（维护说明）

- **日期版本号命名**：Release tag `IPQ807X-WIFI-YES-LiBwrt-25.12-nss-<日期时间>`，Release 标题 `Redmi AX6 v<YYYY.MM.DD>`，固件文件名后缀含构建时间戳。
- **固化项已精简到最少**：
  - LAN `192.168.2.1`（仅改 `config_generate` 默认值，无首启脚本）；
  - `90-ax6-base` 只保留两项：WAN/wan6 MTU `1492`、禁用冲突的 `set-irq-affinity`；
  - 不预置 LuCI HTTPS/redirect_https、`px5g`、sysctl 文件、SQM 队列接口/脚本、无线参数（均用 LibWrt 上游默认）。
  - `90-ax6-base` 走 OpenWrt uci-defaults 原生机制（执行后自删）；保留配置升级时它会重新执行并覆盖 MTU/irq 设置，**请使用 `sysupgrade -n` 干净刷机**。
- **内嵌软件与版本**：
  - LibWrt 源码与 feeds 每次编译直接拉取目标分支最新提交；argon/EasyTier 编译时查询 GitHub 最新稳定 Release（实际版本写入 Release Notes，API 失败回退固定值）；当前 `exp/nikki-concord` 分支的 Nikki RS 外壳固定 `v1.0.9`（commit `5436f9c…`，配套 `Config/patches/nikki-rs-concord.patch`），稳定 `exp/nikki-rs` 分支保持自动追最新；
  - 本分支代理核心使用本地 `Config/concord/Makefile` 的 Concord `0.1.1.3`（aarch64 musl tar.gz，SHA256 `b719544e…`，依赖 `libstdcpp`/`libgcc`/`ca-bundle`；不安装 `libconcord_tsnet.so`）；`clash-rs` 不再编入；
  - EasyTier 使用仓库内自维护极简包 `Config/easytier`（无 LuCI、无在线脚本，按 Release asset 的 SHA256 digest 校验）；
  - SQM 内嵌 AX6 fork 优化版 `nss-zk.qos`（去除 tc 不支持的 ECN 传参报错噪音），编译期替换 feed 包源（无重复副本）并保留 hotplug 修复补丁；出厂不预置 SQM 接口/脚本/速率。

## 干净刷机与 EasyTier 配置说明

1. 干净刷机：`sysupgrade -n`（不保留配置），刷后先设 root 密码、开启并设置无线，再在 LuCI 按需配置 Nikki RS 与 SQM。
2. EasyTier 无 LuCI 页面，可通过 LuCI 的 ttyd 网页终端编辑 `/etc/easytier/config.toml`（无需 SSH）。包内已提供两份模板，`REPLACE_ME_*` 占位值必须改掉，否则 init 拒绝启动：
   - 路由器：`cp /etc/easytier/router.toml.example /etc/easytier/config.toml`
   - 手机/电脑：参考 `phone.toml.example`，网络名、密钥、对等节点列表与路由器一致，虚拟 IP 用同网段不同地址（模板为 `10.144.144.2/24`）
   - Android 客户端如不支持导入 TOML，按手机模板里的字段手动填写即可。
   ```sh
   /etc/init.d/easytier enable && /etc/init.d/easytier start
   /etc/init.d/easytier status
   easytier-cli node && easytier-cli peer && easytier-cli route
   ```
3. RPC 默认只监听 `127.0.0.1:15888`，不要在防火墙或公网放行该端口；日常查看用上一条命令或 ttyd 网页终端即可（无需 SSH）。
4. 防火墙 zone 已不需要：路由器模板设置 `[flags] use_smoltcp = true`，子网代理走 EasyTier 用户态协议栈，免配置 OpenWrt 防火墙 zone（代价是 TCP 转发走用户态，性能略低于内核转发；如果改为 `false` 走内核转发，需自行在防火墙放行 `easytier0`）。
