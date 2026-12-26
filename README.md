# Redmi AX6 LibWrt 固件构建（LiBwrt-CI）

本仓库仅用于 **Redmi AX6**（IPQ8071，target `qualcommax/ipq807x`）的固件编译：基于 [LibWrt](https://github.com/LiBwrt/LibWrt) `25.12-nss` 分支，启用 Qualcomm NSS 硬件加速。固件**仅手动触发编译**，没有每天自动编译任务。

## 固件特性与默认配置

- **默认 LAN**：`192.168.2.1`（避开国内光猫常见的 `192.168.1.1` 网段冲突），WAN 侧 MTU 设为 1492 以适配 PPPoE。
- **LuCI 与密码**：argon 主题、简体中文；root 默认无密码，首次登录后请立即设置密码。默认开启自签 HTTPS（HTTP 自动跳转 HTTPS，`px5g-openssl` 开机生成证书），浏览器提示自签证书不受信任属正常现象。
- **WiFi 默认值**：SSID `LibWrt`，密码 `12345678`（PSK2/CCMP，国家码 CN）。**连接后请尽快在 LuCI「网络 → 无线」中修改默认密码并妥善保管。**
- **默认开启**：LuCI、NSS 硬件加速、cpufreq `schedutil` 调频（pbuf 收包队列已调优）。
- **默认关闭 / 未启用**：
  - **SQM**：内嵌 NSS fork 版 `nss-zk.qos`，SQM 默认关闭；开启前请按自家实际上下行带宽调整速率（预置参考值为 500000/4400 kbps）。
  - **nikki**、**easytier**：已编入固件，默认不启用，按需配置后开启。
  - **ttyd**（网页终端）：默认不自启以省内存，需要时在 LuCI 或执行 `/etc/init.d/ttyd start` 手动启动。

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
    Auto-Clean.yml    # 每天清理 14 天前的 workflow 运行记录（绝不删除 Release 和 tag）
    Cache-Clean.yml   # 手动清空全部 Actions 缓存（无定时，谨慎使用）
  scripts/            # 编译宿主工具链、Rust 预编译复用、i2c-tools 修正与构建报告脚本
Config/               # IPQ807X-WIFI-YES.txt（仅选 redmi_ax6-stock）、GENERAL.txt（通用包配置）、nss-zk.qos
Scripts/              # Packages.sh（拉取 argon/nikki/easytier）、Handles.sh（AX6 定制）、Settings.sh（默认 IP/WiFi/主题）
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

- **日期版本号命名**：Release tag 为 \`vYYYY.MM.DD-r<运行编号>\`，Release 标题为 \`Redmi AX6 vYYYY.MM.DD\`，固件文件名后缀包含 \`vYYYY.MM.DD\`（如 \`...-LiBwrt-25.12-nss-v2026.12.26.bin\`）。
- **出厂固化但默认不启用的配置**：首启 \`90-ax6-base\` 会预置 Nikki 的游戏友好参数（TProxy、关 TUN、redir-host、绕过中国大陆 IP，**出厂 \`enabled='0'\` 不开启**，也不修改 Nikki 的访问控制列表）；内嵌 EasyTier \`ET_RPC_PORTAL=127.0.0.1:15888\`（管理口只听本机）；内嵌 SQM fork（\`nss-zk.qos\` 去除了 tc 不支持的 ECN 传参）与预置参数（出厂 SQM 默认关闭）。
- **内置脚本 \`nikki-health-url.sh\`**：首启自动加入 \`root\` cron（每 5 分钟），用于将 Nikki URLTest 组的测速地址设为 HTTPS 并排除机场信息节点、给 mihomo 补 \`+.lan → 127.0.0.1\` 本地解析；若重启后订阅重下覆盖了默认值，cron 会在 5 分钟内自动修正并热重载。
- **mihomo-meta 版本**：在 \`Handles.sh\` 中固定为 1.19.36（git 源码包使用 \`PKG_MIRROR_HASH:=skip\`）。
