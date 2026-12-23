@echo off
rem Compiles the x64 and arm64 headers and collects the libraries they are linked with.
rem Usage: head_src\build-heads.bat C:\llvm-mingw
setlocal
if not exist "%~1\bin\ld.lld.exe" (
	echo Usage: %~nx0 LLVM_MINGW_DIRECTORY
	exit /b 1
)

rem Without an architecture, run this script once for each
if "%~2"=="" (
	call "%~f0" "%~f1" x64 x86_64
	if errorlevel 1 exit /b 1
	call "%~f0" "%~f1" arm64 aarch64
	if errorlevel 1 exit /b 1
	echo Done
	exit /b 0
)

echo Building %2
set "PATH=%~f1\bin;%PATH%"
set "LIBDIR=%~f1\%3-w64-mingw32\lib"
set "HEAD=head-%2"
set "W32API=w32api-%2"
cd /d "%~dp0.."
if not exist %HEAD% mkdir %HEAD%
if not exist %W32API% mkdir %W32API%

for %%F in (head guihead\guihead consolehead\consolehead) do (
	%3-w64-mingw32-clang.exe -Os -w -c head_src\%%F.c -o %HEAD%\%%~nF.o
	if errorlevel 1 exit /b 1
)
for %%L in (crt2.o libmingw32.a libmingwex.a libmsvcrt.a libmoldname.a libkernel32.a libuser32.a libadvapi32.a libshell32.a) do (
	copy /y "%LIBDIR%\%%L" %W32API%\%%L >nul
	if errorlevel 1 exit /b 1
)

rem LLVM's equivalent of libgcc
if exist %W32API%\libgcc.a del %W32API%\libgcc.a
for /f "delims=" %%G in ('%3-w64-mingw32-clang.exe --rtlib^=compiler-rt -print-libgcc-file-name') do copy /y "%%~fG" %W32API%\libgcc.a >nul
if not exist %W32API%\libgcc.a (
	echo Compiler runtime library not found for %2
	exit /b 1
)
exit /b 0
