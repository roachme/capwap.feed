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
	# Mirror edits from the live source mount into the build dir with --delete,
	# so the build dir is always an exact copy of host changes. Unlike the old
	# `tar | tar -xf`, --delete removes files that no longer exist upstream, so a
	# stale or corrupt file left in build_dir (e.g. a junk line in wtp.c) can
	# never survive a rebuild and break compilation.
	rsync -a --delete --exclude=build --exclude='*.o' --exclude=.git \
	    --exclude='ipkg-*' --exclude='apk-*' \
	    $(CAPWAP_SRC)/ $(PKG_BUILD_DIR)/
	rm -f $(PKG_BUILD_DIR)/common/pcap.c
endef

define Build/Compile
	$(MAKE) -C $(PKG_BUILD_DIR) CC="$(TARGET_CC) -DCW_OPENWRT" AR="$(TARGET_AR)" \
		PLATFORM=openwrt \
		CPPFLAGS="$(TARGET_CPPFLAGS)" \
		LDFLAGS="$(TARGET_LDFLAGS)"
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
