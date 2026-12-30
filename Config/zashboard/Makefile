# SPDX-License-Identifier: MIT
# 固定版本 Zashboard 静态面板包（dist-no-fonts 轻量版，默认不启用；启用后挂载到 Concord external-ui）。

include $(TOPDIR)/rules.mk

PKG_NAME:=zashboard
PKG_VERSION:=3.30.0
PKG_RELEASE:=1

PKG_SOURCE:=dist-no-fonts.zip
PKG_SOURCE_URL:=https://github.com/Zephyruso/zashboard/releases/download/v$(PKG_VERSION)
PKG_HASH:=ec794e7c4daf4c839ecbc0a1292fdaf7bc7a6e3e4a4ce284db2b32379145c278
PKG_BUILD_DIR:=$(BUILD_DIR)/$(PKG_NAME)-$(PKG_VERSION)

PKG_LICENSE:=MIT
PKG_MAINTAINER:=LiBwrt-CI

include $(INCLUDE_DIR)/package.mk

define Package/zashboard
  SECTION:=net
  CATEGORY:=Network
  TITLE:=Zashboard static Web UI for Concord (pinned v$(PKG_VERSION), default off)
  URL:=https://github.com/Zephyruso/zashboard
  PKGARCH:=all
endef

define Package/zashboard/description
  Pinned Zashboard static dashboard (dist-no-fonts) installed to
  /usr/share/nikki-rs/zashboard as read-only baseline for Concord external-ui
  and rollback recovery. Disabled by default in nikki-rs UCI.
endef

define Build/Prepare
	rm -rf $(PKG_BUILD_DIR)
	mkdir -p $(PKG_BUILD_DIR)/ui
	if [ -x "$(STAGING_DIR_HOST)/bin/unzip" ]; then \
		$(STAGING_DIR_HOST)/bin/unzip -q $(DL_DIR)/$(PKG_SOURCE) -d $(PKG_BUILD_DIR)/ui; \
	else \
		unzip -q $(DL_DIR)/$(PKG_SOURCE) -d $(PKG_BUILD_DIR)/ui; \
	fi
	if [ ! -f "$(PKG_BUILD_DIR)/ui/index.html" ] && [ -f "$(PKG_BUILD_DIR)/ui/dist/index.html" ]; then \
		mv $(PKG_BUILD_DIR)/ui/dist $(PKG_BUILD_DIR)/ui-root && rm -rf $(PKG_BUILD_DIR)/ui && mv $(PKG_BUILD_DIR)/ui-root $(PKG_BUILD_DIR)/ui; \
	fi
	[ -f "$(PKG_BUILD_DIR)/ui/index.html" ] || { echo "ERROR: Zashboard archive missing index.html" >&2; exit 1; }
	[ -d "$(PKG_BUILD_DIR)/ui/assets" ] || { echo "ERROR: Zashboard archive missing assets/" >&2; exit 1; }
	printf 'v%s\n' "$(PKG_VERSION)" > "$(PKG_BUILD_DIR)/ui/VERSION"
endef

define Build/Compile
	true
endef

define Package/zashboard/install
	$(INSTALL_DIR) $(1)/usr/share/nikki-rs/zashboard
	$(CP) $(PKG_BUILD_DIR)/ui/. $(1)/usr/share/nikki-rs/zashboard/
endef

$(eval $(call BuildPackage,zashboard))
