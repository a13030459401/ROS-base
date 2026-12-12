#!/bin/bash
#=================================================
shopt -s extglob

sed -i '$a src-git kiddin9 https://github.com/kiddin9/op-packages.git;main' feeds.conf.default
sed -i "/telephony/d" feeds.conf.default

sed -i "s?targets/%S/packages?targets/%S/\$(LINUX_VERSION)?" include/feeds.mk

sed -i '/	refresh_config();/d' scripts/feeds

sed -i "s?git.openwrt.org/\(project\|feed\)?github.com/openwrt?g" feeds.conf.default

./scripts/feeds update -a

# Fetch net/nps (npc) from ImmortalWrt openwrt-24.10 packages feed if missing in 25.12 feed
if [ ! -d feeds/packages/net/nps ]; then
	nps_tmp="$(mktemp -d)"
	if git clone --depth 1 -b openwrt-24.10 --filter=blob:none --sparse https://github.com/immortalwrt/packages.git "$nps_tmp"; then
		git -C "$nps_tmp" sparse-checkout init --cone
		git -C "$nps_tmp" sparse-checkout set net/nps
		if [ -d "$nps_tmp/net/nps" ]; then
			mkdir -p feeds/packages/net
			cp -a "$nps_tmp/net/nps" feeds/packages/net/nps
		fi
	fi
	rm -rf "$nps_tmp"
fi

if [ -f feeds/packages/net/nps/Makefile ]; then
	python3 - <<'PY'
import pathlib

nps_mk = pathlib.Path("feeds/packages/net/nps/Makefile")
txt = nps_mk.read_text(encoding="utf-8")
if "GO_PKG_LDFLAGS:=-s -w" not in txt:
    txt = txt.replace(
        "include $(INCLUDE_DIR)/package.mk",
        "GO_PKG_LDFLAGS:=-s -w\nRSTRIP:=:\n\ninclude $(INCLUDE_DIR)/package.mk",
        1,
    )
if "upx -9" not in txt:
    txt = txt.replace(
        "\t$$(INSTALL_BIN) $$(PKG_INSTALL_DIR)/usr/bin/$(1) $$(1)/usr/bin/",
        "\t$$(INSTALL_BIN) $$(PKG_INSTALL_DIR)/usr/bin/$(1) $$(1)/usr/bin/\n\tupx -9 -q $$(1)/usr/bin/$(1) || true",
        1,
    )
nps_mk.write_text(txt, encoding="utf-8")
PY
	./scripts/feeds update -i packages
fi

# Strip Kwrt promo links, fix cpubench undefined fallback, and localize Overview status cards in feeds/kiddin9 luci-mod-status
STATUS_INC_DIR="feeds/kiddin9/luci-mod-status/htdocs/luci-static/resources/view/status/include"
if [ -d "$STATUS_INC_DIR" ]; then
	python3 - <<'PY'
import pathlib, re

inc_dir = pathlib.Path("feeds/kiddin9/luci-mod-status/htdocs/luci-static/resources/view/status/include")

sys_js = inc_dir / "10_system.js"
if sys_js.is_file():
    txt = sys_js.read_text(encoding="utf-8")
    txt = txt.replace(
        "(cpuinfo.cpuinfo || boardinfo.system) + ' ' + cpubench.cpubench",
        "(cpuinfo.cpuinfo || boardinfo.system || '') + (cpubench.cpubench ? ' ' + cpubench.cpubench : '')",
    )
    txt = re.sub(
        r"\n\t\tif \(uci\.get\('system', '@system\[0\]', 'links'\) !== '0'\) \{.*?\n\t\t\}\n",
        "\n",
        txt,
        flags=re.S,
    )
    sys_js.write_text(txt, encoding="utf-8")

