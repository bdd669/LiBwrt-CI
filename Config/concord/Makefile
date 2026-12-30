# SPDX-License-Identifier: MIT
# Concord 实验核心包：仅用于 exp/nikki-concord 实验分支，不进入稳定线。
# 复用 Nikki RS 的 init/UCI/LuCI，只替换底层代理核心。

include $(TOPDIR)/rules.mk

PKG_NAME:=concord
PKG_VERSION:=0.1.1.3
PKG_RELEASE:=1

# 上游 Release tag: v0.1.1+3；资产名使用点分隔版本（0.1.1.3）
# 注意：aarch64 资产 SHA256 已与 concord 官方 release digest 核对。
# 注意：OpenWrt 元数据扫描（dump）阶段 ARCH 为空；此时按 aarch64 取值，
# 否则 $(error) 会让扫描认定本包不存在（TEST 不受影响，正式编译会缺包）。
ifeq ($(ARCH),)
  CONCORD_TRIPLE:=aarch64-unknown-linux-musl
  CONCORD_SHA256:=b719544edbfd738bdb9582b32f2dc68800036606dc4ff15b57f9fc19280966a7
else ifeq ($(ARCH),x86_64)
  CONCORD_TRIPLE:=x86_64-unknown-linux-musl
  CONCORD_SHA256:=1f85177be6808a7234d942f03fffb730a955ac2160d0ca9c3426abd50faae066
else ifneq ($(filter aarch64%,$(ARCH)),)
  CONCORD_TRIPLE:=aarch64-unknown-linux-musl
  CONCORD_SHA256:=b719544edbfd738bdb9582b32f2dc68800036606dc4ff15b57f9fc19280966a7
else
  $(error Concord 预编译包仅支持 x86_64 / aarch64，当前 ARCH=$(ARCH))
endif

PKG_SOURCE:=concord-v$(PKG_VERSION)-$(CONCORD_TRIPLE).tar.gz
PKG_SOURCE_URL:=https://github.com/concord-net/concord/releases/download/v0.1.1%2B3
PKG_HASH:=$(CONCORD_SHA256)
PKG_BUILD_DIR:=$(BUILD_DIR)/$(PKG_NAME)-$(PKG_VERSION)

# 上游二进制已 stripped，禁止 OpenWrt 再 strip（避免不必要改写）
RSTRIP:=:
PKG_LICENSE:=GPL-3.0-or-later
PKG_MAINTAINER:=experimental (LiBwrt-CI)

include $(INCLUDE_DIR)/package.mk

# 预编译 musl 二进制动态依赖 libstdc++.so.6 / libgcc_s.so.1 / libc.so
# libstdcpp 为 OpenWrt 包名；libgcc 为 GCC runtime 包（已由 target default 选中）
define Package/concord
  SECTION:=net
  CATEGORY:=Network
  TITLE:=Concord proxy core (Clash-compatible, experimental)
  URL:=https://github.com/concord-net/concord
  DEPENDS:=+libstdcpp +libgcc +ca-bundle
endef

define Package/concord/description
  Concord is a Rust Clash-compatible proxy core. Experimental Nikki Concord
  build: replaces clash-rs while keeping the Nikki RS shell, UCI, LuCI and
  nftables/TPROXY integration. The optional libconcord_tsnet.so is not
  installed (no tsnet/Tailscale mesh support in this minimal experiment).
endef

# 上游 tar.gz 根目录直接是 concord、libconcord_tsnet.so、LICENSE、
# THIRD_PARTY_NOTICES.md、dist.json，没有顶层目录；默认解包会落到
# $(PKG_BUILD_DIR)/..，因此显式解到 PKG_BUILD_DIR。
define Build/Prepare
	rm -rf $(PKG_BUILD_DIR)
	mkdir -p $(PKG_BUILD_DIR)
	tar -xzf $(DL_DIR)/$(PKG_SOURCE) -C $(PKG_BUILD_DIR)
	[ -f "$(PKG_BUILD_DIR)/concord" ] || { echo "ERROR: Concord tar 中缺少 concord 二进制" >&2; exit 1; }
	chmod 0755 "$(PKG_BUILD_DIR)/concord"
endef

define Build/Compile
	true
endef

define Package/concord/install
	$(INSTALL_DIR) $(1)/usr/bin
	$(INSTALL_BIN) $(PKG_BUILD_DIR)/concord $(1)/usr/bin/concord
endef

$(eval $(call BuildPackage,concord))
