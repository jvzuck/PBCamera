# PBCamera (beta)

A virtual camera for Windows, written in PureBasic. Your program sends pictures, and Zoom or a browser sees them as a webcam. The DLL is PureBasic only, with no other libraries.

**Based on the design of [Softcam](https://github.com/tshino/softcam) by tshino.** PBCamera follows how Softcam works and offers the same functions, rewritten in PureBasic. Thank you, tshino! It isn't part of the Softcam project, so please don't report PBCamera's problems there.

## Get it

- **Ready to run:** download the zip from this repository's Releases page. It holds the finished `PBCamera.dll`, `CameraTester.exe`, `Example.exe` and the source.
- **Build it yourself:** run `build.cmd`. It expects the 64-bit PureBasic in `C:\Program Files\PureBasic`, and makes the same three files.

## Start

1. Put the folder where it can stay. Windows remembers where `PBCamera.dll` is, so remove the camera before you move or delete the folder.
2. Open `CameraTester.exe`, click **Add test camera** and approve the Windows prompt.
3. Restart Zoom or your browser, and choose **PureBasic Camera Demo**.

To remove the camera, click **Remove test camera**.

## Before you share a program

Set your own camera name **and** your own ID in `CameraSettings.pbi`, and build again. Two programs with the same ID clash. Remove the camera from Windows before you change the ID.

To get a new ID, run this in PowerShell:

```powershell
[guid]::NewGuid().ToString("B").ToUpper()
```

## Functions

All of them are C functions, so use `PrototypeC`. `Example.pb` is a small complete program that uses them.

| Function | What it does |
| --- | --- |
| `camera = scCreateCamera(width.l, height.l, fps.f)` | Starts the camera. 0 means it failed. Width and height must be multiples of 4, up to 8192. |
| `scSendFrame(camera, *picture)` | Sends a picture: 24-bit BGR, top line first, no padding, so width * height * 3 bytes. |
| `scIsConnected(camera)` | Returns 1 while an app is showing the camera. |
| `scWaitForConnection(camera, seconds.f)` | Waits for an app to show the camera. 0 seconds waits forever. |
| `scDeleteCamera(camera)` | Stops sending. |

- Keep sending, even if the picture doesn't change. After 2 seconds without one, apps show the last picture, darkened.
- Only one program at a time can send to a camera.
- An app takes the picture size when it opens the camera, so always use the same size, and set that size in `CameraSettings.pbi` too.

## Adding the camera from an installer

Run these as administrator:

```bat
rem add
regsvr32 /s "path\PBCamera.dll"
rem remove
regsvr32 /s /u "path\PBCamera.dll"
```

Apps that have used the camera keep the DLL open until they're closed.

## Tested

Windows 11, PureBasic 6.41 x64, C backend with the optimizer. Zoom, Chrome and Edge, at 1280 x 720.

The longest run was 66 minutes in Zoom and Edge at the same time. Edge measured 30.0 pictures a second, a longest wait of 117 ms, and no stops of over a second.

## Not tested, and limits

- Teams lists the camera, but it hasn't been tried in a real meeting.
- 64-bit only. 32-bit apps won't see it. A 32-bit version would need the 32-bit PureBasic, and hasn't been tried.
- Windows Settings and the Windows Camera app don't list this kind of camera (DirectShow).
- Windows 10 and the ASM backend haven't been tried.

## Checking the DLL

`tests\run-tests.cmd` checks the DLL without adding it to Windows, in about a minute. It needs `tests\camtest.exe`, which is in the release zip. To build that yourself with MinGW-w64, run this in the `tests` folder:

```
x86_64-w64-mingw32-g++ -O2 -static -municode -o camtest.exe camtest.cpp -lole32 -loleaut32 -lstrmiids -luuid -lwinmm -lpsapi -ladvapi32
```

The test program is C++ so that it checks the DLL independently. The camera itself doesn't need it.

## License and credits

PBCamera uses the [MIT license](LICENSE). You can use it, change it and share it, also in programs you sell, as long as [LICENSES.txt](LICENSES.txt) goes along with it.

- [Softcam](https://github.com/tshino/softcam), Copyright (c) 2020 tshino, MIT license. PBCamera follows its design and has the same functions.
- Microsoft's DirectShow base classes, Copyright (c) Microsoft Corporation, MIT license. Softcam uses them.

The full text of all three licenses is in [LICENSES.txt](LICENSES.txt).
