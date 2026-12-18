@echo off
rem ---------------------------------------------------------------------------
rem build-s10.cmd (v1.23) - build, catalog and test-sign the Galaxy S10 (beyond1lte)
rem Windows drivers: Exynos9820Hsi2c, S10Touch (touch, new in v1.5),
rem Exynos9820Ufs (-Board Beyond1), S10eBattery (battery/charging), Exynos9820WlanCx (WiFi),
rem Exynos9820Audio (speaker / earpiece: ACX, CS47L93 codec + two CS35L40 amps),
rem and S10eDiag (kernel helper + S10eAgent service: power / Bixby / volume keys).
rem v1.23: set S10_INSTALLER=1 for the installer app's build folder: the UFS driver is built twice, single boot
rem (board Beyond1) in out\Exynos9820Ufs and dual boot (Beyond1Dual) in out\Exynos9820Ufs-dual; the installer
rem injects the one matching the layout chosen. Do NOT give such an out\ to make-windows (it injects every package).
rem v1.21: S10eIsp 0.3 package carries data\ (fake windows + layout); the project builds tools\isp-host in.
rem v1.20: S10eIspDma (contiguous DMA pool below 4 GiB mapped into the ISP host; legacy driver) -> out\S10eIspDma\.
rem v1.19: S10eIsp (UMDF 2 probe for the camera ISP, binds DSDT CISP = ACPI\SAMS982C, UEFI v0.2.3+) -> out\S10eIsp\,
rem installed by isp-s10.ps1. Never fails the kit.
rem v1.17: S10eCam (camera bring-up stages, legacy service like S10ePower, cam-s10.ps1) -> out\S10eCam\. Never
rem fails the kit.
rem v1.16: the UFS driver is built for the DUAL-BOOT S10 by default (-Board Beyond1Dual, board id 3: write fence =
rem the Windows slot's ESP sda39 + Windows sda45 only, Android's partitions refused - live GPT 2026-11-15). The old
rem single-boot layout (Windows in sda34 userdata, ESP sda31): set S10_SINGLEBOOT=1. make-windows checks the match.
rem v1.15: the GPU (out-gpu\, KMD + UMD) is built BY DEFAULT now - make-windows v2.4 puts it into the image in its
rem final mode. set S10_GPU=0 skips it.
rem v1.14: Exynos9820Mfc (hardware H.264 decode, MFC v13: DSDT VIDC / ACPI\SAMS982A) when mfc\mfc_fw.bin is there
rem (get-wifi-fw.cmd v1.2 pulls it from the phone; Samsung's file, never shipped). The GPU's user-mode driver (UMD
rem 0222) turns it into D3D11 video decoding for Media Foundation apps and browsers. video-s10.ps1 tests it.
rem v1.9: the UFS INF gets a newer DriverVer (UFSVER below) (upstream ships 9.0.0.0 for every build, so pnputil would keep an
rem older driver installed under the same number; update-ufs.ps1 swaps it in a running Windows).
rem v1.7: GPU packages (S10_GPU=1) land in out-gpu\. v1.4: GPU parked for the touch/audio/WiFi test round (UEFI v0.1.5 hides GPU0); set S10_GPU=1
rem before running this to build MaliG76Probe / MaliG76Wddm again (v1.3 behaviour, optional).
rem Same shape as the z3s build-all.cmd; run it inside an EWDK window (LaunchBuildEnv.cmd).
rem
rem Signs with the SAME test certificate as the z3s kit ("CN=z3s WoA Test", made by
rem new-cert.ps1) - nothing new to trust if it is already on this PC.
rem
rem Driver sources: next to this file (the kit zip) or ..\..\drivers (inside the repo).
rem Output: out\<Driver>\ with .sys, .inf, .cat (all signed); out\S10eDiag\ holds the key agent
rem (no .inf - make-windows.ps1 installs it from SetupComplete.cmd). make-windows.ps1 reads out\.
rem
rem The UFS driver is NOT built from its .vcxproj: the validated profile is
rem build-ufs.ps1 -WideUncached -DmaWindow (fixed cl/link lines, portable contract),
rem and only that script keeps the board identity (UfsBoardIdentity) that
rem make-windows.ps1 checks so an S10e driver can never land on the S10.
rem ---------------------------------------------------------------------------
setlocal EnableExtensions
set "ROOT=%~dp0"
set "OUT=%ROOT%out"
set "CERTNAME=z3s WoA Test"
set "UFSVER=11/15/2026,9.0.47.2"
set "UFSBOARD=Beyond1Dual"
if "%S10_SINGLEBOOT%"=="1" set "UFSBOARD=Beyond1"
if "%S10_INSTALLER%"=="1" set "UFSBOARD=Beyond1"
set "CATOS=10_CO_ARM64,10_NI_ARM64,10_GE_ARM64"

set "SRCROOT=%ROOT%"
if not exist "%SRCROOT%Exynos9820Ufs\Exynos9820Ufs.c" set "SRCROOT=%ROOT%..\..\drivers\"
if not exist "%SRCROOT%Exynos9820Ufs\Exynos9820Ufs.c" (echo [FAIL] driver sources not found next to this file nor in ..\..\drivers & exit /b 1)
echo [ OK ] sources: %SRCROOT%

where msbuild  >nul 2>&1 || (echo [FAIL] msbuild not found - open the EWDK LaunchBuildEnv.cmd window first & exit /b 1)
where inf2cat  >nul 2>&1 || (echo [FAIL] inf2cat not found - WDK tools missing from PATH & exit /b 1)
where signtool >nul 2>&1 || (echo [FAIL] signtool not found & exit /b 1)

set "CERTSTORE="
if defined FORCE_CERTSTORE set "CERTSTORE=%FORCE_CERTSTORE%"
if not defined CERTSTORE (
  powershell -NoProfile -Command "if (Get-ChildItem Cert:\CurrentUser\My | Where-Object { $_.Subject -eq 'CN=%CERTNAME%' -and $_.HasPrivateKey }) { exit 0 } else { exit 1 }" && set "CERTSTORE=My"
)
if not defined CERTSTORE (
  powershell -NoProfile -Command "if (Get-ChildItem Cert:\CurrentUser\PrivateCertStore -ErrorAction SilentlyContinue | Where-Object { $_.Subject -eq 'CN=%CERTNAME%' -and $_.HasPrivateKey }) { exit 0 } else { exit 1 }" && set "CERTSTORE=PrivateCertStore"
)
if not defined CERTSTORE (
  echo [FAIL] Test certificate "%CERTNAME%" not found in CurrentUser\My or PrivateCertStore.
  echo        Run once:  powershell -ExecutionPolicy Bypass -File "%ROOT%new-cert.ps1"
  exit /b 1
)
echo [ OK ] Signing with "%CERTNAME%" from CurrentUser\%CERTSTORE%

if exist "%OUT%" rmdir /s /q "%OUT%"
mkdir "%OUT%" || exit /b 1
rem The public half of the certificate, for install-in-windows.ps1 (pnputil on the phone must trust it).
powershell -NoProfile -Command "$c = Get-ChildItem Cert:\CurrentUser\%CERTSTORE% | Where-Object { $_.Subject -eq 'CN=%CERTNAME%' } | Select-Object -First 1; Export-Certificate -Cert $c -FilePath '%OUT%\kit-test-cert.cer' | Out-Null" || (echo [FAIL] exporting the certificate & exit /b 1)

call :msb Exynos9820Hsi2c || exit /b 1
rem v1.5: S10Touch (new touch driver, notes/s10-touch-driver.md) replaces SecTsY761Touch
call :msb S10Touch || exit /b 1
rem v1.11: set S10_KEEP_UFS=1 to leave the UFS driver out (the phone keeps the Exynos9820Ufs it has; make-windows
rem needs it, install-in-windows / update-ufs do not).
if not "%S10_KEEP_UFS%"=="1" (call :ufs || exit /b 1) else (echo [ OK ] S10_KEEP_UFS=1: UFS driver not built, the installed one stays)
if "%S10_INSTALLER%"=="1" if not "%S10_KEEP_UFS%"=="1" (
  set "UFSBOARD=Beyond1Dual"
  set "UFSDST=%OUT%\Exynos9820Ufs-dual"
  call :ufs || exit /b 1
)
call :msb S10eBattery || exit /b 1
rem WiFiCx client (KMDF 1.33 + NetAdapterCx 2.2); same msbuild switches as its build-package.ps1.
call :msb Exynos9820WlanCx "/p:SkipPackageVerification=true /p:ApiValidator_Enable=false" || exit /b 1
rem Audio: ACX 1.1 client, same msbuild switches as its build-package.ps1. The S10's codec, amps,
rem reset pins and rails are the S10e's (live DT: cs47l93@0 on spi@10470000, cs35l40@40/@41 on
rem hsi2c@109A0000, resets gpg1-0 / gph1-1 / gph1-2, LDO17M 1.8 V + LDO18M 1.2 V).
call :msb Exynos9820Audio "/p:SkipPackageVerification=true /p:ApiValidator_Enable=false /p:ACX_VERSION_MINOR=1" || exit /b 1
call :diag || exit /b 1
rem v1.13: S10ePower (ACPM clocks + temperatures, thermal guard) + S10eGovernor + clocks.exe - out\S10ePower\ (no INF:
rem power-s10.ps1 installs it as services). Never fails the kit.
call :power || echo [WARN] S10ePower not built - clocks stay at the boot rates
call :cam || echo [WARN] S10eCam not built - cam-s10.ps1 has nothing to install
rem v1.18: S10eCamera - the front camera as a Windows camera (AVStream on the S10eCam engine). camera-s10.ps1 installs it.
call :camera || (echo [WARN] S10eCamera not built - no Windows camera & if exist "%OUT%\S10eCamera" rmdir /s /q "%OUT%\S10eCamera")
rem v1.19: S10eIsp - UMDF 2 driver of the camera ISP (notes/s10-isp.md option A; v0.1 = probe). isp-s10.ps1 installs it.
call :isp || (echo [WARN] S10eIsp not built & if exist "%OUT%\S10eIsp" rmdir /s /q "%OUT%\S10eIsp")
call :ispdma || (echo [WARN] S10eIspDma not built & if exist "%OUT%\S10eIspDma" rmdir /s /q "%OUT%\S10eIspDma")
rem v1.11: Bluetooth - Exynos9820Bt (BthxDDI transport over the BT UART, binds DSDT BTH0 = UEFI v0.2.1+ with the BT
rem role latch). Its INF ships the phone's own patch file as bcm4375B1_semco.hcd; get-wifi-fw.cmd v1.1 puts the one
rem that matches this phone's module in bcm4375\bt\. Without it Bluetooth is skipped (never fails the kit).
if exist "%ROOT%bcm4375\bt\bcm4375B1_semco.hcd" (call :msb Exynos9820Bt "/p:SkipPackageVerification=true /p:ApiValidator_Enable=false" || (echo [WARN] Exynos9820Bt not built - Bluetooth skipped & if exist "%OUT%\Exynos9820Bt" rmdir /s /q "%OUT%\Exynos9820Bt")) else (echo [WARN] no bcm4375\bt\bcm4375B1_semco.hcd - Bluetooth skipped, run get-wifi-fw.cmd v1.1+)
rem v1.14: MFC video codec. The package also carries mfc_fw.bin and mfc_test.h264 (the driver's boot self-test vector,
rem generated by tools\mfc\mkh264pcm.py: video\mfc_test.h264 in the kit, else generated here with python).
if exist "%ROOT%mfc\mfc_fw.bin" (call :mfc || (echo [WARN] Exynos9820Mfc not built - hardware video decode skipped & if exist "%OUT%\Exynos9820Mfc" rmdir /s /q "%OUT%\Exynos9820Mfc")) else (echo [WARN] no mfc\mfc_fw.bin - hardware video decode skipped, run get-wifi-fw.cmd v1.2+ in TWRP)
rem GPU (v1.15: built unless S10_GPU=0). /p:MwNoWx=1: keep /W4 but do not fail on warnings a newer SDK adds.
if "%S10_GPU%"=="0" goto :nogpu
call :msb MaliG76Probe "/p:SkipPackageVerification=true /p:ApiValidator_Enable=false /p:MwNoWx=1" || (echo [WARN] MaliG76Probe not built - GPU test skipped & if exist "%OUT%\MaliG76Probe" rmdir /s /q "%OUT%\MaliG76Probe")
rem v1.12: set S10_GPU_LEGACY=1 = the S10's last known-good GPU stack: KMD 1.0.36.1 from MaliG76Wddm-legacy (our
rem WDDM 1.3 driver with the framebuffer alias) + UMD 0075 from umd-legacy\ (loose maliumd.dll in out-gpu\umd\, which
rem gpu-s10.ps1 copies to System32). Upstream 1.0.72.1 gives a black panel on the S10 in full mode (2026-11-11).
if "%S10_GPU_LEGACY%"=="1" (set "MSBDIR=MaliG76Wddm-legacy") else (set "MSBDIR=")
call :msb MaliG76Wddm "/p:SkipPackageVerification=true /p:ApiValidator_Enable=false /p:MwNoWx=1 /p:ExynosBoardBeyond1=1" || (echo [WARN] MaliG76Wddm not built - GPU display skipped & if exist "%OUT%\MaliG76Wddm" rmdir /s /q "%OUT%\MaliG76Wddm")
set "MSBDIR="
rem v1.7: the two GPU packages go to out-gpu\, NOT out\: both bind ACPI\SAMS9828 (only one may be installed), and
rem make-windows v2.3 / push-to-windows / install-in-windows take EVERYTHING in out\. gpu-s10.ps1 reads out-gpu\.
if exist "%ROOT%out-gpu" rmdir /s /q "%ROOT%out-gpu"
mkdir "%ROOT%out-gpu"
for %%G in (MaliG76Probe MaliG76Wddm) do if exist "%OUT%\%%G" move "%OUT%\%%G" "%ROOT%out-gpu\" >nul
if "%S10_GPU_LEGACY%"=="1" if exist "%ROOT%umd-legacy\maliumd.dll" (mkdir "%ROOT%out-gpu\umd" & copy /y "%ROOT%umd-legacy\maliumd.dll" "%ROOT%out-gpu\umd\" >nul & copy /y "%ROOT%umd-legacy\SHA256SUMS" "%ROOT%out-gpu\umd\" >nul & echo [ OK ] legacy GPU stack: KMD 1.0.36.1 + UMD 0075 in out-gpu\umd\)
if exist "%OUT%\kit-test-cert.cer" copy /y "%OUT%\kit-test-cert.cer" "%ROOT%out-gpu\" >nul
echo [ OK ] GPU packages in %ROOT%out-gpu ^(use gpu-s10.ps1^)
:nogpu

echo.
echo [ OK ] Drivers ready in %OUT%
dir /b /s "%OUT%"
exit /b 0

rem ---------------------------------------------------------------------------
:msb
set "NAME=%~1"
set "SRC=%SRCROOT%%NAME%"
if defined MSBDIR set "SRC=%SRCROOT%%MSBDIR%"
set "DST=%OUT%\%NAME%"
echo.
echo ==== %NAME% (%SRC%) ====
pushd "%SRC%" || exit /b 1
msbuild "%NAME%.vcxproj" /nologo /m /v:minimal /p:Configuration=Release /p:Platform=ARM64 /p:SignMode=Off /p:EnableInf2cat=false %~2
if errorlevel 1 (popd & echo [FAIL] build %NAME% & exit /b 1)
mkdir "%DST%"
set "SYS="
for /r "%SRC%\ARM64" %%F in (%NAME%.sys) do if exist "%%F" set "SYS=%%F"
if not defined SYS (popd & echo [FAIL] %NAME%.sys not found under ARM64\ & exit /b 1)
copy /y "%SYS%" "%DST%\" >nul
rem .inx projects (HSI2C) produce a stamped .inf next to the .sys; touch ships a plain .inf.
set "INF="
for /r "%SRC%\ARM64" %%F in (%NAME%.inf) do if exist "%%F" set "INF=%%F"
if not defined INF if exist "%SRC%\%NAME%.inf" set "INF=%SRC%\%NAME%.inf"
if not defined INF (popd & echo [FAIL] %NAME%.inf not found & exit /b 1)
copy /y "%INF%" "%DST%\" >nul
rem v1.8 (S10 on upstream 1.0.72): the package carries the user-mode driver the kit has (umd\maliumd.dll, the
rem Linux/mingw ARM64 build); s10-wddm-inf.ps1 drops the INF lines of the files it has not (ARM64EC, x86, OpenGL).
rem v1.10: every user-mode file the kit has - maliumd.dll (ARM64 D3D), maliumd32.dll (x86 D3D, WOW64), maligl.dll
rem (ARM64 OpenGL ICD); s10-wddm-inf.ps1 then drops what is not there.
if /i "%NAME%"=="MaliG76Wddm" if not defined MSBDIR for %%U in (maliumd.dll maliumd32.dll maligl.dll) do if exist "%ROOT%umd\%%U" copy /y "%ROOT%umd\%%U" "%DST%\" >nul
if /i "%NAME%"=="Exynos9820Bt" copy /y "%ROOT%bcm4375\bt\bcm4375B1_semco.hcd" "%DST%\" >nul
if /i "%NAME%"=="Exynos9820Mfc" copy /y "%ROOT%mfc\mfc_fw.bin" "%DST%\" >nul
if /i "%NAME%"=="Exynos9820Mfc" copy /y "%MFCVEC%" "%DST%\mfc_test.h264" >nul
if /i "%NAME%"=="MaliG76Wddm" if not defined MSBDIR powershell -NoProfile -ExecutionPolicy Bypass -File "%ROOT%s10-wddm-inf.ps1" "%DST%\%NAME%.inf"
if errorlevel 1 (popd & echo [FAIL] s10-wddm-inf.ps1 & exit /b 1)
popd
goto :catsign

rem ---------------------------------------------------------------------------
:mfc
set "MFCVEC=%ROOT%video\mfc_test.h264"
if not exist "%MFCVEC%" (
  set "MFCVEC=%OUT%\_mfc_test.h264"
  python -I "%ROOT%video\mkh264pcm.py" "%OUT%\_mfc_test.h264" >nul 2>&1 || py -3 -I "%ROOT%video\mkh264pcm.py" "%OUT%\_mfc_test.h264" >nul 2>&1
)
if not exist "%MFCVEC%" (echo [FAIL] no video\mfc_test.h264 and python could not generate it & exit /b 1)
rem :msb copies both files into the package before inf2cat (the INF lists them, so they are in the catalog)
call :msb Exynos9820Mfc "/p:SkipPackageVerification=true /p:ApiValidator_Enable=false /p:MwNoWx=1"
set "RC=%ERRORLEVEL%"
if exist "%OUT%\_mfc_test.h264" del /q "%OUT%\_mfc_test.h264"
exit /b %RC%

rem ---------------------------------------------------------------------------
:ufs
set "NAME=Exynos9820Ufs"
set "SRC=%SRCROOT%%NAME%"
set "DST=%OUT%\%NAME%"
if not "%UFSDST%"=="" set "DST=%UFSDST%"
set "UFSBUILD=%OUT%\_ufs-build"
echo.
echo ==== %NAME% (board %UFSBOARD% = Galaxy S10, Beyond1Dual = dual boot) ====
powershell -NoProfile -ExecutionPolicy Bypass -File "%SRC%\build-ufs.ps1" -SourceDir "%SRC%" -OutDir "%UFSBUILD%" -WideUncached -DmaWindow -Board %UFSBOARD%
if errorlevel 1 (echo [FAIL] build-ufs.ps1 & exit /b 1)
if not exist "%UFSBUILD%\%NAME%.sys" (echo [FAIL] %NAME%.sys was not produced & exit /b 1)
mkdir "%DST%"
copy /y "%UFSBUILD%\%NAME%.sys" "%DST%\" >nul
copy /y "%SRC%\%NAME%.inf" "%DST%\" >nul
powershell -NoProfile -Command "$f='%DST%\%NAME%.inf'; (Get-Content $f) -replace '^DriverVer=.*','DriverVer=%UFSVER%' | Set-Content -Encoding ASCII $f"
findstr /b /c:"DriverVer=%UFSVER%" "%DST%\%NAME%.inf" >nul || (echo [FAIL] could not stamp DriverVer & exit /b 1)
rem UfsDiag.exe stays in _ufs-build (a test tool, not part of the driver package).
goto :catsign

rem ---------------------------------------------------------------------------
:power
set "DST=%OUT%\S10ePower"
echo.
echo ==== S10ePower (clocks / temperatures / governor) ====
set "S10E_SIGN_SKIP=1"
call "%SRCROOT%S10ePower\build.bat" "%DST%"
if errorlevel 1 (set "S10E_SIGN_SKIP=" & echo [FAIL] S10ePower build.bat & exit /b 1)
set "S10E_SIGN_SKIP="
del /q "%DST%\*.obj" >nul 2>&1
for %%F in ("%DST%\*.sys" "%DST%\*.exe") do call :sign "%%~F" || exit /b 1
echo [ OK ] S10ePower
exit /b 0

rem ---------------------------------------------------------------------------
:cam
set "DST=%OUT%\S10eCam"
echo.
echo ==== S10eCam (camera bring-up stages) ====
set "S10E_SIGN_SKIP=1"
call "%SRCROOT%S10eCam\build.bat" "%DST%"
if errorlevel 1 (set "S10E_SIGN_SKIP=" & echo [FAIL] S10eCam build.bat & exit /b 1)
set "S10E_SIGN_SKIP="
del /q "%DST%\*.obj" >nul 2>&1
for %%F in ("%DST%\*.sys") do call :sign "%%~F" || exit /b 1
echo [ OK ] S10eCam
exit /b 0

rem ---------------------------------------------------------------------------
:ispdma
rem v1.20: the ISP host's DMA pool (legacy kernel driver like S10eCam; isp-s10.ps1 dma registers it, system start).
set "DST=%OUT%\S10eIspDma"
echo.
echo ==== S10eIspDma (ISP host DMA pool) ====
set "S10E_SIGN_SKIP=1"
call "%SRCROOT%S10eIspDma\build.bat" "%DST%"
if errorlevel 1 (set "S10E_SIGN_SKIP=" & echo [FAIL] S10eIspDma build.bat & exit /b 1)
set "S10E_SIGN_SKIP="
del /q "%DST%\*.obj" >nul 2>&1
for %%F in ("%DST%\*.sys") do call :sign "%%~F" || exit /b 1
echo [ OK ] S10eIspDma
exit /b 0

rem ---------------------------------------------------------------------------
:camera
set "NAME=S10eCamera"
set "DST=%OUT%\S10eCamera"
echo.
echo ==== S10eCamera (AVStream front camera) ====
set "S10E_SIGN_SKIP=1"
call "%SRCROOT%S10eCamera\build.bat" "%DST%"
if errorlevel 1 (set "S10E_SIGN_SKIP=" & echo [FAIL] S10eCamera build.bat & exit /b 1)
set "S10E_SIGN_SKIP="
del /q "%DST%\*.obj" >nul 2>&1
goto :catsign

rem ---------------------------------------------------------------------------
:diag
rem S10eDiag (kernel MMIO helper) + S10eAgent (service) + s10ekeys/s10ereboot/...: the S10e's key
rem handling. The S10's keys are the same GPIOs (gpa0-3/4/6, gpa2-4, live DT gpio_keys), so it is
rem used unchanged. Built by its own build.bat (EWDK-aware), signed here with the kit certificate.
set "DST=%OUT%\S10eDiag"
echo.
echo ==== S10eDiag (keys agent) ====
set "S10E_SIGN_SKIP=1"
call "%SRCROOT%S10eDiag\build.bat" "%DST%"
if errorlevel 1 (echo [FAIL] S10eDiag build.bat & exit /b 1)
set "S10E_SIGN_SKIP="
del /q "%DST%\*.obj" >nul 2>&1
for %%F in ("%DST%\*.sys" "%DST%\*.exe") do call :sign "%%~F" || exit /b 1
echo [ OK ] S10eDiag
exit /b 0

rem ---------------------------------------------------------------------------
:isp
rem v1.19: UMDF 2 DLL from its .vcxproj (WindowsUserModeDriver10.0 toolset), then the kit's own catalog + signature.
set "SRC=%SRCROOT%S10eIsp"
set "DST=%OUT%\S10eIsp"
echo.
echo ==== S10eIsp (camera ISP, UMDF 2 probe) ====
pushd "%SRC%" || exit /b 1
rem v1.22: always from clean intermediates - a stale S10eIsp.obj / pdb pair gave LNK4209 "debugging information
rem corrupt" (a linker warning the toolset treats as error, LNK1218) on 2026-11-18
if exist "%SRC%\ARM64" rmdir /s /q "%SRC%\ARM64"
msbuild S10eIsp.vcxproj /nologo /m /v:minimal /p:Configuration=Release /p:Platform=ARM64 /p:SignMode=Off /p:EnableInf2cat=false /p:SkipPackageVerification=true /p:ApiValidator_Enable=false
if errorlevel 1 (popd & echo [FAIL] build S10eIsp & exit /b 1)
set "DLL="
for /r "%SRC%\ARM64" %%F in (S10eIsp.dll) do if exist "%%F" set "DLL=%%F"
popd
if not defined DLL (echo [FAIL] S10eIsp.dll not found under ARM64\ & exit /b 1)
mkdir "%DST%"
copy /y "%DLL%" "%DST%\" >nul
copy /y "%SRC%\S10eIsp.inf" "%DST%\" >nul
copy /y "%SRC%\data\3AA0.txt" "%DST%\" >nul
copy /y "%SRC%\data\ISPLP.txt" "%DST%\" >nul
copy /y "%SRC%\data\sensor_itf_layout.txt" "%DST%\" >nul
call :sign "%DST%\S10eIsp.dll" || exit /b 1
inf2cat /driver:"%DST%" /os:%CATOS% /uselocaltime
if errorlevel 1 (echo [FAIL] inf2cat S10eIsp & exit /b 1)
call :sign "%DST%\S10eIsp.cat" || exit /b 1
echo [ OK ] S10eIsp
exit /b 0

rem ---------------------------------------------------------------------------
:catsign
call :sign "%DST%\%NAME%.sys" || exit /b 1
inf2cat /driver:"%DST%" /os:%CATOS% /uselocaltime
if errorlevel 1 (echo [FAIL] inf2cat %NAME% & exit /b 1)
call :sign "%DST%\%NAME%.cat" || exit /b 1
echo [ OK ] %NAME%
exit /b 0

rem ---------------------------------------------------------------------------
rem :sign <file> - up to 3 tries (antivirus often holds a file that was just
rem copied), then one verbose run so the real reason is printed.
:sign
for /l %%T in (1,1,3) do (
  signtool sign /q /fd sha256 /s %CERTSTORE% /n "%CERTNAME%" "%~1" >nul 2>&1 && exit /b 0
  timeout /t 2 /nobreak >nul
)
echo [FAIL] sign %~1 - details:
signtool sign /v /debug /fd sha256 /s %CERTSTORE% /n "%CERTNAME%" "%~1"
exit /b 1
