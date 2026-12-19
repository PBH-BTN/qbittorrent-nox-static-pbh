Unicode true
Name "qBittorrent ShieldEdition"
OutFile "${OUTPUT}"
RequestExecutionLevel user
InstallDir "$LOCALAPPDATA\Programs\qBittorrent-ShieldEdition"
!define KEY "Software\Microsoft\Windows\CurrentVersion\Uninstall\qBittorrent-ShieldEdition"
Page license
LicenseData "stage\license.txt"
Page instfiles
UninstPage uninstConfirm
UninstPage instfiles
Section
	SetOutPath "$INSTDIR"
	File /r "stage\*"
	WriteUninstaller "$INSTDIR\Uninstall.exe"
	CreateShortcut "$SMPROGRAMS\qBittorrent ShieldEdition.lnk" "$INSTDIR\qbittorrent.exe"
	WriteRegStr HKCU "${KEY}" "DisplayName" "qBittorrent ShieldEdition"
	WriteRegStr HKCU "${KEY}" "UninstallString" '"$INSTDIR\Uninstall.exe"'
SectionEnd
Section "Uninstall"
	Delete "$SMPROGRAMS\qBittorrent ShieldEdition.lnk"
	DeleteRegKey HKCU "${KEY}"
	!include "gui_uninstall.nsh"
	Delete "$INSTDIR\Uninstall.exe"
	RMDir "$INSTDIR"
SectionEnd