stats_js = inc_dir / "08_stats.js"
if stats_js.is_file():
    txt08 = stats_js.read_text(encoding="utf-8")
    if "ZH_TR" not in txt08 and txt08.startswith("'use strict';\n'require baseclass';"):
        tr_helper = """'use strict';
'require baseclass';

const ZH_TR = {
\t'Status': '状态',
\t'Internet': '互联网',
\t'Connected': '已连接',
\t'Disconnected': '已断开',
\t'IP': 'IP 地址',
\t'Loading network stats...': '正在加载网络统计...',
\t'download': '下载',
\t'upload': '上传',
\t'downloaded': '已下载',
\t'uploaded': '已上传',
\t'Peak': '峰值',
\t'RAM': '内存',
\t'STORAGE': '存储',
\t'CPU TEMP': 'CPU 温度',
\t'UPTIME': '运行时间',
\t'phone': '电话',
\t'Off': '已关闭',
\t'On': '已开启',
\t'Ringing': '振铃中',
\t'In call': '通话中'
};

function isZhLang() {
\tconst lang = String(
\t\t(typeof L !== 'undefined' && L.env && L.env.lang) ||
\t\tdocument.documentElement?.getAttribute('lang') ||
\t\t''
\t).toLowerCase();
\treturn lang === '' || lang.indexOf('zh') === 0;
}

function zhTr(s) {
\tconst t = _(s);
\tif (t && t !== s) return t;
\tif (isZhLang() && ZH_TR[s]) return ZH_TR[s];
\treturn t || s;
}"""
        txt08 = txt08.replace("'use strict';\n'require baseclass';", tr_helper, 1)
        txt08 = txt08.replace(
            "const units = ['Bps','Kbps','Mbps','Gbps'];\n\tlet i = 0;\n\twhile (bps >= 1000 && i < units.length - 1) { bps /= 1000; i++; }\n\treturn { number: bps.toFixed(i > 0 ? 1 : 0), unit: units[i] + '/s' };",
            "const units = ['bps','Kbps','Mbps','Gbps'];\n\tlet i = 0;\n\twhile (bps >= 1000 && i < units.length - 1) { bps /= 1000; i++; }\n\treturn { number: bps.toFixed(i > 0 ? 1 : 0), unit: units[i] };",
        )
        txt08 = txt08.replace(
            "if (d > 0) return d + 'd ' + h + 'h';\n\tif (h > 0) return h + 'h ' + m + 'm';\n\treturn m + 'm ' + (sec % 60) + 's';",
            "if (isZhLang()) {\n\t\tif (d > 0) return d + '天 ' + h + '小时';\n\t\tif (h > 0) return h + '小时 ' + m + '分';\n\t\treturn m + '分 ' + (sec % 60) + '秒';\n\t}\n\tif (d > 0) return d + 'd ' + h + 'h';\n\tif (h > 0) return h + 'h ' + m + 'm';\n\treturn m + 'm ' + (sec % 60) + 's';",
        )
        idx = txt08.find("// ─── State")
        if idx > 0:
            txt08 = txt08[:idx] + re.sub(r"\b_\(", "zhTr(", txt08[idx:])
        stats_js.write_text(txt08, encoding="utf-8")

mem_js = inc_dir / "20_memory.js"
if mem_js.is_file():
    t20 = mem_js.read_text(encoding="utf-8")
    t20 = t20.replace(
        "_('Swap used')",
        "(function(s){var t=_(s);if(t&&t!==s)return t;var l=String((typeof L!=='undefined'&&L.env&&L.env.lang)||document.documentElement?.getAttribute('lang')||'').toLowerCase();return (!l||l.indexOf('zh')===0)?'已用交换区':(t||s);})('Swap used')",
    )
    mem_js.write_text(t20, encoding="utf-8")

dhcp_js = inc_dir / "40_dhcp.js"
if dhcp_js.is_file():
    t40 = dhcp_js.read_text(encoding="utf-8")
    for orig, zh in [("Client rate limit", "客户端限速"), ("Expired", "已过期")]:
        t40 = t40.replace(
            f"_('{orig}')",
            f"(function(s){{var t=_(s);if(t&&t!==s)return t;var l=String((typeof L!=='undefined'&&L.env&&L.env.lang)||document.documentElement?.getAttribute('lang')||'').toLowerCase();return (!l||l.indexOf('zh')===0)?'{zh}':(t||s);}})('{orig}')",
        )
    dhcp_js.write_text(t40, encoding="utf-8")
PY
fi

# Fix mihomo/.prepare.sh and strip+UPX mihomo & sing-box (preserve -checklinkname=0 on sing-box)
if [ -f feeds/kiddin9/mihomo/.prepare.sh ]; then
	cat > feeds/kiddin9/mihomo/.prepare.sh <<'EOF'
