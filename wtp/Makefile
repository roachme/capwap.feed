include $(TOPDIR)/rules.mk

PKG_NAME:=capwap-wtp
PKG_VERSION:=0.1.0
PKG_RELEASE:=1

PKG_SOURCE_PROTO:=git
PKG_SOURCE_URL:=https://github.com/roachme/capwap-wtp
PKG_SOURCE_VERSION:=v0.1.0
# For fast branch tracking during development, use a commit SHA or branch name,
# and generate PKG_MIRROR_HASH with: make package/capwap-wtp/check FIXUP=1
PKG_MIRROR_HASH:=skip

PKG_LICENSE:=MIT
PKG_MAINTAINER:=Your Name <you@example.com>

PKG_BUILD_PARALLEL:=1

include $(INCLUDE_DIR)/package.mk

# capwap-wtp builds against the libcapwap and common git submodules.
# OpenWrt does not fetch submodules during its git download, so initialize
# them here. .gitmodules uses relative URLs so this works over HTTPS too.
define Build/Prepare
	$(call Build/Prepare/Default)
	cd $(PKG_BUILD_DIR) && \
		git submodule sync && \
		git submodule update --init --recursive
endef

define Package/capwap-wtp
  SECTION:=net
  CATEGORY:=Network
  TITLE:=CAPWAP Wireless Termination Point (WTP) Daemon
  DEPENDS:=+libuci +libubox +libiwinfo +libopenssl
endef

define Package/capwap-wtp/description
  RFC 5415/5416 CAPWAP Wireless Termination Point (WTP) daemon for OpenWrt.
endef

define Package/capwap-wtp/conffiles
/etc/config/capwap-wtp
endef

# Pass OpenWrt platform flag and cross-compiler variables to your root Makefile
MAKE_FLAGS += \
	USE_OPENWRT=1 \
	CC="$(TARGET_CC)" \
	AR="$(TARGET_AR)" \
	CFLAGS="$(TARGET_CFLAGS) $(TARGET_CPPFLAGS)" \
	LDFLAGS="$(TARGET_LDFLAGS)"

define Package/capwap-wtp/install
	$(INSTALL_DIR) $(1)/usr/sbin
	$(INSTALL_BIN) $(PKG_BUILD_DIR)/build/wtp $(1)/usr/sbin/capwap-wtp

	$(INSTALL_DIR) $(1)/etc/config
	$(INSTALL_CONF) ./files/capwap-wtp.config $(1)/etc/config/capwap-wtp

	$(INSTALL_DIR) $(1)/etc/init.d
	$(INSTALL_BIN) ./files/capwap-wtp.init $(1)/etc/init.d/capwap-wtp
endef

$(eval $(call BuildPackage,capwap-wtp))
