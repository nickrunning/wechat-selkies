Unicode True
!include "MUI2.nsh"
Name "微信远程"
OutFile "../dist/WeChatRemote-Setup-${ARCH}.exe"
InstallDir "$LOCALAPPDATA\Programs\WeChatRemote"
RequestExecutionLevel user
!define MUI_ICON "app.ico"
!define MUI_UNICON "app.ico"
!insertmacro MUI_PAGE_WELCOME
!insertmacro MUI_PAGE_INSTFILES
!define MUI_FINISHPAGE_RUN "$INSTDIR\WeChatRemote.exe"
!insertmacro MUI_PAGE_FINISH
!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES
!insertmacro MUI_LANGUAGE "SimpChinese"
Section
 SetOutPath "$INSTDIR"
 File "${PAYLOAD}/*"
 WriteUninstaller "$INSTDIR\Uninstall.exe"
 CreateShortcut "$DESKTOP\微信远程.lnk" "$INSTDIR\WeChatRemote.exe"
 CreateShortcut "$SMPROGRAMS\微信远程.lnk" "$INSTDIR\WeChatRemote.exe"
 WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\WeChatRemote" "DisplayName" "微信远程"
 WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\WeChatRemote" "UninstallString" '$\"$INSTDIR\Uninstall.exe$\"'
SectionEnd
Section "Uninstall"
 Delete "$INSTDIR\WeChatRemote.exe"
 Delete "$INSTDIR\WeChatRemote.exe.config"
 Delete "$INSTDIR\client.js"
 Delete "$INSTDIR\WebView2Loader.dll"
 Delete "$INSTDIR\Microsoft.Web.WebView2.Core.dll"
 Delete "$INSTDIR\Microsoft.Web.WebView2.WinForms.dll"
 Delete "$INSTDIR\Uninstall.exe"
 Delete "$DESKTOP\微信远程.lnk"
 Delete "$SMPROGRAMS\微信远程.lnk"
 DeleteRegKey HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\WeChatRemote"
 RMDir "$INSTDIR"
SectionEnd
