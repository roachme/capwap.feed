include $(TOPDIR)/rules.mk

PKG_NAME:=capwap-wtp
PKG_VERSION:=0.1.0
PKG_RELEASE:=1

PKG_BUILD_DIR:=$(BUILD_DIR)/$(PKG_NAME)-$(PKG_VERSION)

PKG_SOURCE_PROTO:=git
PKG_SOURCE_URL:=https://github.com/roachme/capwap-wtp.git
PKG_SOURCE_VERSION:=0.1.1
PKG_SOURCE_DATE:=2026-12-26
PKG_MIRROR_HASH:=

include $(INCLUDE_DIR)/package.mk

define Package/capwap-wtp
  SECTION:=net
  CATEGORY:=Network
  TITLE:=CAPWAP Wireless Termination Point (WTP) Daemon
  DEPENDS:=+libuci +libubox +libiwinfo +libopenssl +libpcap
endef

define Package/capwap-wtp/description
  RFC 5415/5416 CAPWAP Wireless Termination Point (WTP) daemon for OpenWrt.
endef

define Package/capwap-wtp/conffiles
/etc/config/capwap-wtp
endef

# Package source is cloned from the git tag in PKG_SOURCE_URL by the OpenWrt
# download step; no local checkout is used.
define Build/Compile
	$(MAKE) -C $(PKG_BUILD_DIR) \
		CC="$(TARGET_CC)" \
		AR="$(TARGET_AR)" \
		CFLAGS="$(TARGET_CFLAGS) $(TARGET_CPPFLAGS) -I$(STAGING_DIR)/usr/include -DUSE_OPENWRT" \
		LDFLAGS="$(TARGET_LDFLAGS) -L$(STAGING_DIR)/usr/lib" \
		PLATFORM=openwrt
endef

define Package/capwap-wtp/install
	$(INSTALL_DIR) $(1)/usr/sbin
	$(INSTALL_BIN) $(PKG_BUILD_DIR)/build/wtp $(1)/usr/sbin/capwap-wtp

	$(INSTALL_DIR) $(1)/etc/config
	$(INSTALL_CONF) ./files/capwap-wtp.config $(1)/etc/config/capwap-wtp

	$(INSTALL_DIR) $(1)/etc/init.d
	$(INSTALL_BIN) ./files/capwap-wtp.init $(1)/etc/init.d/capwap-wtp
endef

$(eval $(call BuildPackage,capwap-wtp))
