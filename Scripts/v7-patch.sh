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

echo "== V8-2. 默认主题 carbon =="
# 仅在仍停留在 bootstrap 时改；保留配置升级不覆盖用户自己选过的主题
cat << 'EOF_THEME' > "$UCI_DEF/95-default-theme"
#!/bin/sh
[ -n "$IPKG_INSTROOT" ] && exit 1
[ -f /etc/config/luci ] || exit 0
CUR=$(uci -q get luci.main.mediaurlbase)
case "$CUR" in
	""|*/bootstrap)
		uci -q set luci.main.mediaurlbase='/luci-static/carbon'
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

echo "== V9-4. 静态 IP 绑定 + openNDS 免认证白名单（全新刷机生效，保留配置升级不覆盖） =="
# 13 台固定设备：静态 DHCP 租约。IP 段从 192.168.2.x 整体迁到 192.168.66.x
# 仅在出厂空配置（无 static 段）时注入，避免破坏保留配置的升级
cat << 'EOF_NET' > "$UCI_DEF/94-default-network"
#!/bin/sh
[ -n "$IPKG_INSTROOT" ] && exit 1
CFG=/etc/config/dhcp
[ -s "$CFG" ] || exit 0
if ! grep -q "config host" "$CFG" 2>/dev/null; then
	uci -q batch <<'EOUCI'
set dhcp.TP_AP=host
set dhcp.TP_AP.mac='68:DD:B7:FE:DF:A6'
set dhcp.TP_AP.ip='192.168.66.2'
set dhcp.TP_AP.name='TP-AP'
set dhcp.XP80_Printer=host
set dhcp.XP80_Printer.mac='30:38:66:9C:55:7B'
set dhcp.XP80_Printer.ip='192.168.66.3'
set dhcp.XP80_Printer.name='XP80-Printer'
set dhcp.NVR_Recorder=host
set dhcp.NVR_Recorder.mac='E4:E6:6C:6F:25:AF'
set dhcp.NVR_Recorder.ip='192.168.66.5'
set dhcp.NVR_Recorder.name='NVR-Recorder'
set dhcp.PC_Desktop=host
set dhcp.PC_Desktop.mac='10:7B:44:7E:12:51'
set dhcp.PC_Desktop.ip='192.168.66.8'
set dhcp.PC_Desktop.name='PC-Desktop'
set dhcp.CAM_7A47=host
set dhcp.CAM_7A47.mac='24:28:FD:D2:6C:39'
set dhcp.CAM_7A47.ip='192.168.66.12'
set dhcp.CAM_7A47.name='CAM-7A47'
set dhcp.CAM_K24HV2=host
set dhcp.CAM_K24HV2.mac='04:EE:CD:65:EC:E7'
set dhcp.CAM_K24HV2.ip='192.168.66.13'
set dhcp.CAM_K24HV2.name='CAM-K24HV2'
set dhcp.CAM_T12H=host
set dhcp.CAM_T12H.mac='98:DF:82:47:C1:2D'
set dhcp.CAM_T12H.ip='192.168.66.14'
set dhcp.CAM_T12H.name='CAM-T12H'
set dhcp.CAM_SkyRight=host
set dhcp.CAM_SkyRight.mac='BC:9D:4E:43:5F:4F'
set dhcp.CAM_SkyRight.ip='192.168.66.16'
set dhcp.CAM_SkyRight.name='CAM-Skyworth-Right'
set dhcp.CAM_SkyDoor=host
set dhcp.CAM_SkyDoor.mac='BC:9D:4E:43:5F:4B'
set dhcp.CAM_SkyDoor.ip='192.168.66.17'
set dhcp.CAM_SkyDoor.name='CAM-Skyworth-Door'
set dhcp.CAM_White=host
set dhcp.CAM_White.mac='C8:8A:D8:A0:C0:03'
set dhcp.CAM_White.ip='192.168.66.19'
set dhcp.CAM_White.name='CAM-WhiteLabel'
set dhcp.CAM_Indoor=host
set dhcp.CAM_Indoor.mac='60:C2:2A:0E:69:D8'
set dhcp.CAM_Indoor.ip='192.168.66.21'
set dhcp.CAM_Indoor.name='CAM-IndoorWiFi'
set dhcp.Speaker_Xiaomi2=host
set dhcp.Speaker_Xiaomi2.mac='44:F7:70:83:43:7D'
set dhcp.Speaker_Xiaomi2.ip='192.168.66.24'
set dhcp.Speaker_Xiaomi2.name='Speaker-Xiaomi2'
set dhcp.Speaker_XiaoAI=host
set dhcp.Speaker_XiaoAI.mac='50:88:11:65:FE:38'
set dhcp.Speaker_XiaoAI.ip='192.168.66.25'
set dhcp.Speaker_XiaoAI.name='Speaker-XiaoAI'
EOUCI
	uci -q commit dhcp
fi
# DHCP 地址池保持 .100-.239（出厂默认即该段），避开上面的静态段
exit 0
EOF_NET
chmod +x "$UCI_DEF/94-default-network"

echo "== V9-5. Watchcat 断网自动重启（6h 检测 ping 公网 DNS） =="
cat << 'EOF_WATCHCAT' > "$UCI_DEF/92-default-watchcat"
#!/bin/sh
[ -n "$IPKG_INSTROOT" ] && exit 1
[ -f /etc/config/watchcat ] || exit 0
uci -q batch <<'EOUCI'
set watchcat.all_every=general
set watchcat.all_every.enabled='1'
set watchcat.all_every.mode='restart'
set watchcat.all_every.period='21600'
set watchcat.all_every.pinghosts='223.5.5.5 119.29.29.29'
set watchcat.all_every.interface='wan'
EOUCI
uci -q commit watchcat
/etc/init.d/watchcat enable 2>/dev/null
exit 0
EOF_WATCHCAT
chmod +x "$UCI_DEF/92-default-watchcat"

echo "== V9 完成 =="
ls -1 "$UCI_DEF"/9*-default-* 2>/dev/null
exit 0