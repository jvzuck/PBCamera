; The smallest useful program for PBCamera.dll: it sends a moving picture with the time.
; Add the camera to Windows first, with CameraTester.exe. Then close CameraTester: only one program can send at a time.
EnableExplicit
XIncludeFile "CameraSettings.pbi"          ; the camera's name, ID and size

PrototypeC.i CreateCam(width.l, height.l, fps.f)   ; the DLL's functions are C functions
PrototypeC SendCam(camera.i, *picture)
PrototypeC.i ConnectedCam(camera.i)
PrototypeC DeleteCam(camera.i)
Define create.CreateCam, send.SendCam, connected.ConnectedCam, delete.DeleteCam
Define camera.i, image.i, font.i, *picture, *line, y, x, pitch, upsideDown, shown = -1, nextTime.d

; 1. Open the DLL and start the camera
If OpenLibrary(0, GetPathPart(ProgramFilename()) + "PBCamera.dll") = 0
  MessageRequester("Example", "PBCamera.dll isn't beside this program.") : End
EndIf
create = GetFunction(0, "scCreateCamera") : send = GetFunction(0, "scSendFrame")
connected = GetFunction(0, "scIsConnected") : delete = GetFunction(0, "scDeleteCamera")
camera = create(#CAMERA_WIDTH, #CAMERA_HEIGHT, #CAMERA_FPS)
If camera = 0
  MessageRequester("Example", "The camera couldn't start. Is another program sending to it?") : End
EndIf

; 2. An image to draw on, and memory for the picture that's sent: 3 bytes a pixel
image = CreateImage(#PB_Any, #CAMERA_WIDTH, #CAMERA_HEIGHT, 24)
font = LoadFont(#PB_Any, "Segoe UI", DesktopUnscaledY(60))
*picture = AllocateMemory(#CAMERA_WIDTH * #CAMERA_HEIGHT * 3)
OpenWindow(0, 0, 0, 360, 80, "Example", #PB_Window_SystemMenu | #PB_Window_ScreenCentered)
TextGadget(0, 20, 28, 320, 25, "")

; 3. Draw and send, until the window is closed. A bigger program would do this in a thread, as CameraTester.pb does.
nextTime = ElapsedMilliseconds()
Repeat
  If ElapsedMilliseconds() >= nextTime
    nextTime + 1000 / #CAMERA_FPS
    If ElapsedMilliseconds() - nextTime > 1000 : nextTime = ElapsedMilliseconds() : EndIf   ; don't rush after a pause
    If StartDrawing(ImageOutput(image))
      Box(0, 0, #CAMERA_WIDTH, #CAMERA_HEIGHT, RGB(20, 60, 120))
      x = (ElapsedMilliseconds() / 5) % #CAMERA_WIDTH
      Circle(x, #CAMERA_HEIGHT * 2 / 3, 60, RGB(255, 160, 0))
      DrawingMode(#PB_2DDrawing_Transparent) : DrawingFont(FontID(font))
      DrawText(40, 40, FormatDate("%hh:%ii:%ss", Date()), RGB(255, 255, 255))
      ; Copy it line by line. The camera wants the top line first, but Windows often keeps the bottom line first.
      pitch = DrawingBufferPitch()
      upsideDown = DrawingBufferPixelFormat() & #PB_PixelFormat_ReversedY
      For y = 0 To #CAMERA_HEIGHT - 1
        *line = DrawingBuffer() + y * pitch
        If upsideDown : *line = DrawingBuffer() + (#CAMERA_HEIGHT - 1 - y) * pitch : EndIf
        CopyMemory(*line, *picture + y * #CAMERA_WIDTH * 3, #CAMERA_WIDTH * 3)
      Next
      StopDrawing()
      send(camera, *picture)
    EndIf
    If connected(camera) <> shown          ; only when it changes, so the text doesn't flicker
      shown = connected(camera)
      If shown : SetGadgetText(0, "An app is using the camera.") : Else : SetGadgetText(0, "No app is using the camera.") : EndIf
    EndIf
  EndIf
Until WaitWindowEvent(1) = #PB_Event_CloseWindow

; 4. Stop the camera
delete(camera)
