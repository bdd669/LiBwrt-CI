include $(TOPDIR)/rules.mk

PKG_NAME:=easytier
PKG_VERSION:=2.7.2
PKG_RELEASE:=1

# AX6 (aarch64) 官方预编译包：走 OpenWrt 标准下载器并做 SHA256 校验
PKG_SOURCE:=easytier-linux-aarch64-v$(PKG_VERSION).zip
PKG_SOURCE_URL:=https://github.com/EasyTier/EasyTier/releases/download/v$(PKG_VERSION)
PKG_HASH:=61e122eb92a778f8128629ebf4e606ba9f16adf1ca734e0b8a120cef0cd22234

# zip 内顶层目录固定为 easytier-linux-aarch64，与 PKG_BUILD_DIR 保持一致，走默认解包逻辑
PKG_BUILD_DIR:=$(BUILD_DIR)/easytier-linux-aarch64

include $(INCLUDE_DIR)/package.mk

# 官方二进制经 UPX 压缩，strip 会破坏文件，关闭本包 strip（与官方 Makefile 一致）
RSTRIP:=:

define Package/easytier
	SECTION:=net
	CATEGORY:=Network
	TITLE:=EasyTier mesh VPN (core + cli, config.toml mode)
	URL:=https://github.com/EasyTier/EasyTier
	DEPENDS:=@(aarch64||arm||x86_64||mipsel||mips) +kmod-tun
endef

define Package/easytier/description
	Minimal EasyTier package: easytier-core, easytier-cli, clean procd init script and example templates.
	Disabled by default on boot; no pre-populated config.toml.
	Configure via LuCI (Services -> EasyTier) or /etc/easytier/config.toml.
endef

define Package/easytier/conffiles
/etc/easytier/config.toml
endef

define Build/Compile
endef

define Package/easytier/install
	$(INSTALL_DIR) $(1)/usr/bin
	$(INSTALL_BIN) $(PKG_BUILD_DIR)/easytier-core $(1)/usr/bin/easytier-core
	$(INSTALL_BIN) $(PKG_BUILD_DIR)/easytier-cli $(1)/usr/bin/easytier-cli
	$(INSTALL_DIR) $(1)/etc/init.d
	$(INSTALL_BIN) ./files/etc/init.d/easytier $(1)/etc/init.d/easytier
	$(INSTALL_DIR) $(1)/etc/easytier
	$(INSTALL_DATA) ./files/etc/easytier/router.toml.example $(1)/etc/easytier/router.toml.example
	$(INSTALL_DATA) ./files/etc/easytier/phone.toml.example $(1)/etc/easytier/phone.toml.example
endef

define Package/easytier/postinst
#!/bin/sh
# 默认不开机自启，由用户在 LuCI 或命令行按需开启
if [ -n "$${IPKG_INSTROOT}" ]; then
	rm -f "$${IPKG_INSTROOT}"/etc/rc.d/S*easytier "$${IPKG_INSTROOT}"/etc/rc.d/K*easytier
fi
exit 0
endef

$(eval $(call BuildPackage,easytier))
