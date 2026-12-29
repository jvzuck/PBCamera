@echo off
rem Tests the camera without adding it to Windows. Takes about a minute.
rem The ID comes from CameraSettings.pbi: the text between the quotes on the line that starts with #CAMERA_ID$
set "CAMID="
for /f tokens^=2^ delims^=^" %%a in ('findstr /b /l /c:"#CAMERA_ID$" "%~dp0..\CameraSettings.pbi"') do set "CAMID=%%a"
if not defined CAMID echo No #CAMERA_ID$ found in CameraSettings.pbi & exit /b 1
"%~dp0camtest.exe" "%~dp0..\PBCamera.dll" %CAMID%
