#!/bin/zsh
# ScreenRecall 发布打包脚本（脱敏版）
#
# 作用：构建 → 用「无身份」的 ad-hoc 签名覆盖掉 Apple Development 证书
#       （该证书 CN 里含个人邮箱，公开分发时会泄露）→ 打包 DMG → 扫描确认无个人信息。
#
# 用法：
#   zsh Tools/package-release.sh 0.6.5
#
# 约定：
#   * 本地自用 / 快速迭代：仍用带 Apple Development 签名的包（TCC 屏幕录制权限更稳定）。
#   * 只有要上传到 GitHub Release / 对外分发时，才用本脚本产出的「匿名签名」包。
#
# 说明：ad-hoc 签名没有 Authority / TeamIdentifier，因此不会带出任何个人身份；
#       代价是产物未公证（与现状一致，接收方需右键「打开」）。

set -euo pipefail

VERSION="${1:-}"
if [ -z "$VERSION" ]; then
  echo "用法: zsh Tools/package-release.sh <version>   例: zsh Tools/package-release.sh 0.6.5"
  exit 1
fi

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

echo "==> 1/5 构建 Release（不签名）"
xcodebuild -project ScreenRecall.xcodeproj -scheme ScreenRecall -configuration Release \
  -derivedDataPath .build/release-dd -quiet \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" build

APP=".build/release-dd/Build/Products/Release/ScreenRecall.app"
[ -d "$APP" ] || { echo "构建产物缺失: $APP"; exit 1; }

echo "==> 2/5 移除调试路径和原签名，改用 ad-hoc 匿名签名"
codesign --remove-signature "$APP" 2>/dev/null || true
# 普通 build 会在 Mach-O 的调试符号中保留本机源文件路径。
xcrun strip -S "$APP/Contents/MacOS/ScreenRecall"
codesign --force --deep --sign - --options runtime "$APP"

echo "==> 3/5 校验签名身份（不得出现 Apple 开发者证书）"
codesign --verify --deep --strict "$APP"
SIGN_INFO="$(codesign -dvvv "$APP" 2>&1)"
if ! grep -qx 'Signature=adhoc' <<<"$SIGN_INFO" ||
   ! grep -qx 'TeamIdentifier=not set' <<<"$SIGN_INFO" ||
   grep -q '^Authority=' <<<"$SIGN_INFO"; then
  echo "❌ 未通过匿名签名检查，终止"; exit 1
fi
echo "  OK：匿名签名（Signature=adhoc，无 Apple Authority）"

echo "==> 4/5 检查发布文件中的个人邮箱、签名身份和本机路径"
# grep 返回 1 代表无匹配，其他错误必须终止打包。
scan_status=0
LC_ALL=C grep -a -r -l -E '@(qq|gmail|163|126|outlook|hotmail)\.(com|cn)|Apple Development:|/Users/[A-Za-z0-9._-]+/' "$APP/Contents" >/dev/null || scan_status=$?
if [[ "$scan_status" -ne 1 ]]; then
  echo "❌ 发布文件未通过隐私检查，终止"; exit 1
fi

echo "==> 5/5 打包 DMG"
mkdir -p dist
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
cp -R "$APP" "$STAGE/ScreenRecall.app"
ln -s /Applications "$STAGE/Applications"
OUT="dist/ScreenRecall-${VERSION}-local-preview.dmg"
rm -f "$OUT"
hdiutil create -volname "ScreenRecall ${VERSION}" -srcfolder "$STAGE" -ov -format UDZO "$OUT" >/dev/null

echo "✅ 完成：$OUT   （无个人信息，可安全上传 GitHub Release）"
