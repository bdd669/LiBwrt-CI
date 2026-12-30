# SPDX-License-Identifier: MIT
include $(TOPDIR)/rules.mk

PKG_NAME:=luci-app-ax6-maint
PKG_VERSION:=1.0.0
PKG_RELEASE:=1

LUCI_TITLE:=LuCI Support for Scheduled Reboot and Log Cleanup (default off)
LUCI_DEPENDS:=+luci-base
LUCI_PKGARCH:=all

define Package/luci-app-ax6-maint/conffiles
/etc/config/ax6-maint
endef

include $(TOPDIR)/feeds/luci/luci.mk

# call BuildPackage - OpenWrt buildroot signature
