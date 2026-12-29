; The settings of the virtual camera. PBCamera.pb, CameraTester.pb and Example.pb all read this file.
; IMPORTANT: every program needs its own name AND its own ID, or two programs' cameras will clash.
; Get a new ID in PowerShell with:  [guid]::NewGuid().ToString("B").ToUpper()
; Remove the old camera from Windows before you change the ID.
#CAMERA_NAME$ = "PureBasic Camera Demo"
#CAMERA_ID$   = "{5223E753-5005-49CC-B646-DC845F822CEB}"
; Leave this one alone. It only lets the compiler remind you.
#CAMERA_DEMO_ID$ = "{5223E753-5005-49CC-B646-DC845F822CEB}"
; Shown until a program sends a picture. Width and height must be multiples of 4.
#CAMERA_WIDTH  = 1280
#CAMERA_HEIGHT = 720
#CAMERA_FPS    = 30.0
