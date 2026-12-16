#!/bin/bash
set -eu
cd "$(dirname "$0")"
mkdir -p ../dist
stage=$(mktemp -d)
trap 'rm -r "$stage"' EXIT
for arch in x64 x86; do
  dotnet build -c Release -p:Platform="$arch" -p:PlatformTarget="$arch" -o "$stage/$arch"
  b="$stage/$arch"
  p="$stage/Portable"
  mkdir -p "$p"
  cp "$b/WeChatRemote.exe" "$b/WeChatRemote.exe.config" \
    "$b"/Microsoft.Web.WebView2.{Core,WinForms}.dll \
    "$b/runtimes/win-$arch/native/WebView2Loader.dll" client.js "$p/"
  (cd "$stage" && zip -qr "WeChatRemote-Portable-$arch.zip" Portable)
  mv "$stage/WeChatRemote-Portable-$arch.zip" ../dist/
  makensis -V2 -DARCH="$arch" -DPAYLOAD="$p" setup.nsi
done