#!/bin/sh
upx -9 -q "$3" || true
exit 0
EOF
	chmod +x feeds/kiddin9/mihomo/.prepare.sh
fi

python3 - <<'PY'
import pathlib

mihomo_mk = pathlib.Path("feeds/kiddin9/mihomo/Makefile")
if mihomo_mk.is_file():
    txt = mihomo_mk.read_text(encoding="utf-8")
    if "RSTRIP:=:" not in txt:
        txt = txt.replace(
            "include $(INCLUDE_DIR)/package.mk",
            "GO_PKG_LDFLAGS:=-s -w\nRSTRIP:=:\n\ninclude $(INCLUDE_DIR)/package.mk",
            1,
        )
        mihomo_mk.write_text(txt, encoding="utf-8")

sb_mk = pathlib.Path("feeds/kiddin9/sing-box/Makefile")
if sb_mk.is_file():
    txt = sb_mk.read_text(encoding="utf-8")
    if "GO_PKG_LDFLAGS:=-checklinkname=0" in txt and "-s -w" not in txt:
        txt = txt.replace("GO_PKG_LDFLAGS:=-checklinkname=0", "GO_PKG_LDFLAGS:=-checklinkname=0 -s -w", 1)
    elif "-s -w" not in txt:
        txt = txt.replace(
            "include $(INCLUDE_DIR)/package.mk",
            "GO_PKG_LDFLAGS += -s -w\n\ninclude $(INCLUDE_DIR)/package.mk",
            1,
        )
    if "RSTRIP:=:" not in txt:
        txt = txt.replace(
            "include $(INCLUDE_DIR)/package.mk",
            "RSTRIP:=:\n\ninclude $(INCLUDE_DIR)/package.mk",
            1,
        )
    if "upx -9" not in txt:
        txt = txt.replace(
            "\t$(call GoPackage/Package/Install/Bin,$(1))",
            "\t$(call GoPackage/Package/Install/Bin,$(1))\n\tupx -9 -q $(1)/usr/bin/sing-box || true",
            1,
        )
    sb_mk.write_text(txt, encoding="utf-8")
PY

# Port local HTTP/CSS/default-theme fixes to Vantage theme & app
python3 - <<'PY'
import pathlib, re

vantage_app_dir = pathlib.Path("feeds/kiddin9/luci-app-vantage/htdocs/luci-static/resources/view/vantage")
old_load_css = """var cssPromise = null;
function loadCss() {
\tif (cssPromise) return cssPromise;
\tcssPromise = fetch(L.resource('vantage/app.css') + '?v=' + L.env.resource_version).then(function(r) { return r.ok ? r.text() : ''; }).then(function(text) {
\t\tif (!text || !('adoptedStyleSheets' in document) || typeof CSSStyleSheet !== 'function') return;
\t\tvar sheet = new CSSStyleSheet();
\t\tsheet.replaceSync(text);
\t\tdocument.adoptedStyleSheets = document.adoptedStyleSheets.concat([ sheet ]);
\t}).catch(function() {});
\treturn cssPromise;
}"""

new_load_css = """var cssPromise = null;
function loadCss() {
\tif (cssPromise) return cssPromise;
\tvar href = L.resource('vantage/app.css') + '?v=' + L.env.resource_version;
\tif (!('adoptedStyleSheets' in document) || typeof CSSStyleSheet !== 'function') {
\t\tcssPromise = new Promise(function(resolve) {
\t\t\tvar link = document.createElement('link');
\t\t\tlink.rel = 'stylesheet';
\t\t\tlink.href = href;
\t\t\tlink.onload = link.onerror = function() { resolve(); };
\t\t\tdocument.head.appendChild(link);
\t\t});
\t\treturn cssPromise;
\t}
\tcssPromise = fetch(href).then(function(r) { return r.ok ? r.text() : ''; }).then(function(text) {
\t\tif (!text) return;
\t\tvar sheet = new CSSStyleSheet();
\t\tsheet.replaceSync(text);
\t\tdocument.adoptedStyleSheets = document.adoptedStyleSheets.concat([ sheet ]);
\t}).catch(function() {});
\treturn cssPromise;
}"""

