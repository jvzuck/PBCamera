; Sends a moving test picture to PBCamera.dll, and adds or removes that camera in Windows.
EnableExplicit
XIncludeFile "CameraSettings.pbi"          ; the camera's name, ID and size
#W = #CAMERA_WIDTH : #H = #CAMERA_HEIGHT : #FPS = #CAMERA_FPS   ; the drawing is made for 1280 x 720
Enumeration : #Win : #State : #Status : #Add : #Remove : #Font : #FontBig : EndEnumeration
PrototypeC.i CreateCam(width.l, height.l, fps.f)
PrototypeC DeleteCam(camera.i)
PrototypeC SendCam(camera.i, *bits)
PrototypeC.i ConnectedCam(camera.i)
Global create.CreateCam, remove.DeleteCam, send.SendCam, connected.ConnectedCam
Global gCam.i, gQuit.i, gSent.i, gImage.i, *gBits, gDll$

Procedure DrawPicture(n)
  Protected x, y, pitch, *from, *to, flipped
  If StartDrawing(ImageOutput(gImage))
    Box(0, 0, 427, #H, RGB(200, 40, 40)) : Box(427, 0, 426, #H, RGB(40, 160, 60)) : Box(853, 0, 427, #H, RGB(50, 80, 210))
    x = (n * 8) % 2160 - 1080
    x = 100 + Abs(x)
    Circle(x, 420, 70, RGB(255, 220, 0))
    DrawingMode(#PB_2DDrawing_Transparent)
    DrawingFont(FontID(#FontBig))
    DrawText(30, 20, "TOP LEFT", RGB(255, 255, 255))
    DrawText(30, 580, "PureBasic camera  " + FormatDate("%hh:%ii:%ss", Date()) + "  picture " + Str(n), RGB(255, 255, 255))
    pitch = DrawingBufferPitch()
    flipped = DrawingBufferPixelFormat() & #PB_PixelFormat_ReversedY
    For y = 0 To #H - 1
      If flipped : *from = DrawingBuffer() + (#H - 1 - y) * pitch : Else : *from = DrawingBuffer() + y * pitch : EndIf
      CopyMemory(*from, *gBits + y * #W * 3, #W * 3)
    Next
    StopDrawing()
  EndIf
EndProcedure

Procedure SendThread(unused)
  Protected n, wait.q, start.q = ElapsedMilliseconds()
  While gQuit = 0
    n + 1
    DrawPicture(n)
    send(gCam, *gBits)
    gSent = n
    wait = start + n * 1000 / #FPS - ElapsedMilliseconds()
    If wait > 0 : Delay(wait) : EndIf
  Wend
EndProcedure

Procedure.i IsAdded()
  Protected key.i
  If RegOpenKeyEx_(#HKEY_CLASSES_ROOT, "CLSID\" + #CAMERA_ID$ + "\InprocServer32", 0, #KEY_READ, @key) = 0
    RegCloseKey_(key)
    ProcedureReturn #True
  EndIf
EndProcedure

Procedure ShowState()
  If IsAdded()
    SetGadgetText(#State, "The test camera is added to Windows.")
  Else
    SetGadgetText(#State, "The test camera is NOT added to Windows.")
  EndIf
  DisableGadget(#Add, IsAdded()) : DisableGadget(#Remove, 1 - IsAdded())
EndProcedure

Procedure Register(add)
  Protected sei.SHELLEXECUTEINFO, verb$ = "runas", file$ = "regsvr32.exe", params$ = "/s ", code.l
  If add = 0 : params$ + "/u " : EndIf
  params$ + Chr(34) + gDll$ + Chr(34)
  sei\cbSize = SizeOf(SHELLEXECUTEINFO) : sei\fMask = $40 : sei\hwnd = WindowID(#Win)
  sei\lpVerb = @verb$ : sei\lpFile = @file$ : sei\lpParameters = @params$
  If ShellExecuteEx_(@sei) And sei\hProcess
    WaitForSingleObject_(sei\hProcess, 30000)
    GetExitCodeProcess_(sei\hProcess, @code)
    CloseHandle_(sei\hProcess)
    If code : MessageRequester("Camera tester", "Windows reported error " + Str(code) + ".") : EndIf
  EndIf
  ShowState()
EndProcedure

gDll$ = GetPathPart(ProgramFilename()) + "PBCamera.dll"
If OpenLibrary(0, gDll$) = 0
  MessageRequester("Camera tester", "PBCamera.dll isn't beside this program.") : End
EndIf
create = GetFunction(0, "scCreateCamera") : remove = GetFunction(0, "scDeleteCamera")
send = GetFunction(0, "scSendFrame") : connected = GetFunction(0, "scIsConnected")
gCam = create(#W, #H, #FPS)
If gCam = 0
  MessageRequester("Camera tester", "The camera couldn't start. Is Camera tester already open?") : End
EndIf
gImage = CreateImage(#PB_Any, #W, #H, 24)
*gBits = AllocateMemory(#W * #H * 3)
LoadFont(#Font, "Segoe UI", 11) : LoadFont(#FontBig, "Segoe UI", DesktopUnscaledY(48))   ; the same size in the picture at any screen scaling
OpenWindow(#Win, 0, 0, 440, 190, "Camera tester", #PB_Window_SystemMenu | #PB_Window_MinimizeGadget | #PB_Window_ScreenCentered)
SetGadgetFont(#PB_Default, FontID(#Font))
TextGadget(#State, 20, 20, 400, 25, "") : TextGadget(#Status, 20, 50, 400, 50, "")
ButtonGadget(#Add, 20, 120, 190, 40, "Add test camera") : ButtonGadget(#Remove, 230, 120, 190, 40, "Remove test camera")
ShowState()
Define thread = CreateThread(@SendThread(), 0), event
AddWindowTimer(#Win, 1, 500)
Repeat
  event = WaitWindowEvent()
  Select event
    Case #PB_Event_Timer
      If connected(gCam)
        SetGadgetText(#Status, "Pictures sent: " + Str(gSent) + #LF$ + "An app is using the camera.")
      Else
        SetGadgetText(#Status, "Pictures sent: " + Str(gSent) + #LF$ + "No app is using the camera.")
      EndIf
    Case #PB_Event_Gadget
      Select EventGadget()
        Case #Add : Register(#True)
        Case #Remove : Register(#False)
      EndSelect
  EndSelect
Until event = #PB_Event_CloseWindow
gQuit = #True
WaitThread(thread, 2000)
remove(gCam)
