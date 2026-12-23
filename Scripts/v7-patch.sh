#!/bin/bash
# ==========================================================
# V8 固件首启初始化
# 由 Packages.sh 在 feeds 就绪后调用，工作目录必须是 wrt/ 源码根
# 全部组件保持上游最新版，不做任何版本回退
# 触发标记: capture-build-error-v2
# ==========================================================
set -u

[ -f "./Makefile" ] || { echo "FATAL: v7-patch.sh 必须在源码根目录执行"; exit 1; }

UCI_DEF="./package/base-files/files/etc/uci-defaults"
mkdir -p "$UCI_DEF"

echo "== V8-0. 修 jdcloud_re-cs-02 的镜像依赖 =="
# 上游 ipq60xx.mk 的 DEVICE_PACKAGES 里写死了 luci-i18n-athena-led-zh-cn，
# 但 luci-app-athena-led 的 po/ 下只有英文，没有 zh_Hans 的 .po，
# 这个语言包永远不会被生成，apk 组装镜像时必然报 "no such package"，
# 最终挂在 include/image.mk:385 的 target-dir 规则上。直接摘掉即可，
# 界面本身仍是英文的 luci-app-athena-led，功能不受影响。
IMG_MK="./target/linux/qualcommax/image/ipq60xx.mk"
if [ -f "$IMG_MK" ]; then
	if grep -q "luci-i18n-athena-led-zh-cn" "$IMG_MK"; then
		sed -i 's/[[:space:]]*luci-i18n-athena-led-zh-cn//g' "$IMG_MK"
		echo "已从 DEVICE_PACKAGES 移除 luci-i18n-athena-led-zh-cn"
	else
		echo "ipq60xx.mk 中已无该依赖，跳过"
	fi
else
	echo "FATAL: 找不到 $IMG_MK"
	exit 1
fi

echo "== V8-00. 移除上游失效的 router-tool 补丁 =="
# 上游 luci-mod-status 的 admin_status/index.ut 已变更，003 补丁 hunk 失败导致 make 终止；
# 001/002 两个补丁保留，仅删除失效的外观对齐补丁，不影响功能。
rm -f "./package/emortal/luci-app-router-tool/patches/003-align-overview-port-traffic-counters.patch"

echo "== V8-0a. 修复 athena-led 双包文件冲突 =="
# zcracker 预编译的 athena-led 已自带 /etc/config/athena_led、/etc/init.d/athena_led、/usr/sbin/athena-led。
# 界面包（无论来自 feeds 还是克隆提取到 package/ 根目录）也带这三份文件，apk 安装会互相覆盖导致构建失败。
# 新版 luci.mk 自动安装 root/ 下文件，动态查找所有 luci-app-athena-led 目录并删除重复系统文件，只保留 LuCI 菜单/ACL/网页资源。
FOUND_ATH_DIRS=$(find ./package ./feeds -type d -name "luci-app-athena-led" 2>/dev/null || true)
if [ -n "$FOUND_ATH_DIRS" ]; then
	while IFS= read -r ATH_LED_DIR; do
		[ -n "$ATH_LED_DIR" ] || continue
		rm -f "$ATH_LED_DIR/root/etc/config/athena_led" \
		      "$ATH_LED_DIR/root/etc/init.d/athena_led" \
		      "$ATH_LED_DIR/root/usr/sbin/athena-led"
		ATH_LED_MK="$ATH_LED_DIR/Makefile"
		if [ -f "$ATH_LED_MK" ]; then
			awk 'BEGIN{skip=0} /^define Package\/\$\(PKG_NAME\)\/conffiles$/{skip=1;next} skip && /^endef$/{skip=0;next} !skip' "$ATH_LED_MK" > "$ATH_LED_MK.tmp" && mv "$ATH_LED_MK.tmp" "$ATH_LED_MK"
		fi
		echo "已移除 $ATH_LED_DIR 中重复的 config/init/sbin 文件"
	done <<< "$FOUND_ATH_DIRS"
else
	echo "WARN: 未找到 luci-app-athena-led 目录，跳过"
fi

