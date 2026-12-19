#!/bin/bash

#安装和更新软件包
UPDATE_PACKAGE() {
	local PKG_NAME=$1
	local PKG_REPO=$2
	local PKG_BRANCH=$3
	local PKG_SPECIAL=$4
	local PKG_LIST=("$PKG_NAME" $5)  # 第5个参数为自定义名称列表
	local REPO_NAME=${PKG_REPO#*/}

	echo " "

	# 删除本地可能存在的不同名称的软件包
	for NAME in "${PKG_LIST[@]}"; do
		# 查找匹配的目录
		echo "Search directory: $NAME"
		local FOUND_DIRS
		FOUND_DIRS=$(find ../feeds/luci/ ../feeds/packages/ -maxdepth 3 -type d -iname "*$NAME*" 2>/dev/null)

		# 删除找到的目录
		if [ -n "$FOUND_DIRS" ]; then
			while read -r DIR; do
				rm -rf "$DIR"
				echo "Delete directory: $DIR"
			done <<< "$FOUND_DIRS"
		else
			echo "Not found directory: $NAME"
		fi
	done

	# 克隆 GitHub 仓库
	git clone --depth=1 --single-branch --branch "$PKG_BRANCH" "https://github.com/$PKG_REPO.git"

	local PKG_COMMIT
	PKG_COMMIT=$(git -C "$REPO_NAME" rev-parse --short HEAD 2>/dev/null || echo unknown)
	if [ -n "$GITHUB_WORKSPACE" ]; then
		echo "$PKG_NAME $PKG_REPO $PKG_BRANCH $PKG_COMMIT" >> "$GITHUB_WORKSPACE/package-versions.txt"
	fi

	# 处理克隆的仓库
	if [[ "$PKG_SPECIAL" == "pkg" ]]; then
		find "./$REPO_NAME"/*/ -maxdepth 3 -type d -iname "*$PKG_NAME*" -prune -exec cp -rf {} ./ \;
		rm -rf "./$REPO_NAME/"
	elif [[ "$PKG_SPECIAL" == "name" ]]; then
		mv -f "$REPO_NAME" "$PKG_NAME"
	fi
}

# 调用示例
# UPDATE_PACKAGE "OpenAppFilter" "destan19/OpenAppFilter" "master" "" "custom_name1 custom_name2"
# UPDATE_PACKAGE "open-app-filter" "destan19/OpenAppFilter" "master" "" "luci-app-appfilter oaf" 这样会把原有的open-app-filter，luci-app-appfilter，oaf相关组件删除，不会出现coremark错误。

# UPDATE_PACKAGE "包名" "项目地址" "项目分支" "pkg/name，可选，pkg为从大杂烩中单独提取包名插件；name为重命名为包名"
#UPDATE_PACKAGE "argon" "sbwml/luci-theme-argon" "openwrt-25.12"
#UPDATE_PACKAGE "aurora" "ones20250/luci-theme-aurora" "master"
#UPDATE_PACKAGE "aurora-config" "ones20250/luci-app-aurora-config" "master"
#UPDATE_PACKAGE "kucat" "sirpdboy/luci-theme-kucat" "master"
#UPDATE_PACKAGE "kucat-config" "sirpdboy/luci-app-kucat-config" "master"

#UPDATE_PACKAGE "homeproxy" "ones20250/homeproxy" "master"
#UPDATE_PACKAGE "momo" "nikkinikki-org/OpenWrt-momo" "main"

# ==========================================================
# V9 定制：OpenClash 替代 Nikki，精简冗余，按需集成
# 用户取舍（2026-12）：保留 DDNS/UPnP/ttyd/Samba4/去广告；
# 去掉 Docker/PassWall2/AdGuardHome/ZeroTier/Nikki；
# 新增 openNDS 门户 / OAF 应用过滤 / Songloft-lite / Tailscale 界面 / carbon 主题。
# ==========================================================

# 主题：只要 carbon（lucity.mk 用目录名推导包名，目录名必须保留 luci-theme-xxx）
UPDATE_PACKAGE "luci-theme-carbon" "mrjoechen/luci-theme-carbon" "main" ""

# 雅典娜 LED 点阵屏（27x5）：用 zcracker 预编译 aarch64 二进制源，pkg 模式一并提取核心+界面
UPDATE_PACKAGE "athena-led" "zcracker/JDC-AX6600-Athena-LED-Controller" "v2.5.0" "pkg"

# 分区扩容 + 网络唤醒（wolultra/timewol），从 viking 包集提取
UPDATE_PACKAGE "partexp" "sirpdboy/luci-app-partexp" "main"
UPDATE_PACKAGE "viking" "ones20250/packages" "main" "" "luci-app-timewol luci-app-wolplus luci-app-wolultra"

# OpenClash（完整版，保留维护面板 + 网页面板）：clone 仓库后 pkg 模式提取 luci-app-openclash
# 依赖（xray/sing-box 内核，运行时由 OpenClash 自行下载，不进固件源码编译）
UPDATE_PACKAGE "openclash" "vernesong/OpenClash" "master" "pkg"

# openNDS 门户认证：
# 核心 opennds 用 immortalwrt 官方 feed（net/opennds，已在 .config 启用）；
# LuCI 界面从 zensea 仓库取（其 opennds/ 是子模块，浅克隆拉不到，只取 luci-app-opennds 本体）
UPDATE_PACKAGE "luci-app-opennds" "zensea/luci-app-opennds" "main" "pkg"

# OPAssistant / OpenAppFilter（DPI 应用过滤）：
# 全套走 openwrt 官方 feed（net/open-app-filter 同时提供 kmod-oaf 内核模块 + appfilter）。
# 不要克隆 destan19 源码：它的 oaf/ 也定义 kmod-oaf，会和官方 feed 同名双重定义，
# 触发 Kconfig 递归依赖（symbol PACKAGE_kmod-oaf is selected by PACKAGE_kmod-oaf），
# 导致 kmod-oaf 被踢出、appfilter 装不上而编译失败。V9 首轮已踩此坑。

# Tailscale 本版不集成：Go 源码编译会 OOM，且 WireGuard 已满足远程需求。后续需要再单独做一版。

# Songloft 音乐服务：只集成 LuCI 界面（all 架构纯脚本），服务端 lite 版后续按需装 IPK，
# 避免 Go 工具链进入 buildroot 导致 GitHub runner OOM（历史踩坑）
UPDATE_PACKAGE "luci-app-songloft" "songloft-org/songloft-for-router" "main" "pkg"

#UPDATE_PACKAGE "mosdns" "sbwml/luci-app-mosdns" "v5" "" "v2dat"

#UPDATE_PACKAGE "luci-app-tailscale" "asvow/luci-app-tailscale" "main"

#UPDATE_PACKAGE "ddns-go" "sirpdboy/luci-app-ddns-go" "main"
#UPDATE_PACKAGE "diskman" "lisaac/luci-app-diskman" "master"
#UPDATE_PACKAGE "easytier" "EasyTier/luci-app-easytier" "main"
#UPDATE_PACKAGE "gecoosac" "laipeng668/luci-app-gecoosac" "main"
#UPDATE_PACKAGE "netspeedtest" "sirpdboy/netspeedtest" "main" "" "homebox speedtest"
#UPDATE_PACKAGE "openlist2" "sbwml/luci-app-openlist2" "main"
#UPDATE_PACKAGE "partexp" "sirpdboy/luci-app-partexp" "main"
#UPDATE_PACKAGE "qbittorrent" "sbwml/luci-app-qbittorrent" "master" "" "qt6base qt6tools rblibtorrent"
#UPDATE_PACKAGE "qmodem" "FUjr/QModem" "main"
#UPDATE_PACKAGE "quickfile" "sbwml/luci-app-quickfile" "main"
#局域网唤醒
#UPDATE_PACKAGE "viking" "ones20250/packages" "main" "" "luci-app-timewol luci-app-wolplus luci-app-wolultra"
#UPDATE_PACKAGE "vnt" "lmq8267/luci-app-vnt" "main"
#雅典娜的led屏
#UPDATE_PACKAGE "athena-led" "unraveloop/JDC-AX6600-Athena-LED-Controller" "main"

#更新软件包版本
UPDATE_VERSION() {
	local PKG_NAME=$1
	local PKG_MARK=${2:-false}
	local PKG_FILES=$(find ./ ../feeds/packages/ -maxdepth 3 -type f -wholename "*/$PKG_NAME/Makefile")

	if [ -z "$PKG_FILES" ]; then
		echo "$PKG_NAME not found!"
		return
	fi

	echo -e "\n$PKG_NAME version update has started!"

	for PKG_FILE in $PKG_FILES; do
		local PKG_REPO=$(grep -Po "PKG_SOURCE_URL:=https://.*github.com/\K[^/]+/[^/]+(?=.*)" $PKG_FILE)
		local PKG_TAG=$(curl -sL "https://api.github.com/repos/$PKG_REPO/releases" | jq -r "map(select(.prerelease == $PKG_MARK)) | first | .tag_name")

		local OLD_VER=$(grep -Po "PKG_VERSION:=\K.*" "$PKG_FILE")
		local OLD_URL=$(grep -Po "PKG_SOURCE_URL:=\K.*" "$PKG_FILE")
		local OLD_FILE=$(grep -Po "PKG_SOURCE:=\K.*" "$PKG_FILE")
		local OLD_HASH=$(grep -Po "PKG_HASH:=\K.*" "$PKG_FILE")

		local PKG_URL=$([[ "$OLD_URL" == *"releases"* ]] && echo "${OLD_URL%/}/$OLD_FILE" || echo "${OLD_URL%/}")

		local NEW_VER=$(echo $PKG_TAG | sed -E 's/[^0-9]+/\./g; s/^\.|\.$//g')
		local NEW_URL=$(echo $PKG_URL | sed "s/\$(PKG_VERSION)/$NEW_VER/g; s/\$(PKG_NAME)/$PKG_NAME/g")
		local NEW_HASH=$(curl -sL "$NEW_URL" | sha256sum | cut -d ' ' -f 1)

		echo "old version: $OLD_VER $OLD_HASH"
		echo "new version: $NEW_VER $NEW_HASH"

		if [[ "$NEW_VER" =~ ^[0-9].* ]] && dpkg --compare-versions "$OLD_VER" lt "$NEW_VER"; then
			sed -i "s/PKG_VERSION:=.*/PKG_VERSION:=$NEW_VER/g" "$PKG_FILE"
			sed -i "s/PKG_HASH:=.*/PKG_HASH:=$NEW_HASH/g" "$PKG_FILE"
			echo "$PKG_FILE version has been updated!"
		else
			echo "$PKG_FILE version is already the latest!"
		fi
	done
}

#UPDATE_VERSION "软件包名" "测试版，true，可选，默认为否"
#UPDATE_VERSION "sing-box"

# ==========================================================
# V7 固件修正补丁（必须在 feeds 就绪之后、make defconfig 之前执行）
# 本文件的工作目录是 wrt/package/，补丁要求待在 wrt/ 源码根，所以先 cd ..
# ==========================================================
if [ -f "$GITHUB_WORKSPACE/Scripts/v7-patch.sh" ]; then
	( cd .. && bash "$GITHUB_WORKSPACE/Scripts/v7-patch.sh" ) || {
		echo "FATAL: v7-patch.sh 执行失败，终止编译"
		exit 1
	}
else
	echo "FATAL: 找不到 Scripts/v7-patch.sh"
	exit 1
fi
