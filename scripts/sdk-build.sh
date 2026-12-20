#!/bin/sh
# 在 OpenWrt 官方 SDK 容器里编译插件包。**这个脚本只在 SDK 容器内运行**，
# 由 .github/workflows/build-packages.yml 调用；本地请用 scripts/build-plugin.sh。
#
# 用法：sdk-build.sh <源码根> <产物目录>
#   源码根  必须已经挂进容器，且路径与宿主一致（APPDFI_SRC_DIR 要用它）
#   产物目录 也必须在挂载范围内，编出来的 .ipk/.apk 会集中拷到这里
#
# 为什么不用 openwrt-gh-action-sdk：它的 PACKAGES 分支只对**当前仓库这个 feed**
# 执行 `feeds install -p <feed> -f <pkg>`，默认 feed 一个都不装。本项目的二进制
# 依赖 libpcap 与 zlib 的头文件，不装这两个源码包就编不过（不是依赖字段写错，
# 是 staging_dir 里没有 pcap.h / zlib.h）。所以这里自己按
# scripts/build-plugin.sh 的顺序来：feeds update → install libpcap zlib luci-base
# → 选包 → 编译。
set -eu

SRC="${1:?用法: $0 <源码根> <产物目录>}"
OUT="${2:?用法: $0 <源码根> <产物目录>}"

[ -d "$SRC/openwrt" ] || { echo "源码根下没有 openwrt/：$SRC" >&2; exit 1; }
[ -f ./scripts/feeds ] || { echo "当前目录不是 SDK 根（找不到 ./scripts/feeds）" >&2; exit 1; }

echo "==> 拉取 feeds"
# 三个 feed 都是必需的：libpcap / zlib 在 base，luci-base 在 luci。
# 漏装 zlib 时 DEPENDS 会退化成「dependency on 'zlib', which does not exist」，
# 然后编译停在 `fatal error: zlib.h: No such file or directory`。
# 少装 luci-base 不会让编译失败，但 dep 会退化成「未知依赖」只留一条警告，
# 编出来的包在设备上装不上——宁可在 CI 里多花一次克隆。
./scripts/feeds update base packages luci
./scripts/feeds install libpcap zlib luci-base

echo "==> 挂载包定义"
rm -rf package/appdpi
ln -sfn "$SRC/openwrt" package/appdpi

echo "==> 选包"
# libpcap 与 zlib 必须显式选上并参与编译，否则 staging_dir 里没有 pcap.h / zlib.h。
# 先判再写：重复追加会让 .config 越滚越长，多次构建时看不出差别
grep -qx 'CONFIG_PACKAGE_libpcap=y' .config 2>/dev/null || \
    echo 'CONFIG_PACKAGE_libpcap=y' >> .config
grep -qx 'CONFIG_PACKAGE_zlib=y' .config 2>/dev/null || \
    echo 'CONFIG_PACKAGE_zlib=y' >> .config
make defconfig >/dev/null

echo "==> 编译"
# 引擎 + 面板 + 中文语言包
make package/appdpi/appdpi/compile -j"$(nproc)" APPDFI_SRC_DIR="$SRC" \
    SOURCE=package/appdpi/appdpi

# 其余包都是 openwrt/ 下的子目录，各自独立，上面的 package/appdpi/compile
# 不会带出来：
#   appdpi-rulepack     规则库，版本号由规则包的 source_version 换算（数据日期 + 序号）
#   appdpi-urlpack      域名库（可选数据包），版本号由 urlpack 的 version 换算
#   geoip-*             四个地理库，体积大（37MB / 27MB），但用户装的就是这些
#                       ——CI 只出引擎和面板的话，"用软件包安装地理库" 这条路
#                       在产物里根本不存在
#
# 两个"数据从外面来"的包各有自己的传参约定：
#   zxipv6wry 的来源是 7z 包，这个 SDK 容器里没有 7z，靠调用方在容器外先解开、
#             用 ZXIPV6WRY_PREBUILT 把路径传进来（见 scripts/prepare-ci-data.sh）
#   appdpi-rulepack / appdpi-urlpack  默认从仓库的 rules/ 取，这里显式给一份
#             绝对路径，免得依赖 package/appdpi 这个符号链接的层级推导
#   appdpi-cdn       数据由 scripts/gen-cdn-data.sh 在容器外生成，CDN_PREBUILT 传进来
#             （容器里没有网络、也没有 python 转换链）
# 目录名与包名一致（openwrt/appdpi-rulepack/、openwrt/appdpi-urlpack/），
# 所以这里直接用目录名拼 package/appdpi/<dir>。
for p in appdpi-rulepack appdpi-urlpack appdpi-cdn geoip-ip2region-v4 geoip-ip2region-v6 geoip-qqwry geoip-zxipv6wry; do
    echo "    $p"
    # 数据包的内容与版本都由外部输入决定，build 系统看到 .built 就会跳过；
    # 每次先 clean，否则当天改了数据重跑还是上一份
    make "package/appdpi/$p/clean" >/dev/null 2>&1 || true
    # 第一个 appdpi 目标已经把引擎、libpcap、zlib、内核与 luci-base 等依赖编完；
    # 带 +appdpi 的数据包后续再走默认依赖链，25.12 的 CONFIG_AUTOREMOVE 会每次
    # 把 kernel/linux 判为过期并 clean-build+compile（约 3 分钟/次）。这里只需
    # 编数据包本身，显式跳过已经满足的顶层依赖。
    make "package/appdpi/$p/compile" -j"$(nproc)" NO_DEPS=1 APPDFI_SRC_DIR="$SRC" \
        RULEPACK_PREBUILT="$SRC/rules/appdpi.rulepack" \
        URLPACK_PREBUILT="$SRC/rules/appdpi.urlpack" \
        CDN_PREBUILT="${CDN_PREBUILT:-}" \
        ZXIPV6WRY_PREBUILT="${ZXIPV6WRY_PREBUILT:-}" \
        SOURCE="package/appdpi/$p" || exit 1
done

echo "==> 收集产物"
mkdir -p "$OUT"
n=0
# 产物有四类：引擎包（appdpi）、规则库包（appdpi-rulepack）、面板包
# （luci-app-appdpi）、中文语言包（luci-i18n-appdpi-zh-cn），外加地理库包
# （appdpi-geoip-*，被 appdpi* 覆盖）。
for f in $(find bin/packages -type f \( -name 'appdpi*.ipk' -o -name 'appdpi*.apk' \
                                        -o -name 'luci-app-appdpi*.ipk' -o -name 'luci-app-appdpi*.apk' \
                                        -o -name 'luci-i18n-appdpi*.ipk' -o -name 'luci-i18n-appdpi*.apk' \)); do
    cp -f "$f" "$OUT/"
    printf '    %s  %s\n' "$(du -h "$f" | cut -f1)" "$(basename "$f")"
    n=$((n + 1))
done
[ "$n" -gt 0 ] || { echo "没有产出任何包" >&2; exit 1; }
echo "    共 $n 个包"