echo "== V8-1. openssh 首启初始化 =="
# 出厂 sshd_config 是 22 端口 + PasswordAuthentication no（只认密钥），
# 22 已被 dropbear 占用，openssh 必须让开，否则两个服务抢端口谁都进不去。
# 2222 走 openssh（保活好），22 留 dropbear 作兜底。
cat << 'EOF_SSHD' > "$UCI_DEF/96-default-sshd"
#!/bin/sh
[ -n "$IPKG_INSTROOT" ] && exit 1
CFG=/etc/ssh/sshd_config
[ -s "$CFG" ] || exit 0
if grep -qE '^#?[[:space:]]*Port[[:space:]]+[0-9]+' "$CFG"; then
	sed -i -E 's/^#?[[:space:]]*Port[[:space:]]+[0-9]+/Port 2222/' "$CFG"
else
	echo 'Port 2222' >> "$CFG"
fi
sed -i 's/^PasswordAuthentication no/PasswordAuthentication yes/' "$CFG"
grep -q '^ClientAliveInterval' "$CFG" || echo 'ClientAliveInterval 30' >> "$CFG"
grep -q '^ClientAliveCountMax' "$CFG" || echo 'ClientAliveCountMax 3' >> "$CFG"
grep -q '^TCPKeepAlive' "$CFG" || echo 'TCPKeepAlive yes' >> "$CFG"
/etc/init.d/sshd enable 2>/dev/null
/etc/init.d/sshd restart 2>/dev/null
exit 0
EOF_SSHD
chmod +x "$UCI_DEF/96-default-sshd"

echo "== V10-2. 默认主题 MaoFan =="
# 仅在仍停留在 bootstrap/carbon 时改；保留配置升级不覆盖用户自己选过的主题
cat << 'EOF_THEME' > "$UCI_DEF/95-default-theme"
#!/bin/sh
[ -n "$IPKG_INSTROOT" ] && exit 1
[ -f /etc/config/luci ] || exit 0
CUR=$(uci -q get luci.main.mediaurlbase)
case "$CUR" in
	""|*/bootstrap|*/carbon)
		uci -q set luci.main.mediaurlbase='/luci-static/maofan'
		uci -q commit luci
		;;
esac
exit 0
EOF_THEME
chmod +x "$UCI_DEF/95-default-theme"

echo "== V8-3. athena-led 默认不点亮 =="
# 上游 athena_led.config 出厂就是 enabled '0'，init 的 start_service 读到 0 直接 return 1。
# 这里再兜一层：万一配置文件被 apk/opkg 升级逻辑换掉，首启也强制压回关闭。
cat << 'EOF_LEDOFF' > "$UCI_DEF/93-default-athena-led-off"
#!/bin/sh
[ -n "$IPKG_INSTROOT" ] && exit 1
if [ -f /etc/config/athena_led ]; then
	uci -q set athena_led.general.enabled='0'
	uci -q commit athena_led
fi
[ -x /etc/init.d/athena_led ] && /etc/init.d/athena_led stop 2>/dev/null
exit 0
EOF_LEDOFF
chmod +x "$UCI_DEF/93-default-athena-led-off"

echo "== V9-4. 静态 IP 绑定：已移除（干净固件不预置任何设备 MAC/IP，用户后续用配置包恢复） =="

echo "== V9-5. Watchcat 断网自动重启 WAN（6h 失败窗口，1m 检测一次） =="
cat << 'EOF_WATCHCAT' > "$UCI_DEF/92-default-watchcat"
#!/bin/sh
[ -n "$IPKG_INSTROOT" ] && exit 1
[ -f /etc/config/watchcat ] || exit 0
uci -q batch <<'EOUCI'
set watchcat.all_every=general
set watchcat.all_every.enabled='1'
set watchcat.all_every.mode='restart_iface'
set watchcat.all_every.period='6h'
set watchcat.all_every.pingperiod='1m'
set watchcat.all_every.pinghosts='223.5.5.5 119.29.29.29'
set watchcat.all_every.interface='wan'
set watchcat.all_every.reset_failure_timer='1'
EOUCI
uci -q commit watchcat
/etc/init.d/watchcat enable 2>/dev/null
exit 0
EOF_WATCHCAT
chmod +x "$UCI_DEF/92-default-watchcat"

echo "== V9 完成 =="
ls -1 "$UCI_DEF"/9*-default-* 2>/dev/null
exit 0