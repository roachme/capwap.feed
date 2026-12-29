include $(TOPDIR)/rules.mk

PKG_NAME:=capwap-wtp
PKG_VERSION:=0.1.1
PKG_RELEASE:=1

# Source tree to build from; wtp/dev.sh mounts the working copy here.
CAPWAP_SRC?=/src/capwap-wtp

include $(INCLUDE_DIR)/package.mk

define Package/capwap-wtp
  SECTION:=net
  CATEGORY:=Network
  TITLE:=CAPWAP Wireless Termination Point (WTP) Daemon
  DEPENDS:=+libuci +libubus
endef

define Package/capwap-wtp/description
  RFC 5415/5416 CAPWAP Wireless Termination Point (WTP) daemon for OpenWrt.
endef

define Package/capwap-wtp/conffiles
/etc/config/capwap-wtp
endef

define Build/Prepare
	mkdir -p $(PKG_BUILD_DIR)
	cd $(CAPWAP_SRC) && tar --exclude=build --exclude='*.o' --exclude=.git -cf - . | tar -xf - -C $(PKG_BUILD_DIR)
	rm -f $(PKG_BUILD_DIR)/common/pcap.c
endef

define Build/Compile
	$(MAKE) -C $(PKG_BUILD_DIR) CC="$(TARGET_CC) -DCW_OPENWRT" AR="$(TARGET_AR)" PLATFORM=openwrt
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
