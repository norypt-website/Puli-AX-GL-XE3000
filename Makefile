include $(TOPDIR)/rules.mk

PKG_NAME:=norypt-privacy
PKG_VERSION:=2.0.0
PKG_RELEASE:=1
PKG_LICENSE:=MIT
PKG_LICENSE_FILES:=LICENSE
PKG_BUILD_DIR:=$(BUILD_DIR)/$(PKG_NAME)-$(PKG_VERSION)

include $(INCLUDE_DIR)/package.mk

define Package/norypt-privacy
  SECTION:=net
  CATEGORY:=Network
  TITLE:=NORYPT Privacy -- Boot-time identity randomization for GL-XE3000
  DEPENDS:=+rpcd +jshn +jsonfilter
  URL:=https://github.com/norypt-website/Puli-AX-GL-XE3000
  PKGARCH:=all
endef

define Package/norypt-privacy/description
  Boot-time IMEI, Wi-Fi BSSID, and WAN MAC randomization for the
  GL-iNet Puli AX (GL-XE3000). Includes web panel at /norypt/, CLI, and sysupgrade persistence.
endef

define Package/norypt-privacy/conffiles
/etc/config/norypt
endef

define Build/Prepare
	mkdir -p $(PKG_BUILD_DIR)
	$(CP) ./src $(PKG_BUILD_DIR)/
endef

define Build/Compile
endef

define Package/norypt-privacy/install
	$(INSTALL_DIR) $(1)/etc/init.d
	$(INSTALL_BIN) $(PKG_BUILD_DIR)/src/init.d/norypt \
	               $(1)/etc/init.d/norypt
	$(INSTALL_BIN) $(PKG_BUILD_DIR)/src/init.d/norypt-ram $(1)/etc/init.d/norypt-ram

	$(INSTALL_DIR) $(1)/etc/config
	$(INSTALL_DATA) $(PKG_BUILD_DIR)/src/config/norypt \
	                $(1)/etc/config/norypt

	$(INSTALL_DIR) $(1)/etc/norypt
	$(INSTALL_BIN) $(PKG_BUILD_DIR)/src/modules/*.sh $(1)/etc/norypt/
	$(INSTALL_DATA) $(PKG_BUILD_DIR)/src/db/*.db $(1)/etc/norypt/
	$(INSTALL_DATA) $(PKG_BUILD_DIR)/src/config/norypt $(1)/etc/norypt/defaults

	$(INSTALL_DIR) $(1)/etc/hotplug.d/iface
	$(INSTALL_BIN) $(PKG_BUILD_DIR)/src/hotplug.d/99-norypt-wan \
	               $(1)/etc/hotplug.d/iface/99-norypt-wan

	$(INSTALL_DIR) $(1)/usr/bin
	$(INSTALL_BIN) $(PKG_BUILD_DIR)/src/bin/norypt \
	               $(1)/usr/bin/norypt

	$(INSTALL_DIR) $(1)/www/cgi-bin
	$(INSTALL_BIN) $(PKG_BUILD_DIR)/src/cgi-bin/norypt.cgi \
	               $(1)/www/cgi-bin/norypt.cgi

	$(INSTALL_DIR) $(1)/www/norypt
	$(INSTALL_DATA) $(PKG_BUILD_DIR)/src/www/index.html $(1)/www/norypt/
	$(INSTALL_DATA) $(PKG_BUILD_DIR)/src/www/style.css  $(1)/www/norypt/
	$(INSTALL_DATA) $(PKG_BUILD_DIR)/src/www/app.js     $(1)/www/norypt/
	$(INSTALL_DATA) $(PKG_BUILD_DIR)/src/www/logo.png   $(1)/www/norypt/
endef

# OpenWrt's default_postinst enables and starts the init script itself.
define Package/norypt-privacy/postinst
#!/bin/sh
[ -n "$${IPKG_INSTROOT}" ] || sh /etc/norypt/setup.sh
exit 0
endef

define Package/norypt-privacy/prerm
#!/bin/sh
[ -n "$${IPKG_INSTROOT}" ] && exit 0
/etc/init.d/norypt stop 2>/dev/null
/etc/init.d/norypt disable 2>/dev/null
/etc/init.d/norypt-ram disable 2>/dev/null
sh /etc/norypt/privacy.sh undo
rm -f /etc/nginx/gl-conf.d/norypt.conf
[ -f /etc/sysupgrade.conf ] && sed -i '/norypt/d' /etc/sysupgrade.conf
exit 0
endef

$(eval $(call BuildPackage,norypt-privacy))