if vantage_app_dir.is_dir():
    for js_file in sorted(vantage_app_dir.glob("*.js")):
        txt = js_file.read_text(encoding="utf-8")
        if old_load_css in txt:
            js_file.write_text(txt.replace(old_load_css, new_load_css), encoding="utf-8")

css_path = pathlib.Path("feeds/kiddin9/luci-theme-vantage/htdocs/luci-static/vantage/vantage.css")
if css_path.is_file():
    css = css_path.read_text(encoding="utf-8")
    css = css.replace(
        ".vt-login-page {\n\tdisplay: flex; align-items: center; justify-content: center;\n\tpadding: var(--sp-4);\n}",
        ".vt-login-page {\n\tposition: relative;\n\tmin-height: 100vh;\n\tmin-height: 100dvh;\n\tbox-sizing: border-box;\n\tdisplay: flex;\n\talign-items: center;\n\tjustify-content: center;\n\tpadding: var(--sp-4);\n\toverflow-x: hidden;\n}",
    )
    css = css.replace(
        "background-image: url('/luci-static/vantage/pattern.svg');\n\tbackground-size: 440px auto;\n\tbackground-position: center;\n\topacity: 0.4;",
        "background-image: url('pattern.svg');\n\tbackground-size: 440px auto;\n\tbackground-position: center;\n\topacity: 0.4;\n\tpointer-events: none;\n\tz-index: 0;",
    )
    css_path.write_text(css, encoding="utf-8")

uci_vantage = pathlib.Path("feeds/kiddin9/luci-theme-vantage/root/etc/uci-defaults/30_luci-theme-vantage")
if uci_vantage.is_file():
    uci_vantage.write_text(
        "#!/bin/sh\n"
        "uci -q set luci.themes.Vantage=/luci-static/vantage || exit 1\n"
        "uci -q set luci.main.mediaurlbase=/luci-static/vantage\n"
        "uci -q delete luci.themes.Argon\n"
        "uci -q commit luci\n"
        "rm -f /etc/config/vantage_theme-opkg /etc/config/vantage_theme.apk-new\n"
        "exit 0\n",
        encoding="utf-8",
    )
PY

./scripts/feeds install -a -p kiddin9 -f
./scripts/feeds install -a

sed -i -e '$a /etc/bench.log' \
        -e '/\/etc\/profile/d' \
        -e '/\/etc\/shinit/d' \
        package/base-files/files/lib/upgrade/keep.d/base-files-essential
sed -i -e '/^\/etc\/profile/d' \
        -e '/^\/etc\/shinit/d' \
        package/base-files/Makefile

# Default LAN IP 192.168.6.1, hostname ROS, timezone Asia/Shanghai (CST-8)
sed -i "s/192.168.1/192.168.6/g" package/base-files/files/bin/config_generate
sed -i "s/hostname='OpenWrt'/hostname='ROS'/g" package/base-files/files/bin/config_generate
sed -i "s/timezone='GMT0'/timezone='CST-8'/g" package/base-files/files/bin/config_generate
sed -i "s/zonename='UTC'/zonename='Asia\/Shanghai'/g" package/base-files/files/bin/config_generate

sed -i 's/default "OpenWrt"/default "ROS"/g' package/base-files/image-config.in config/Config-images.in
sed -i -e 's/,OpenWrt)/,ROS)/g' include/version.mk

sed -i "s#false; \\\#true; \\\#" include/download.mk

wget -N https://github.com/immortalwrt/immortalwrt/raw/refs/heads/openwrt-25.12/package/kernel/linux/modules/video.mk -P package/kernel/linux/modules/
wget -N https://github.com/immortalwrt/immortalwrt/raw/refs/heads/openwrt-25.12/package/network/utils/nftables/patches/002-nftables-add-fullcone-expression-support.patch -P package/network/utils/nftables/patches/
wget -N https://github.com/immortalwrt/immortalwrt/raw/refs/heads/openwrt-25.12/package/libs/libnftnl/patches/001-libnftnl-add-fullcone-expression-support.patch -P package/libs/libnftnl/patches/
wget -N https://github.com/immortalwrt/immortalwrt/raw/refs/heads/openwrt-25.12/package/firmware/wireless-regdb/patches/600-custom-change-txpower-and-dfs.patch -P package/firmware/wireless-regdb/patches/
wget -N https://github.com/coolsnowwolf/lede/raw/refs/heads/master/package/system/fstools/patches/0200-ntfs3-with-utf8.patch -P package/system/fstools/patches/
wget -N https://github.com/immortalwrt/immortalwrt/raw/refs/heads/openwrt-25.12/config/Config-kernel.in -P config/

