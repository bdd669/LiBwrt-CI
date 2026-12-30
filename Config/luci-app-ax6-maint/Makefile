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

define Package/luci-app-ax6-maint/postinst
#!/bin/sh
# 默认不开机自启；启用定时任务后通过 crontab 执行，无需 S*ax6-maint
if [ -n "$${IPKG_INSTROOT}" ]; then
	rm -f "$${IPKG_INSTROOT}"/etc/rc.d/S*ax6-maint "$${IPKG_INSTROOT}"/etc/rc.d/K*ax6-maint
else
	rm -f /tmp/luci-indexcache.*
	rm -rf /tmp/luci-modulecache/
	/etc/init.d/rpcd reload 2>/dev/null
fi
exit 0
endef

include $(TOPDIR)/feeds/luci/luci.mk

# call BuildPackage - OpenWrt buildroot signature
