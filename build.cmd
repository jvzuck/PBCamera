@echo off
rem Compiles PBCamera.dll, CameraTester.exe and Example.exe. It does not add the camera to Windows.
set "PB=C:\Program Files\PureBasic\Compilers\pbcompilerc.exe"
"%PB%" "%~dp0PBCamera.pb" /DLL /OPTIMIZER /OUTPUT "%~dp0PBCamera.dll"
if errorlevel 1 exit /b 1
"%PB%" "%~dp0CameraTester.pb" /OPTIMIZER /THREAD /DPIAWARE /XP /OUTPUT "%~dp0CameraTester.exe"
if errorlevel 1 exit /b 1
"%PB%" "%~dp0Example.pb" /OPTIMIZER /DPIAWARE /XP /OUTPUT "%~dp0Example.exe"
exit /b %ERRORLEVEL%