rm -rf package/libs/openssl package/network/services/ppp
git_clone_path openwrt-25.12 https://github.com/immortalwrt/immortalwrt package/libs/openssl package/network/services/ppp

echo "$(date +"%s")" >version.date
sed -i '/$(curdir)\/compile:/c\$(curdir)/compile: package/opkg/host/compile' package/Makefile
sed -i "s/option check_signature/# option check_signature/g" package/system/opkg/Makefile
grep -q "openwrt_kiddin9" package/system/opkg/files/customfeeds.conf 2>/dev/null || \
	echo "src/gz openwrt_kiddin9 https://dl.openwrt.ai/latest/packages/aarch64_cortex-a53/kiddin9" >> package/system/opkg/files/customfeeds.conf
sed -i "s/DEFAULT_PACKAGES:=/DEFAULT_PACKAGES:=luci-light luci-app-firewall luci-app-package-manager \
luci-base luci-compat luci-lib-ipkg ca-bundle curl zram-swap kmod-lib-zstd resolveip /" include/target.mk

sed -i "s/^.*vermagic$/\techo '1' > \$(LINUX_DIR)\/.vermagic/" include/kernel-defaults.mk

wget -N https://raw.githubusercontent.com/openwrt/packages/master/lang/golang/golang/Makefile -P feeds/packages/lang/golang/golang/

git_clone_path master https://github.com/coolsnowwolf/lede mv target/linux/generic/hack-6.12

wget -N https://raw.githubusercontent.com/coolsnowwolf/lede/master/target/linux/generic/pending-6.12/613-netfilter_optional_tcp_window_check.patch -P target/linux/generic/pending-6.12/

sed -i 's/max_requests 3/max_requests 20/g' package/network/services/uhttpd/files/uhttpd.config
sed -i "s/tty\(0\|1\)::askfirst/tty\1::respawn/g" target/linux/*/base-files/etc/inittab

date=$(date +%m.%d.%Y)
sed -i -e "/\(# \)\?REVISION:=/c\REVISION:=$date" -e '/VERSION_CODE:=/c\VERSION_CODE:=$(REVISION)' include/version.mk

sed -i 's/option timeout 30/option timeout 120/g' package/system/rpcd/files/rpcd.config

sed -i \
	-e "s/+\(luci\|luci-ssl\|uhttpd\)\( \|$\)/\2/" \
	-e "s/+nginx\( \|$\)/+nginx-ssl\1/" \
	-e 's/+python\( \|$\)/+python3/' \
	-e 's?../../lang?$(TOPDIR)/feeds/packages/lang?' \
	package/feeds/kiddin9/*/Makefile

# Remove default OpenWrt wifi-iface AP creation in mac80211.uc so ROS (l2tp-ng) auto-creates 30 Wi-Fi SSIDs
python3 - <<'PY'
import pathlib, re

uc_path = pathlib.Path("package/network/config/wifi-scripts/files/lib/wifi/mac80211.uc")
txt = uc_path.read_text(encoding="utf-8")

txt = txt.replace(
    "set ${s}.country='${country || ''}'\nset ${s}.num_global_macaddr='${num_global_macaddr || ''}'",
    "set ${s}.country='${country || \"CN\"}'\nset ${s}.num_global_macaddr='${num_global_macaddr || ''}'\nset ${s}.txpower='18'\nset ${s}.disabled='0'",
)

new_txt, n = re.subn(
    r"\nset \$\{si\}=wifi-iface\n.*?set \$\{si\}\.disabled='[^']*'\n",
    "\n",
    txt,
    flags=re.S,
)
assert n == 1, f"Expected 1 wifi-iface block replacement in mac80211.uc, got {n}"
assert "=wifi-iface" not in new_txt, "wifi-iface still present in mac80211.uc"
assert "=wifi-device" in new_txt, "wifi-device missing from mac80211.uc"
uc_path.write_text(new_txt, encoding="utf-8")
PY

rm -rf package/feeds/packages/jool package/feeds/routing/batman-adv
