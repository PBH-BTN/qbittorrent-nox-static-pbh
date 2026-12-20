param([Parameter(Mandatory)][string]$Name)
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
Set-Location "$PSScriptRoot/../../.work"
New-Item -ItemType Directory -Path stage | Out-Null
Copy-Item build/qbittorrent.exe stage/
if ((Get-Item stage/qbittorrent.exe).VersionInfo.ProductName -ne 'qBittorrent-ShieldEdition') {
	throw "Unexpected Windows product name"
}
windeployqt --release --no-compiler-runtime --no-opengl-sw stage/qbittorrent.exe
Copy-Item "$env:VCToolsRedistDir/x64/Microsoft.VC*.CRT/*.dll" stage/
Copy-Item source/dist/windows/license.txt stage/
foreach ($file in 'platforms/qwindows.dll','sqldrivers/qsqlite.dll','imageformats/qsvg.dll','vcruntime140.dll') {
	if (!(Test-Path "stage/$file")) { throw "Missing runtime $file" }
}
$setup = "$PWD/packages/${Name}_setup.exe"
$root = (Resolve-Path stage).Path
$manifest = Get-ChildItem stage -Recurse -File | ForEach-Object {
	'Delete "$INSTDIR' + $_.FullName.Substring($root.Length) + '"'
}
$manifest += Get-ChildItem stage -Recurse -Directory | Sort-Object FullName -Descending | ForEach-Object {
	'RMDir "$INSTDIR' + $_.FullName.Substring($root.Length) + '"'
}
Set-Content gui_uninstall.nsh $manifest
& "${env:ProgramFiles(x86)}/NSIS/makensis.exe" /NOCD "/DOUTPUT=$setup" ../packaging/gui/gui_windows.nsi
New-Item -ItemType Directory -Path stage/profile | Out-Null
Set-Content stage/profile/gui_portable.txt 'Keep this directory beside qbittorrent.exe to enable portable mode.'
Compress-Archive -Path stage/* -DestinationPath "packages/${Name}_portable.zip"
Expand-Archive "packages/${Name}_portable.zip" extracted
if (!(Test-Path extracted/profile/gui_portable.txt)) { throw "Missing portable profile" }
$env:PATH = "$env:SystemRoot\System32;$env:SystemRoot;$(Split-Path (Get-Command python).Source)"
python ../tests/gui_smoke.py extracted/qbittorrent.exe
$install = Start-Process $setup -ArgumentList '/S',"/D=$PWD\installed" -Wait -PassThru
if ($install.ExitCode) { throw "Installer failed with exit code $($install.ExitCode)" }
try {
	python ../tests/gui_smoke.py installed/qbittorrent.exe
} finally {
	Start-Process installed/Uninstall.exe -ArgumentList '/S' -Wait
	$shortcut = Join-Path ([Environment]::GetFolderPath('Programs')) 'qBittorrent-ShieldEdition.lnk'
	$key = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\qBittorrent-ShieldEdition'
	if ((Test-Path installed) -or (Test-Path $shortcut) -or (Test-Path $key)) {
		throw "Uninstall left installed files, shortcut or registry entry"
	}
}
