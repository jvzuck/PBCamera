; =============================================================================
;  PBCamera.dll  -  a Windows virtual camera written only in PureBasic (beta)
;
;  Zoom, Teams and browsers load this DLL and use it as a webcam (a DirectShow source filter).
;  Programs like Example.pb load the same DLL and send it pictures with scCreateCamera, scSendFrame and so on,
;  the same functions as softcam.dll.
;
;  Based on the design of Softcam by tshino: https://github.com/tshino/softcam
;  Softcam is MIT licensed, Copyright (c) 2020 tshino. Thank you!
;
;  MIT license, Copyright (c) 2026 Jonathan Zuck. See LICENSES.txt.
;
;  Rules for this file, because it runs inside other people's programs:
;   - no PureBasic strings, lists, maps, files or windows. Plain memory and Windows' own functions only.
;   - never wait forever for the sending program.
;   - every method checks its pointers.
;
;  Compile (x64):  pbcompilerc PBCamera.pb /DLL /OPTIMIZER /OUTPUT PBCamera.dll
; =============================================================================
EnableExplicit

CompilerIf #PB_Compiler_ExecutableFormat <> #PB_Compiler_DLL
  CompilerError "Compile this as a DLL (build.cmd does)."
CompilerEndIf

;- ---- Settings --------------------------------------------------------------
XIncludeFile "CameraSettings.pbi"          ; the camera's name, ID and size

CompilerIf #CAMERA_ID$ = #CAMERA_DEMO_ID$
  CompilerWarning "This is the demo name and ID. Set your own in CameraSettings.pbi before you share your program."
CompilerEndIf

#STALE_MS    = 2000                        ; a sender or an app that's silent this long is gone
#RESEND_MS   = 500                         ; repeat the last picture when nothing new comes
#MAGIC       = $31434250                   ; "PBC1"
#HEADER      = 64                          ; picture starts here in the shared memory

;- ---- Windows constants ------------------------------------------------------
#S_OK_                 = 0
#S_FALSE_              = 1
#E_NOTIMPL_            = $FFFFFFFF80004001
#E_NOINTERFACE_        = $FFFFFFFF80004002
#E_POINTER_            = $FFFFFFFF80004003
#E_FAIL_               = $FFFFFFFF80004005
#E_UNEXPECTED_         = $FFFFFFFF8000FFFF
#E_OUTOFMEMORY_        = $FFFFFFFF8007000E
#E_INVALIDARG_         = $FFFFFFFF80070057
#CLASS_NOCLASS_        = $FFFFFFFF80040111
#CLASS_NOAGG_          = $FFFFFFFF80040110
#PROP_SET_             = $FFFFFFFF80070492         ; E_PROP_SET_UNSUPPORTED
#PROP_ID_              = $FFFFFFFF80070490         ; E_PROP_ID_UNSUPPORTED
#VFW_TYPE_NO_          = $FFFFFFFF8004022A         ; VFW_E_TYPE_NOT_ACCEPTED
#VFW_NO_TYPES_         = $FFFFFFFF80040207         ; VFW_E_NO_ACCEPTABLE_TYPES
#VFW_CONNECTED_        = $FFFFFFFF80040204         ; VFW_E_ALREADY_CONNECTED
#VFW_NOTSTOPPED_       = $FFFFFFFF80040224         ; VFW_E_NOT_STOPPED
#VFW_NOTCONNECTED_     = $FFFFFFFF80040209         ; VFW_E_NOT_CONNECTED
#VFW_DIRECTION_        = $FFFFFFFF80040208         ; VFW_E_INVALID_DIRECTION
#VFW_NOTFOUND_         = $FFFFFFFF80040216         ; VFW_E_NOT_FOUND
#VFW_NOTRANSPORT_      = $FFFFFFFF80040266         ; VFW_E_NO_TRANSPORT

#STATE_STOPPED = 0
#STATE_PAUSED  = 1
#STATE_RUNNING = 2

;- ---- Windows structures -----------------------------------------------------
Structure VMediaType Align #PB_Structure_AlignC
  major.GUID
  subtype.GUID
  bFixed.l
  bTemporal.l
  sampleSize.l
  format.GUID
  *pUnk
  cbFormat.l
  *pbFormat
EndStructure

Structure VVideoInfo                       ; VIDEOINFOHEADER, 88 bytes
  srcL.l : srcT.l : srcR.l : srcB.l
  tgtL.l : tgtT.l : tgtR.l : tgtB.l
  bitRate.l
  bitErrorRate.l
  frameTime.q
  biSize.l
  biWidth.l
  biHeight.l
  biPlanes.w
  biBitCount.w
  biCompression.l
  biSizeImage.l
  biXPels.l
  biYPels.l
  biClrUsed.l
  biClrImportant.l
EndStructure

Structure VStreamCaps                      ; VIDEO_STREAM_CONFIG_CAPS, 128 bytes
  guid.GUID
  standard.l
  inW.l : inH.l
  minCropW.l : minCropH.l
  maxCropW.l : maxCropH.l
  cropGranX.l : cropGranY.l : cropAlignX.l : cropAlignY.l
  minOutW.l : minOutH.l
  maxOutW.l : maxOutH.l
  outGranX.l : outGranY.l
  stretchX.l : stretchY.l : shrinkX.l : shrinkY.l
  pad.l
  minTime.q
  maxTime.q
  minRate.l
  maxRate.l
EndStructure

Structure VAllocProps
  count.l
  size.l
  align.l
  prefix.l
EndStructure

Structure VPinInfo Align #PB_Structure_AlignC
  *filter
  direction.l
  name.w[128]
EndStructure

Structure VFilterInfo Align #PB_Structure_AlignC
  name.w[128]
  *graph
EndStructure

Structure VQuality
  type.l
  proportion.l
  late.q
  stamp.q
EndStructure

Structure VRegPinTypes Align #PB_Structure_AlignC
  *major
  *minor
EndStructure

Structure VRegPins Align #PB_Structure_AlignC
  *name
  rendered.l
  output.l
  zero.l
  many.l
  *toFilter
  *toPin
  types.l
  *type
EndStructure

Structure VRegFilter2 Align #PB_Structure_AlignC
  version.l
  merit.l
  pins.l
  *pin
EndStructure

;- ---- Windows functions PureBasic does not know -----------------------------
Import "kernel32.lib"
  GetTickCount64.q()
EndImport

Macro GetTickCount64_()
  GetTickCount64()
EndMacro

;- ---- Windows interfaces we call ---------------------------------------------
Interface VUnknown
  QueryInterface.l(*iid, *out)
  AddRef.l()
  Release.l()
EndInterface

Interface VPin Extends VUnknown
  Connect.l(*pin, *mt)
  ReceiveConnection.l(*pin, *mt)
  Disconnect.l()
  ConnectedTo.l(*out)
  ConnectionMediaType.l(*mt)
  QueryPinInfo.l(*info)
  QueryDirection.l(*dir)
  QueryId.l(*id)
  QueryAccept.l(*mt)
  EnumMediaTypes.l(*out)
  QueryInternalConnections.l(*pins, *count)
  EndOfStream.l()
  BeginFlush.l()
  EndFlush.l()
  NewSegment.l(start.q, stop.q, rate.d)
EndInterface

Interface VMemInputPin Extends VUnknown
  GetAllocator.l(*out)
  NotifyAllocator.l(*alloc, readOnly.l)
  GetAllocatorRequirements.l(*props)
  Receive.l(*sample)
  ReceiveMultiple.l(*samples, count.l, *done)
  ReceiveCanBlock.l()
EndInterface

Interface VMemAllocator Extends VUnknown
  SetProperties.l(*wanted, *actual)
  GetProperties.l(*props)
  Commit.l()
  Decommit.l()
  GetBuffer.l(*sample, *start, *stop, flags.l)
  ReleaseBuffer.l(*sample)
EndInterface

Interface VMediaSample Extends VUnknown
  GetPointer.l(*out)
  GetSize.l()
  GetTime.l(*start, *stop)
  SetTime.l(*start, *stop)
  IsSyncPoint.l()
  SetSyncPoint.l(yes.l)
  IsPreroll.l()
  SetPreroll.l(yes.l)
  GetActualDataLength.l()
  SetActualDataLength.l(length.l)
  GetMediaType.l(*out)
  SetMediaType.l(*mt)
  IsDiscontinuity.l()
  SetDiscontinuity.l(yes.l)
  GetMediaTime.l(*start, *stop)
  SetMediaTime.l(*start, *stop)
EndInterface

Interface VFilterMapper2 Extends VUnknown
  CreateCategory.l(*category, merit.l, *description)
  UnregisterFilter.l(*category, *instance, *clsid)
  RegisterFilter.l(*clsid, *name, *moniker, *category, *instance, *info)
  EnumMatchingFilters.l(*out, flags.l, exact.l, merit.l, inNeeded.l, cIn.l, *inTypes, *medIn, *catIn, render.l, outNeeded.l, cOut.l, *outTypes, *medOut, *catOut)
EndInterface

;- ---- Our own objects ---------------------------------------------------------
; What an app holds is a pointer to a VSlot. The first field must be the method table.
Structure VSlot
  *vt
  *obj                                     ; its VCamera
  isPin.i
EndStructure

Structure VHeader                          ; start of the shared memory, 64 bytes
  magic.l
  imageOffset.l
  width.l
  height.l
  fps.f
  active.l
  senderTick.q                             ; GetTickCount64 is the same in every program
  receiverTick.q
  counter.q
  session.q
EndStructure

Structure VLink                            ; a connection to the shared memory
  mutex.i
  map.i
  *head.VHeader
  width.l
  height.l
  fps.f
EndStructure

Structure VCamera                          ; the filter and its one pin share a count
  filterBase.VSlot                         ; IBaseFilter
  filterConfig.VSlot                       ; IAMStreamConfig on the filter
  pinBase.VSlot                            ; IPin
  pinConfig.VSlot                          ; IAMStreamConfig on the pin
  pinProps.VSlot                           ; IKsPropertySet
  pinQuality.VSlot                         ; IQualityControl
  refs.l
  state.l
  lock.CRITICAL_SECTION                    ; everything but the time
  timeLock.CRITICAL_SECTION                ; sampleTime and interval
  *graph                                   ; not counted, as DirectShow requires
  clock.VUnknown
  name.w[128]
  width.l
  height.l
  fps.f
  peer.VPin                                ; the pin we're connected to
  input.VMemInputPin
  alloc.VMemAllocator
  connectedTime.q                          ; frame time in the agreed format
  thread.i
  stopEvent.i
  sampleTime.q                             ; 100 ns
  interval.l                               ; ms
  *last                                    ; the last picture, for when the sender is gone
EndStructure

Structure VEnum                            ; IEnumPins and IEnumMediaTypes
  *vt
  refs.l
  *obj.VCamera
  pos.l
  types.l                                  ; #True for media types
EndStructure

Structure VSender
  link.VLink
EndStructure

Global gInstance.i
Global gLock.CRITICAL_SECTION              ; counts
Global gObjects.l, gServerLocks.l
Global gFactorySlot.VSlot
Global gCameraID.GUID                      ; #CAMERA_ID$ as Windows uses it
Global gGoodID.i                           ; #False when #CAMERA_ID$ isn't written correctly
Global *gSender.VSender

;- ---- IDs ---------------------------------------------------------------------
Macro ID(id1, id2, id3, d0, d1, d2, d3, d4, d5, d6, d7)
  Data.l id1
  Data.w id2, id3
  Data.a d0, d1, d2, d3, d4, d5, d6, d7
EndMacro

DataSection
  GUID_Null:
  ID(0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)
  IID_Unknown:
  ID($00000000, $0000, $0000, $C0, $00, $00, $00, $00, $00, $00, $46)
  IID_Factory:
  ID($00000001, $0000, $0000, $C0, $00, $00, $00, $00, $00, $00, $46)
  IID_Persist:
  ID($0000010C, $0000, $0000, $C0, $00, $00, $00, $00, $00, $00, $46)
  IID_MediaFilter:
  ID($56A86899, $0AD4, $11CE, $B0, $3A, $00, $20, $AF, $0B, $A7, $70)
  IID_BaseFilter:
  ID($56A86895, $0AD4, $11CE, $B0, $3A, $00, $20, $AF, $0B, $A7, $70)
  IID_Pin:
  ID($56A86891, $0AD4, $11CE, $B0, $3A, $00, $20, $AF, $0B, $A7, $70)
  IID_EnumPins:
  ID($56A86892, $0AD4, $11CE, $B0, $3A, $00, $20, $AF, $0B, $A7, $70)
  IID_EnumMediaTypes:
  ID($89C31040, $846B, $11CE, $97, $D3, $00, $AA, $00, $55, $59, $5A)
  IID_MemInputPin:
  ID($56A8689D, $0AD4, $11CE, $B0, $3A, $00, $20, $AF, $0B, $A7, $70)
  IID_MemAllocator:
  ID($56A8689C, $0AD4, $11CE, $B0, $3A, $00, $20, $AF, $0B, $A7, $70)
  IID_QualityControl:
  ID($56A868A5, $0AD4, $11CE, $B0, $3A, $00, $20, $AF, $0B, $A7, $70)
  IID_StreamConfig:
  ID($C6E13340, $30AC, $11D0, $A1, $8C, $00, $A0, $C9, $11, $89, $56)
  IID_KsPropertySet:
  ID($31EFAC30, $515C, $11D0, $A9, $AA, $00, $AA, $00, $61, $BE, $93)
  IID_FilterMapper2:
  ID($B79BB0B0, $33C1, $11D1, $AB, $E1, $00, $A0, $C9, $05, $F3, $75)
  CLSID_FilterMapper2:
  ID($CDA42200, $BD88, $11D0, $BD, $4E, $00, $A0, $C9, $11, $CE, $86)
  CLSID_MemoryAllocator:
  ID($1E651CC0, $B199, $11D0, $82, $12, $00, $C0, $4F, $C3, $2C, $45)
  CLSID_VideoInputs:
  ID($860BB310, $5D01, $11D0, $BD, $3B, $00, $A0, $C9, $11, $CE, $86)
  TYPE_Video:
  ID($73646976, $0000, $0010, $80, $00, $00, $AA, $00, $38, $9B, $71)
  TYPE_RGB24:
  ID($E436EB7D, $524F, $11CE, $9F, $53, $00, $20, $AF, $0B, $A7, $70)
  TYPE_VideoInfo:
  ID($05589F80, $C356, $11CE, $BF, $01, $00, $AA, $00, $55, $59, $5A)
  PROPS_Pin:
  ID($9B00F101, $1567, $11D1, $B3, $F1, $00, $AA, $00, $37, $61, $C5)
  CATEGORY_Capture:
  ID($FB6C4281, $0353, $11D1, $90, $5F, $00, $00, $C0, $CC, $16, $BA)

  ; Names, kept as plain data so no PureBasic strings are needed. The camera's own come from CameraSettings.pbi.
  N_Camera:
  Data.s #CAMERA_NAME$
  N_Pin:
  Data.s "Output"
  N_PinId:
  Data.s "1"
  N_CameraID:
  Data.s #CAMERA_ID$
  N_Mutex:                                 ; these contain the ID, so every camera has its own
  Data.s #CAMERA_ID$ + "/Mutex"
  N_Memory:
  Data.s #CAMERA_ID$ + "/Memory"
  N_ClsidKey:
  Data.s "CLSID\" + #CAMERA_ID$
  N_InprocKey:
  Data.s "CLSID\" + #CAMERA_ID$ + "\InprocServer32"
  N_Threading:
  Data.s "ThreadingModel"
  N_Both:
  Data.s "Both"
EndDataSection

;- ---- Small helpers -------------------------------------------------------------
Procedure.i SameID(*a, *b)
  ProcedureReturn CompareMemory(*a, *b, 16)
EndProcedure

Procedure.i GetMem(size.i)                 ; zeroed, shared by all threads
  ProcedureReturn HeapAlloc_(GetProcessHeap_(), #HEAP_ZERO_MEMORY, size)
EndProcedure

Procedure FreeMem(*mem)
  If *mem
    HeapFree_(GetProcessHeap_(), 0, *mem)
  EndIf
EndProcedure

Procedure.l Count(*counter.Long, change.l)
  Protected now.l
  EnterCriticalSection_(@gLock)
  *counter\l + change
  now = *counter\l
  LeaveCriticalSection_(@gLock)
  ProcedureReturn now
EndProcedure

Procedure CopyName(*from.Word, *dest.Word, room.l)
  While room > 1 And *from\w
    *dest\w = *from\w
    *from + 2
    *dest + 2
    room - 1
  Wend
  *dest\w = 0
EndProcedure

; Reads "{8-4-4-4-12}" hex digits. By hand, because this runs while Windows is still loading the DLL.
Procedure.i ParseID(*text, *id)
  Protected i, c, v, digit, at
  For i = 0 To 37
    c = PeekW(*text + i * 2) & $FFFF       ; a text that's too short stops at its closing zero
    Select i
      Case 0
        If c <> '{' : ProcedureReturn #False : EndIf
      Case 9, 14, 19, 24
        If c <> '-' : ProcedureReturn #False : EndIf
      Case 37
        If c <> '}' : ProcedureReturn #False : EndIf
      Default
        If c >= '0' And c <= '9'
          v = c - '0'
        ElseIf c >= 'A' And c <= 'F'
          v = c - 'A' + 10
        ElseIf c >= 'a' And c <= 'f'
          v = c - 'a' + 10
        Else
          ProcedureReturn #False
        EndIf
        at = digit >> 1                    ; the first three numbers are stored lowest byte first
        If at < 4
          at = 3 - at
        ElseIf at < 6
          at = 9 - at
        ElseIf at < 8
          at = 13 - at
        EndIf
        If digit & 1
          PokeA(*id + at, PeekA(*id + at) | v)
        Else
          PokeA(*id + at, v << 4)
        EndIf
        digit + 1
    EndSelect
  Next
  ProcedureReturn Bool(PeekW(*text + 76) = 0)
EndProcedure

;- ---- Shared memory ---------------------------------------------------------------
Procedure.i LinkLock(*link.VLink)
  Protected got.l = WaitForSingleObject_(*link\mutex, 100)
  ProcedureReturn Bool(got = 0 Or got = $80)  ; $80: the other program ended while holding it
EndProcedure

Procedure LinkUnlock(*link.VLink)
  ReleaseMutex_(*link\mutex)
EndProcedure

Procedure LinkClose(*link.VLink)
  If *link\head  : UnmapViewOfFile_(*link\head) : *link\head = 0  : EndIf
  If *link\map   : CloseHandle_(*link\map)      : *link\map = 0   : EndIf
  If *link\mutex : CloseHandle_(*link\mutex)    : *link\mutex = 0 : EndIf
EndProcedure

Procedure.i GoodSize(w.l, h.l)
  ProcedureReturn Bool(w >= 4 And w <= 8192 And h >= 4 And h <= 8192 And w % 4 = 0 And h % 4 = 0)
EndProcedure

; Finds a sending program that is alive. #False when there is none.
Procedure.i LinkOpen(*link.VLink)
  Protected info.MEMORY_BASIC_INFORMATION, ok, *h.VHeader
  *link\map = OpenFileMapping_(#FILE_MAP_WRITE, 0, ?N_Memory)
  If *link\map = 0
    ProcedureReturn #False
  EndIf
  *link\mutex = CreateMutex_(0, 0, ?N_Mutex)
  *link\head = MapViewOfFile_(*link\map, #FILE_MAP_WRITE, 0, 0, 0)
  If *link\head And *link\mutex
    If VirtualQuery_(*link\head, @info, SizeOf(MEMORY_BASIC_INFORMATION)) And info\RegionSize > #HEADER
      If LinkLock(*link)
        *h = *link\head
        If *h\magic = #MAGIC And *h\active And GetTickCount64_() - *h\senderTick < #STALE_MS
          If GoodSize(*h\width, *h\height) And *h\imageOffset = #HEADER
            If info\RegionSize >= #HEADER + *h\width * *h\height * 3
              *link\width  = *h\width
              *link\height = *h\height
              *link\fps    = *h\fps
              ok = #True
            EndIf
          EndIf
        EndIf
        LinkUnlock(*link)
      EndIf
    EndIf
  EndIf
  If ok = #False
    LinkClose(*link)
  EndIf
  ProcedureReturn ok
EndProcedure

;- ---- Picture format -----------------------------------------------------------------
Procedure FreeMediaType(*mt.VMediaType)    ; the contents, not *mt itself
  Protected unk.VUnknown
  If *mt\pbFormat
    CoTaskMemFree_(*mt\pbFormat)
    *mt\pbFormat = 0
  EndIf
  *mt\cbFormat = 0
  If *mt\pUnk
    unk = *mt\pUnk
    unk\Release()
    *mt\pUnk = 0
  EndIf
EndProcedure

Procedure.l FillMediaType(*c.VCamera, *mt.VMediaType)
  Protected *v.VVideoInfo, fps.d, rate.d, size.l
  *v = CoTaskMemAlloc_(SizeOf(VVideoInfo))
  If *v = 0
    ProcedureReturn #E_OUTOFMEMORY_
  EndIf
  FillMemory(*v, SizeOf(VVideoInfo), 0)
  FillMemory(*mt, SizeOf(VMediaType), 0)
  size = *c\width * *c\height * 3          ; widths are multiples of 4, so lines need no padding
  fps  = *c\fps
  rate = size * 8.0 * fps
  If rate > 2147483647.0 : rate = 2147483647.0 : EndIf
  *v\bitRate       = Int(rate)
  *v\frameTime     = Int(10000000.0 / fps + 0.5)
  *v\biSize        = 40
  *v\biWidth       = *c\width
  *v\biHeight      = *c\height             ; positive: bottom line first
  *v\biPlanes      = 1
  *v\biBitCount    = 24
  *v\biSizeImage   = size
  CopyMemory(?TYPE_Video, @*mt\major, 16)
  CopyMemory(?TYPE_RGB24, @*mt\subtype, 16)
  CopyMemory(?TYPE_VideoInfo, @*mt\format, 16)
  *mt\bFixed     = 1
  *mt\sampleSize = size
  *mt\cbFormat   = SizeOf(VVideoInfo)
  *mt\pbFormat   = *v
  ProcedureReturn #S_OK_
EndProcedure

Procedure.l NewMediaType(*c.VCamera, *out.Integer)
  Protected *mt = CoTaskMemAlloc_(SizeOf(VMediaType)), hr.l
  *out\i = 0
  If *mt = 0
    ProcedureReturn #E_OUTOFMEMORY_
  EndIf
  hr = FillMediaType(*c, *mt)
  If hr < 0
    CoTaskMemFree_(*mt)
  Else
    *out\i = *mt
  EndIf
  ProcedureReturn hr
EndProcedure

; Only our own size, in 24-bit color, whole picture, bottom line first. The frame time may differ.
Procedure.i GoodMediaType(*c.VCamera, *mt.VMediaType)
  Protected *v.VVideoInfo
  If *mt = 0 : ProcedureReturn #False : EndIf
  If SameID(@*mt\major, ?TYPE_Video) = 0 Or SameID(@*mt\subtype, ?TYPE_RGB24) = 0 Or SameID(@*mt\format, ?TYPE_VideoInfo) = 0
    ProcedureReturn #False
  EndIf
  *v = *mt\pbFormat
  If *v = 0 Or *mt\cbFormat < SizeOf(VVideoInfo)
    ProcedureReturn #False
  EndIf
  If *v\biWidth <> *c\width Or *v\biHeight <> *c\height Or *v\biBitCount <> 24 Or *v\biCompression <> 0
    ProcedureReturn #False
  EndIf
  If *v\srcR <> 0 Or *v\srcB <> 0
    If *v\srcL <> 0 Or *v\srcT <> 0 Or *v\srcR <> *c\width Or *v\srcB <> *c\height
      ProcedureReturn #False
    EndIf
  EndIf
  If *v\tgtR <> 0 Or *v\tgtB <> 0
    If *v\tgtL <> 0 Or *v\tgtT <> 0 Or *v\tgtR <> *c\width Or *v\tgtB <> *c\height
      ProcedureReturn #False
    EndIf
  EndIf
  ProcedureReturn #True
EndProcedure

; #True for a type with blanks (GUID_NULL) that ours fits
Procedure.i PartialMediaType(*mt.VMediaType)
  If SameID(@*mt\major, ?GUID_Null)
    ProcedureReturn #True
  EndIf
  If SameID(@*mt\major, ?TYPE_Video) = 0
    ProcedureReturn #False
  EndIf
  If SameID(@*mt\subtype, ?GUID_Null) = 0 And SameID(@*mt\subtype, ?TYPE_RGB24) = 0
    ProcedureReturn #False
  EndIf
  ProcedureReturn SameID(@*mt\format, ?GUID_Null)
EndProcedure

;- ---- Sending pictures to the app ------------------------------------------------------
; Turns the picture over (DirectShow wants the bottom line first) and keeps a copy
Procedure CopyPicture(*c.VCamera, *from, *dest)
  Protected line.i = *c\width * 3, y.i, *source
  *source = *from + line * (*c\height - 1)
  For y = 1 To *c\height
    CopyMemory(*source, *dest, line)
    *source - line
    *dest + line
  Next
EndProcedure

Procedure Darken(*picture, size.i)
  Protected *p.Ascii = *picture, *stop = *picture + size
  While *p < *stop
    *p\a = *p\a >> 2
    *p + 1
  Wend
EndProcedure

; Runs from Pause or Run until Stop. It never takes *c\lock, because Stop holds that while it waits for this.
Procedure.l StreamThread(*c.VCamera)
  Protected link.VLink, linked, seen.q, now.q, waited.q, isNew, gone, first = #True
  Protected sample.VMediaSample, *data, size.i = *c\width * *c\height * 3, hr.l
  Protected startTime.q, stopTime.q, *h.VHeader
  Protected dead, nextLook.q

  CoInitializeEx_(0, 0)
  timeBeginPeriod_(1)                      ; so that waiting 1 ms is really about 1 ms

  While WaitForSingleObject_(*c\stopEvent, 0) <> 0
    sample = 0
    hr = *c\alloc\GetBuffer(@sample, 0, 0, 0)
    If hr < 0 Or sample = 0
      If WaitForSingleObject_(*c\stopEvent, 1) = 0 : Break : EndIf
      Continue
    EndIf
    *data = 0
    If sample\GetPointer(@*data) < 0 Or *data = 0 Or sample\GetSize() < size
      sample\Release()
      Break
    EndIf

    ; -- find the sending program
    If linked = #False And GetTickCount64_() >= nextLook
      nextLook = GetTickCount64_() + 100
      If LinkOpen(@link)
        If link\width = *c\width And link\height = *c\height
          linked = #True
          seen   = -1                      ; take the current picture at once
        Else
          LinkClose(@link)
        EndIf
      EndIf
    EndIf

    ; -- wait for a new picture
    isNew = #False
    If linked
      waited = GetTickCount64_()
      gone = #False
      Repeat
        If LinkLock(@link)
          *h  = link\head
          now = GetTickCount64_()
          *h\receiverTick = now
          If *h\counter <> seen And *h\counter > 0
            CopyPicture(*c, *h + #HEADER, *data)
            seen  = *h\counter
            isNew = #True
          ElseIf *h\active = 0 Or now - *h\senderTick > #STALE_MS
            gone = #True
          EndIf
          LinkUnlock(@link)
        EndIf
        If isNew Or gone Or GetTickCount64_() - waited >= #RESEND_MS
          Break
        EndIf
      Until WaitForSingleObject_(*c\stopEvent, 1) = 0
      If gone
        LinkClose(@link)
        linked = #False
        Darken(*c\last, size)              ; a dark last picture shows that the program has gone
      EndIf
    Else
      WaitForSingleObject_(*c\stopEvent, 100)
    EndIf
    If isNew
      CopyMemory(*data, *c\last, size)
    Else
      CopyMemory(*c\last, *data, size)
    EndIf

    ; -- hand it over
    EnterCriticalSection_(@*c\timeLock)
    startTime = *c\sampleTime
    stopTime  = startTime + *c\interval * 10000
    *c\sampleTime = stopTime
    LeaveCriticalSection_(@*c\timeLock)
    sample\SetTime(@startTime, @stopTime)
    sample\SetSyncPoint(1)
    sample\SetActualDataLength(size)
    sample\SetDiscontinuity(first)
    first = #False
    hr = #S_FALSE_
    If WaitForSingleObject_(*c\stopEvent, 0) <> 0
      hr = *c\input\Receive(sample)
    EndIf
    sample\Release()
    If hr <> #S_OK_                        ; the app doesn't want any more
      Break
    EndIf
  Wend

  If linked
    LinkClose(@link)
  EndIf
  timeEndPeriod_(1)
  CoUninitialize_()
  ProcedureReturn 0
EndProcedure

; Call these with *c\lock held
Procedure.l StartStream(*c.VCamera)
  Protected hr.l, id.l
  If *c\peer = 0 Or *c\thread
    ProcedureReturn #S_OK_
  EndIf
  If *c\last = 0
    *c\last = GetMem(*c\width * *c\height * 3)
  EndIf
  If *c\stopEvent = 0
    *c\stopEvent = CreateEvent_(0, 1, 0, 0)
  EndIf
  If *c\last = 0 Or *c\stopEvent = 0
    ProcedureReturn #E_OUTOFMEMORY_
  EndIf
  hr = *c\alloc\Commit()
  If hr < 0
    ProcedureReturn hr
  EndIf
  ResetEvent_(*c\stopEvent)
  *c\sampleTime = 0
  *c\interval   = Int(1000.0 / *c\fps + 0.5)
  *c\thread = CreateThread_(0, 0, @StreamThread(), *c, 0, @id)
  If *c\thread = 0
    *c\alloc\Decommit()
    ProcedureReturn #E_FAIL_
  EndIf
  ProcedureReturn #S_OK_
EndProcedure

Procedure StopStream(*c.VCamera)
  If *c\thread
    SetEvent_(*c\stopEvent)
    *c\alloc\Decommit()                    ; frees the thread if it's waiting for a buffer
    WaitForSingleObject_(*c\thread, #INFINITE)
    CloseHandle_(*c\thread)
    *c\thread = 0
  EndIf
EndProcedure

Procedure DropConnection(*c.VCamera)
  If *c\alloc
    *c\alloc\Decommit()
    *c\alloc\Release()
    *c\alloc = 0
  EndIf
  If *c\input
    *c\input\Release()
    *c\input = 0
  EndIf
  If *c\peer
    *c\peer\Release()
    *c\peer = 0
  EndIf
EndProcedure

;- ---- IUnknown for the filter and its pin --------------------------------------------------
Procedure.l Cam_AddRef(*this.VSlot)
  Protected *c.VCamera = *this\obj
  ProcedureReturn Count(@*c\refs, 1)
EndProcedure

Procedure.l Cam_Release(*this.VSlot)
  Protected *c.VCamera = *this\obj, left.l
  left = Count(@*c\refs, -1)
  If left = 0
    StopStream(*c)
    DropConnection(*c)
    If *c\clock     : *c\clock\Release()          : EndIf
    If *c\stopEvent : CloseHandle_(*c\stopEvent)  : EndIf
    FreeMem(*c\last)
    DeleteCriticalSection_(@*c\lock)
    DeleteCriticalSection_(@*c\timeLock)
    FreeMem(*c)
    Count(@gObjects, -1)
  EndIf
  ProcedureReturn left
EndProcedure

Procedure.l Cam_QueryInterface(*this.VSlot, *iid, *out.Integer)
  Protected *c.VCamera = *this\obj, *found
  If *out = 0 : ProcedureReturn #E_POINTER_ : EndIf
  *out\i = 0
  If *iid = 0 : ProcedureReturn #E_POINTER_ : EndIf
  If *this\isPin
    If SameID(*iid, ?IID_Unknown) Or SameID(*iid, ?IID_Pin)
      *found = @*c\pinBase
    ElseIf SameID(*iid, ?IID_StreamConfig)
      *found = @*c\pinConfig
    ElseIf SameID(*iid, ?IID_KsPropertySet)
      *found = @*c\pinProps
    ElseIf SameID(*iid, ?IID_QualityControl)
      *found = @*c\pinQuality
    EndIf
  Else
    If SameID(*iid, ?IID_Unknown) Or SameID(*iid, ?IID_BaseFilter) Or SameID(*iid, ?IID_MediaFilter) Or SameID(*iid, ?IID_Persist)
      *found = @*c\filterBase
    ElseIf SameID(*iid, ?IID_StreamConfig)
      *found = @*c\filterConfig
    EndIf
  EndIf
  If *found = 0
    ProcedureReturn #E_NOINTERFACE_
  EndIf
  Count(@*c\refs, 1)
  *out\i = *found
  ProcedureReturn #S_OK_
EndProcedure

;- ---- Lists of pins and of formats ------------------------------------------------------------
Procedure.l Enum_AddRef(*this.VEnum)
  ProcedureReturn Count(@*this\refs, 1)
EndProcedure

Procedure.l Enum_Release(*this.VEnum)
  Protected left.l = Count(@*this\refs, -1)
  If left = 0
    Cam_Release(@*this\obj\filterBase)
    FreeMem(*this)
    Count(@gObjects, -1)
  EndIf
  ProcedureReturn left
EndProcedure

Procedure.l Enum_QueryInterface(*this.VEnum, *iid, *out.Integer)
  Protected ok
  If *out = 0 : ProcedureReturn #E_POINTER_ : EndIf
  *out\i = 0
  If *iid = 0 : ProcedureReturn #E_POINTER_ : EndIf
  If *this\types
    ok = SameID(*iid, ?IID_EnumMediaTypes)
  Else
    ok = SameID(*iid, ?IID_EnumPins)
  EndIf
  If ok = 0 And SameID(*iid, ?IID_Unknown) = 0
    ProcedureReturn #E_NOINTERFACE_
  EndIf
  Count(@*this\refs, 1)
  *out\i = *this
  ProcedureReturn #S_OK_
EndProcedure

Procedure.l Enum_Next(*this.VEnum, wanted.l, *items.Integer, *fetched.Long)
  Protected hr.l
  If *items = 0 : ProcedureReturn #E_POINTER_ : EndIf
  If *fetched
    *fetched\l = 0
  ElseIf wanted <> 1
    ProcedureReturn #E_INVALIDARG_
  EndIf
  If wanted = 0
    ProcedureReturn #S_OK_
  EndIf
  If *this\pos > 0                         ; there is only one of each
    ProcedureReturn #S_FALSE_
  EndIf
  If *this\types
    hr = NewMediaType(*this\obj, *items)
    If hr < 0 : ProcedureReturn hr : EndIf
  Else
    Count(@*this\obj\refs, 1)
    *items\i = @*this\obj\pinBase
  EndIf
  *this\pos = 1
  If *fetched : *fetched\l = 1 : EndIf
  If wanted = 1
    ProcedureReturn #S_OK_
  EndIf
  ProcedureReturn #S_FALSE_
EndProcedure

Procedure.l Enum_Skip(*this.VEnum, count.l)
  If count = 0 : ProcedureReturn #S_OK_ : EndIf
  If count = 1 And *this\pos = 0
    *this\pos = 1
    ProcedureReturn #S_OK_
  EndIf
  *this\pos = 1
  ProcedureReturn #S_FALSE_
EndProcedure

Procedure.l Enum_Reset(*this.VEnum)
  *this\pos = 0
  ProcedureReturn #S_OK_
EndProcedure

Declare.l Enum_Clone(*this.VEnum, *out.Integer)

DataSection
  VT_Enum:
  Data.i @Enum_QueryInterface(), @Enum_AddRef(), @Enum_Release()
  Data.i @Enum_Next(), @Enum_Skip(), @Enum_Reset(), @Enum_Clone()
EndDataSection

Procedure.l NewEnum(*c.VCamera, types.l, pos.l, *out.Integer)
  Protected *e.VEnum
  If *out = 0 : ProcedureReturn #E_POINTER_ : EndIf
  *out\i = 0
  *e = GetMem(SizeOf(VEnum))
  If *e = 0 : ProcedureReturn #E_OUTOFMEMORY_ : EndIf
  *e\vt    = ?VT_Enum
  *e\refs  = 1
  *e\obj   = *c
  *e\types = types
  *e\pos   = pos
  Count(@*c\refs, 1)
  Count(@gObjects, 1)
  *out\i = *e
  ProcedureReturn #S_OK_
EndProcedure

Procedure.l Enum_Clone(*this.VEnum, *out.Integer)
  ProcedureReturn NewEnum(*this\obj, *this\types, *this\pos, *out)
EndProcedure

;- ---- IBaseFilter --------------------------------------------------------------------------------
Procedure.l Filter_GetClassID(*this.VSlot, *clsid)
  If *clsid = 0 : ProcedureReturn #E_POINTER_ : EndIf
  CopyMemory(@gCameraID, *clsid, 16)
  ProcedureReturn #S_OK_
EndProcedure

Procedure.l Filter_Stop(*this.VSlot)
  Protected *c.VCamera = *this\obj
  EnterCriticalSection_(@*c\lock)
  StopStream(*c)
  *c\state = #STATE_STOPPED
  LeaveCriticalSection_(@*c\lock)
  ProcedureReturn #S_OK_
EndProcedure

Procedure.l Filter_Pause(*this.VSlot)
  Protected *c.VCamera = *this\obj, hr.l
  EnterCriticalSection_(@*c\lock)
  If *c\state = #STATE_STOPPED
    hr = StartStream(*c)
  EndIf
  If hr >= 0
    *c\state = #STATE_PAUSED
  EndIf
  LeaveCriticalSection_(@*c\lock)
  ProcedureReturn hr
EndProcedure

Procedure.l Filter_Run(*this.VSlot, start.q)
  Protected *c.VCamera = *this\obj, hr.l
  EnterCriticalSection_(@*c\lock)
  If *c\state = #STATE_STOPPED
    hr = StartStream(*c)
  EndIf
  If hr >= 0
    *c\state = #STATE_RUNNING
  EndIf
  LeaveCriticalSection_(@*c\lock)
  ProcedureReturn hr
EndProcedure

Procedure.l Filter_GetState(*this.VSlot, timeout.l, *state.Long)
  Protected *c.VCamera = *this\obj
  If *state = 0 : ProcedureReturn #E_POINTER_ : EndIf
  *state\l = *c\state
  ProcedureReturn #S_OK_
EndProcedure

Procedure.l Filter_SetSyncSource(*this.VSlot, *clock)
  Protected *c.VCamera = *this\obj, new.VUnknown = *clock, old.VUnknown
  If new : new\AddRef() : EndIf
  EnterCriticalSection_(@*c\lock)
  old = *c\clock
  *c\clock = new
  LeaveCriticalSection_(@*c\lock)
  If old : old\Release() : EndIf
  ProcedureReturn #S_OK_
EndProcedure

Procedure.l Filter_GetSyncSource(*this.VSlot, *out.Integer)
  Protected *c.VCamera = *this\obj
  If *out = 0 : ProcedureReturn #E_POINTER_ : EndIf
  EnterCriticalSection_(@*c\lock)
  If *c\clock : *c\clock\AddRef() : EndIf
  *out\i = *c\clock
  LeaveCriticalSection_(@*c\lock)
  ProcedureReturn #S_OK_
EndProcedure

Procedure.l Filter_EnumPins(*this.VSlot, *out.Integer)
  ProcedureReturn NewEnum(*this\obj, #False, 0, *out)
EndProcedure

Procedure.l Filter_FindPin(*this.VSlot, *id.Long, *out.Integer)
  Protected *c.VCamera = *this\obj
  If *out = 0 Or *id = 0 : ProcedureReturn #E_POINTER_ : EndIf
  *out\i = 0
  If PeekW(*id) = '1' And PeekW(*id + 2) = 0
    Count(@*c\refs, 1)
    *out\i = @*c\pinBase
    ProcedureReturn #S_OK_
  EndIf
  ProcedureReturn #VFW_NOTFOUND_
EndProcedure

Procedure.l Filter_QueryFilterInfo(*this.VSlot, *info.VFilterInfo)
  Protected *c.VCamera = *this\obj, graph.VUnknown
  If *info = 0 : ProcedureReturn #E_POINTER_ : EndIf
  EnterCriticalSection_(@*c\lock)
  CopyMemory(@*c\name, @*info\name, 256)
  graph = *c\graph
  If graph : graph\AddRef() : EndIf
  *info\graph = *c\graph
  LeaveCriticalSection_(@*c\lock)
  ProcedureReturn #S_OK_
EndProcedure

Procedure.l Filter_JoinFilterGraph(*this.VSlot, *graph, *name)
  Protected *c.VCamera = *this\obj
  EnterCriticalSection_(@*c\lock)
  *c\graph = *graph
  If *name
    CopyName(*name, @*c\name, 128)
  Else
    *c\name[0] = 0
  EndIf
  LeaveCriticalSection_(@*c\lock)
  ProcedureReturn #S_OK_
EndProcedure

Procedure.l Filter_QueryVendorInfo(*this.VSlot, *out)
  ProcedureReturn #E_NOTIMPL_
EndProcedure

;- ---- IPin ------------------------------------------------------------------------------------------
; Agrees on the memory for pictures with the pin we're connecting to
Procedure.l UseAllocator(*c.VCamera, alloc.VMemAllocator, *wanted.VAllocProps)
  Protected want.VAllocProps, got.VAllocProps, hr.l
  CopyMemory(*wanted, @want, SizeOf(VAllocProps))
  If want\count < 1 : want\count = 1 : EndIf
  If want\align < 1 : want\align = 1 : EndIf
  If want\prefix < 0 : want\prefix = 0 : EndIf
  want\size = *c\width * *c\height * 3
  hr = alloc\SetProperties(@want, @got)
  If hr < 0 : ProcedureReturn hr : EndIf
  If got\size < want\size Or got\count < 1
    ProcedureReturn #E_FAIL_
  EndIf
  ProcedureReturn *c\input\NotifyAllocator(alloc, 0)
EndProcedure

Procedure.l ChooseAllocator(*c.VCamera)
  Protected wanted.VAllocProps, alloc.VMemAllocator, hr.l
  *c\input\GetAllocatorRequirements(@wanted)
  hr = *c\input\GetAllocator(@alloc)
  If hr >= 0 And alloc
    hr = UseAllocator(*c, alloc, @wanted)
    If hr >= 0
      *c\alloc = alloc
      ProcedureReturn #S_OK_
    EndIf
    alloc\Release()
  EndIf
  alloc = 0
  hr = CoCreateInstance_(?CLSID_MemoryAllocator, 0, 1, ?IID_MemAllocator, @alloc)
  If hr >= 0 And alloc
    hr = UseAllocator(*c, alloc, @wanted)
    If hr >= 0
      *c\alloc = alloc
      ProcedureReturn #S_OK_
    EndIf
    alloc\Release()
  EndIf
  ProcedureReturn hr
EndProcedure

Procedure.l TryConnect(*c.VCamera, *pin, *mt.VMediaType)
  Protected other.VPin = *pin, hr.l, *v.VVideoInfo = *mt\pbFormat
  other\AddRef()
  *c\peer = other
  *c\connectedTime = *v\frameTime
  hr = other\QueryInterface(?IID_MemInputPin, @*c\input)
  If hr < 0 Or *c\input = 0
    *c\input = 0
    DropConnection(*c)
    ProcedureReturn #VFW_NOTRANSPORT_
  EndIf
  hr = other\ReceiveConnection(@*c\pinBase, *mt)
  If hr >= 0
    hr = ChooseAllocator(*c)
    If hr >= 0
      ProcedureReturn #S_OK_
    EndIf
    other\Disconnect()
  ElseIf hr = #E_FAIL_ Or hr = #E_INVALIDARG_ Or hr = #VFW_TYPE_NO_
    hr = #VFW_NO_TYPES_
  EndIf
  DropConnection(*c)
  ProcedureReturn hr
EndProcedure

Procedure.l Pin_Connect(*this.VSlot, *pin, *mt.VMediaType)
  Protected *c.VCamera = *this\obj, other.VPin = *pin, own.VMediaType, dir.l, hr.l
  If *pin = 0 : ProcedureReturn #E_POINTER_ : EndIf
  EnterCriticalSection_(@*c\lock)
  If *c\peer
    hr = #VFW_CONNECTED_
  ElseIf *c\state <> #STATE_STOPPED
    hr = #VFW_NOTSTOPPED_
  Else
    hr = other\QueryDirection(@dir)
    If hr >= 0
      If dir <> 0                          ; 0 is an input
        hr = #VFW_DIRECTION_
      ElseIf *mt And PartialMediaType(*mt) = 0
        If GoodMediaType(*c, *mt)
          hr = TryConnect(*c, *pin, *mt)
        Else
          hr = #VFW_TYPE_NO_
        EndIf
      Else
        hr = FillMediaType(*c, @own)
        If hr >= 0
          hr = TryConnect(*c, *pin, @own)
          FreeMediaType(@own)
        EndIf
      EndIf
    EndIf
  EndIf
  LeaveCriticalSection_(@*c\lock)
  ProcedureReturn hr
EndProcedure

Procedure.l Pin_ReceiveConnection(*this.VSlot, *pin, *mt)
  ProcedureReturn #E_UNEXPECTED_           ; only input pins receive
EndProcedure

Procedure.l Pin_Disconnect(*this.VSlot)
  Protected *c.VCamera = *this\obj, hr.l
  EnterCriticalSection_(@*c\lock)
  If *c\state <> #STATE_STOPPED
    hr = #VFW_NOTSTOPPED_
  ElseIf *c\peer
    DropConnection(*c)
  Else
    hr = #S_FALSE_
  EndIf
  LeaveCriticalSection_(@*c\lock)
  ProcedureReturn hr
EndProcedure

Procedure.l Pin_ConnectedTo(*this.VSlot, *out.Integer)
  Protected *c.VCamera = *this\obj, hr.l = #VFW_NOTCONNECTED_
  If *out = 0 : ProcedureReturn #E_POINTER_ : EndIf
  *out\i = 0
  EnterCriticalSection_(@*c\lock)
  If *c\peer
    *c\peer\AddRef()
    *out\i = *c\peer
    hr = #S_OK_
  EndIf
  LeaveCriticalSection_(@*c\lock)
  ProcedureReturn hr
EndProcedure

Procedure.l Pin_ConnectionMediaType(*this.VSlot, *mt.VMediaType)
  Protected *c.VCamera = *this\obj, hr.l, *v.VVideoInfo
  If *mt = 0 : ProcedureReturn #E_POINTER_ : EndIf
  EnterCriticalSection_(@*c\lock)
  If *c\peer
    hr = FillMediaType(*c, *mt)
    If hr >= 0
      *v = *mt\pbFormat
      *v\frameTime = *c\connectedTime
    EndIf
  Else
    FillMemory(*mt, SizeOf(VMediaType), 0)
    hr = #VFW_NOTCONNECTED_
  EndIf
  LeaveCriticalSection_(@*c\lock)
  ProcedureReturn hr
EndProcedure

Procedure.l Pin_QueryPinInfo(*this.VSlot, *info.VPinInfo)
  Protected *c.VCamera = *this\obj
  If *info = 0 : ProcedureReturn #E_POINTER_ : EndIf
  Count(@*c\refs, 1)
  *info\filter    = @*c\filterBase
  *info\direction = 1
  CopyName(?N_Pin, @*info\name, 128)
  ProcedureReturn #S_OK_
EndProcedure

Procedure.l Pin_QueryDirection(*this.VSlot, *dir.Long)
  If *dir = 0 : ProcedureReturn #E_POINTER_ : EndIf
  *dir\l = 1                               ; output
  ProcedureReturn #S_OK_
EndProcedure

Procedure.l Pin_QueryId(*this.VSlot, *out.Integer)
  If *out = 0 : ProcedureReturn #E_POINTER_ : EndIf
  *out\i = CoTaskMemAlloc_(16)
  If *out\i = 0 : ProcedureReturn #E_OUTOFMEMORY_ : EndIf
  CopyName(?N_PinId, *out\i, 8)
  ProcedureReturn #S_OK_
EndProcedure

Procedure.l Pin_QueryAccept(*this.VSlot, *mt)
  If *mt = 0 : ProcedureReturn #E_POINTER_ : EndIf
  If GoodMediaType(*this\obj, *mt)
    ProcedureReturn #S_OK_
  EndIf
  ProcedureReturn #S_FALSE_
EndProcedure

Procedure.l Pin_EnumMediaTypes(*this.VSlot, *out.Integer)
  ProcedureReturn NewEnum(*this\obj, #True, 0, *out)
EndProcedure

Procedure.l Pin_QueryInternalConnections(*this.VSlot, *pins, *count)
  ProcedureReturn #E_NOTIMPL_
EndProcedure

Procedure.l Pin_NotForOutput(*this.VSlot)  ; EndOfStream, BeginFlush, EndFlush
  ProcedureReturn #E_UNEXPECTED_
EndProcedure

Procedure.l Pin_NewSegment(*this.VSlot, start.q, stop.q, rate.d)
  ProcedureReturn #S_OK_
EndProcedure

;- ---- IAMStreamConfig -----------------------------------------------------------------------------------
Procedure.l Config_SetFormat(*this.VSlot, *mt)
  If *mt = 0 : ProcedureReturn #E_POINTER_ : EndIf
  If GoodMediaType(*this\obj, *mt)
    ProcedureReturn #S_OK_
  EndIf
  ProcedureReturn #VFW_TYPE_NO_
EndProcedure

Procedure.l Config_GetFormat(*this.VSlot, *out)
  If *out = 0 : ProcedureReturn #E_POINTER_ : EndIf
  ProcedureReturn NewMediaType(*this\obj, *out)
EndProcedure

Procedure.l Config_GetNumberOfCapabilities(*this.VSlot, *count.Long, *size.Long)
  If *count = 0 Or *size = 0 : ProcedureReturn #E_POINTER_ : EndIf
  *count\l = 1
  *size\l  = SizeOf(VStreamCaps)
  ProcedureReturn #S_OK_
EndProcedure

Procedure.l Config_GetStreamCaps(*this.VSlot, index.l, *out.Integer, *caps.VStreamCaps)
  Protected *c.VCamera = *this\obj, hr.l, *mt.VMediaType, *v.VVideoInfo
  If *out = 0 Or *caps = 0 : ProcedureReturn #E_POINTER_ : EndIf
  *out\i = 0
  If index < 0 : ProcedureReturn #E_INVALIDARG_ : EndIf
  If index > 0 : ProcedureReturn #S_FALSE_ : EndIf
  hr = NewMediaType(*c, *out)
  If hr < 0 : ProcedureReturn hr : EndIf
  *mt = *out\i
  *v  = *mt\pbFormat
  FillMemory(*caps, SizeOf(VStreamCaps), 0)
  CopyMemory(?TYPE_VideoInfo, @*caps\guid, 16)
  *caps\inW      = *c\width : *caps\inH      = *c\height
  *caps\minCropW = *c\width : *caps\minCropH = *c\height
  *caps\maxCropW = *c\width : *caps\maxCropH = *c\height
  *caps\minOutW  = *c\width : *caps\minOutH  = *c\height
  *caps\maxOutW  = *c\width : *caps\maxOutH  = *c\height
  *caps\cropGranX = 1 : *caps\cropGranY = 1 : *caps\cropAlignX = 1 : *caps\cropAlignY = 1
  *caps\outGranX  = 1 : *caps\outGranY  = 1
  *caps\minTime = *v\frameTime : *caps\maxTime = *v\frameTime
  *caps\minRate = *v\bitRate   : *caps\maxRate = *v\bitRate
  ProcedureReturn #S_OK_
EndProcedure

;- ---- IKsPropertySet: says this is a capture pin ------------------------------------------------------------
Procedure.l Props_Set(*this.VSlot, *set, id.l, *instance, cbInstance.l, *data, cbData.l)
  ProcedureReturn #E_NOTIMPL_
EndProcedure

Procedure.l Props_Get(*this.VSlot, *set, id.l, *instance, cbInstance.l, *data, cbData.l, *returned.Long)
  If *set = 0 : ProcedureReturn #E_POINTER_ : EndIf
  If SameID(*set, ?PROPS_Pin) = 0 : ProcedureReturn #PROP_SET_ : EndIf
  If id <> 0 : ProcedureReturn #PROP_ID_ : EndIf
  If *data = 0 And *returned = 0 : ProcedureReturn #E_POINTER_ : EndIf
  If *returned : *returned\l = 16 : EndIf
  If *data
    If cbData < 16 : ProcedureReturn #E_UNEXPECTED_ : EndIf
    CopyMemory(?CATEGORY_Capture, *data, 16)
  EndIf
  ProcedureReturn #S_OK_
EndProcedure

Procedure.l Props_QuerySupported(*this.VSlot, *set, id.l, *support.Long)
  If *set = 0 : ProcedureReturn #E_POINTER_ : EndIf
  If SameID(*set, ?PROPS_Pin) = 0 : ProcedureReturn #PROP_SET_ : EndIf
  If id <> 0 : ProcedureReturn #PROP_ID_ : EndIf
  If *support : *support\l = 1 : EndIf     ; can be read
  ProcedureReturn #S_OK_
EndProcedure

;- ---- IQualityControl: the app says it's early or late ---------------------------------------------------------
Procedure.l AdjustTime(*c.VCamera, proportion.l, late.q)
  Protected ms.q
  If proportion < 1 : proportion = 1 : EndIf
  EnterCriticalSection_(@*c\timeLock)
  ms = *c\interval
  ms = ms * 1000 / proportion
  If ms < 1 : ms = 1 : ElseIf ms > 1000 : ms = 1000 : EndIf
  *c\interval = ms
  If late > 0 : *c\sampleTime + late : EndIf
  LeaveCriticalSection_(@*c\timeLock)
  ProcedureReturn #S_OK_
EndProcedure

CompilerIf #PB_Compiler_Processor = #PB_Processor_x86
  Procedure.l Quality_Notify(*this.VSlot, *sender, type.l, proportion.l, late.q, stamp.q)
    ProcedureReturn AdjustTime(*this\obj, proportion, late)
  EndProcedure
CompilerElse                               ; x64 passes the 24-byte message by address
  Procedure.l Quality_Notify(*this.VSlot, *sender, *q.VQuality)
    ProcedureReturn AdjustTime(*this\obj, *q\proportion, *q\late)
  EndProcedure
CompilerEndIf

Procedure.l Quality_SetSink(*this.VSlot, *sink)
  ProcedureReturn #S_OK_
EndProcedure

;- ---- Method tables. The order is Windows', and must not change. ------------------------------------------------
DataSection
  VT_Filter:
  Data.i @Cam_QueryInterface(), @Cam_AddRef(), @Cam_Release()
  Data.i @Filter_GetClassID()
  Data.i @Filter_Stop(), @Filter_Pause(), @Filter_Run(), @Filter_GetState(), @Filter_SetSyncSource(), @Filter_GetSyncSource()
  Data.i @Filter_EnumPins(), @Filter_FindPin(), @Filter_QueryFilterInfo(), @Filter_JoinFilterGraph(), @Filter_QueryVendorInfo()
  VT_Pin:
  Data.i @Cam_QueryInterface(), @Cam_AddRef(), @Cam_Release()
  Data.i @Pin_Connect(), @Pin_ReceiveConnection(), @Pin_Disconnect(), @Pin_ConnectedTo(), @Pin_ConnectionMediaType()
  Data.i @Pin_QueryPinInfo(), @Pin_QueryDirection(), @Pin_QueryId(), @Pin_QueryAccept(), @Pin_EnumMediaTypes()
  Data.i @Pin_QueryInternalConnections(), @Pin_NotForOutput(), @Pin_NotForOutput(), @Pin_NotForOutput(), @Pin_NewSegment()
  VT_Config:
  Data.i @Cam_QueryInterface(), @Cam_AddRef(), @Cam_Release()
  Data.i @Config_SetFormat(), @Config_GetFormat(), @Config_GetNumberOfCapabilities(), @Config_GetStreamCaps()
  VT_Props:
  Data.i @Cam_QueryInterface(), @Cam_AddRef(), @Cam_Release()
  Data.i @Props_Set(), @Props_Get(), @Props_QuerySupported()
  VT_Quality:
  Data.i @Cam_QueryInterface(), @Cam_AddRef(), @Cam_Release()
  Data.i @Quality_Notify(), @Quality_SetSink()
EndDataSection

Procedure SetSlot(*slot.VSlot, *vt, *c, isPin)
  *slot\vt    = *vt
  *slot\obj   = *c
  *slot\isPin = isPin
EndProcedure

Procedure.i NewCamera()
  Protected *c.VCamera = GetMem(SizeOf(VCamera)), link.VLink
  If *c = 0 : ProcedureReturn 0 : EndIf
  SetSlot(@*c\filterBase,   ?VT_Filter,  *c, #False)
  SetSlot(@*c\filterConfig, ?VT_Config,  *c, #False)
  SetSlot(@*c\pinBase,      ?VT_Pin,     *c, #True)
  SetSlot(@*c\pinConfig,    ?VT_Config,  *c, #True)
  SetSlot(@*c\pinProps,     ?VT_Props,   *c, #True)
  SetSlot(@*c\pinQuality,   ?VT_Quality, *c, #True)
  *c\refs   = 1
  *c\width  = #CAMERA_WIDTH
  *c\height = #CAMERA_HEIGHT
  *c\fps    = #CAMERA_FPS
  If LinkOpen(@link)
    *c\width  = link\width
    *c\height = link\height
    If link\fps >= 1.0 And link\fps <= 240.0
      *c\fps = link\fps
    EndIf
    LinkClose(@link)
  EndIf
  InitializeCriticalSection_(@*c\lock)
  InitializeCriticalSection_(@*c\timeLock)
  Count(@gObjects, 1)
  ProcedureReturn *c
EndProcedure

;- ---- IClassFactory: makes cameras. One fixed object, never freed. ------------------------------------------------
Procedure.l Factory_QueryInterface(*this, *iid, *out.Integer)
  If *out = 0 : ProcedureReturn #E_POINTER_ : EndIf
  *out\i = 0
  If *iid = 0 : ProcedureReturn #E_POINTER_ : EndIf
  If SameID(*iid, ?IID_Unknown) Or SameID(*iid, ?IID_Factory)
    Count(@gServerLocks, 1)
    *out\i = *this
    ProcedureReturn #S_OK_
  EndIf
  ProcedureReturn #E_NOINTERFACE_
EndProcedure

Procedure.l Factory_AddRef(*this)
  ProcedureReturn Count(@gServerLocks, 1)
EndProcedure

Procedure.l Factory_Release(*this)
  ProcedureReturn Count(@gServerLocks, -1)
EndProcedure

Procedure.l Factory_CreateInstance(*this, *outer, *iid, *out.Integer)
  Protected *c.VCamera, hr.l
  If *out = 0 : ProcedureReturn #E_POINTER_ : EndIf
  *out\i = 0
  If *outer : ProcedureReturn #CLASS_NOAGG_ : EndIf
  *c = NewCamera()
  If *c = 0 : ProcedureReturn #E_OUTOFMEMORY_ : EndIf
  hr = Cam_QueryInterface(@*c\filterBase, *iid, *out)
  Cam_Release(@*c\filterBase)              ; frees it when the interface wasn't there
  ProcedureReturn hr
EndProcedure

Procedure.l Factory_LockServer(*this, lock.l)
  If lock
    Count(@gServerLocks, 1)
  Else
    Count(@gServerLocks, -1)
  EndIf
  ProcedureReturn #S_OK_
EndProcedure

DataSection
  VT_Factory:
  Data.i @Factory_QueryInterface(), @Factory_AddRef(), @Factory_Release()
  Data.i @Factory_CreateInstance(), @Factory_LockServer()
EndDataSection

;- ---- What Windows calls in the DLL ---------------------------------------------------------------------------------
ProcedureDLL AttachProcess(instance.i)
  gInstance = instance
  InitializeCriticalSection_(@gLock)
  gFactorySlot\vt = ?VT_Factory
  gGoodID = ParseID(?N_CameraID, @gCameraID)
EndProcedure

ProcedureDLL.l DllGetClassObject(*clsid, *iid, *out.Integer)
  If *out = 0 : ProcedureReturn #E_POINTER_ : EndIf
  *out\i = 0
  If *clsid = 0 Or *iid = 0 : ProcedureReturn #E_POINTER_ : EndIf
  If gGoodID = 0 Or SameID(*clsid, @gCameraID) = 0
    ProcedureReturn #CLASS_NOCLASS_
  EndIf
  ProcedureReturn Factory_QueryInterface(@gFactorySlot, *iid, *out)
EndProcedure

ProcedureDLL.l DllCanUnloadNow()
  If Count(@gObjects, 0) = 0 And Count(@gServerLocks, 0) = 0
    ProcedureReturn #S_OK_
  EndIf
  ProcedureReturn #S_FALSE_
EndProcedure

Procedure.l SetKey(*key, *name, *value)
  Protected handle.i, err.l
  err = RegCreateKeyEx_(#HKEY_CLASSES_ROOT, *key, 0, 0, 0, #KEY_WRITE, 0, @handle, 0)
  If err = 0
    err = RegSetValueEx_(handle, *name, 0, #REG_SZ, *value, (lstrlen_(*value) + 1) * 2)
    RegCloseKey_(handle)
  EndIf
  ProcedureReturn err
EndProcedure

Procedure.l ChangeCameraList(add)
  Protected mapper.VFilterMapper2, hr.l, started.l
  Protected types.VRegPinTypes, pin.VRegPins, info.VRegFilter2
  started = CoInitialize_(0)
  hr = CoCreateInstance_(?CLSID_FilterMapper2, 0, 1, ?IID_FilterMapper2, @mapper)
  If hr >= 0 And mapper
    mapper\UnregisterFilter(?CLSID_VideoInputs, ?N_Camera, @gCameraID)
    If add
      types\major  = ?TYPE_Video
      types\minor  = ?GUID_Null
      pin\name     = ?N_Pin
      pin\output   = 1
      pin\toFilter = ?GUID_Null
      pin\types    = 1
      pin\type     = @types
      info\version = 1
      info\merit   = $200000               ; MERIT_DO_NOT_USE: only when someone picks it
      info\pins    = 1
      info\pin     = @pin
      hr = mapper\RegisterFilter(@gCameraID, ?N_Camera, 0, ?CLSID_VideoInputs, ?N_Camera, @info)
    EndIf
    mapper\Release()
  EndIf
  If started >= 0
    CoUninitialize_()
  EndIf
  ProcedureReturn hr
EndProcedure

ProcedureDLL.l DllUnregisterServer()
  If gGoodID = 0 : ProcedureReturn #E_FAIL_ : EndIf
  ChangeCameraList(#False)
  RegDeleteKey_(#HKEY_CLASSES_ROOT, ?N_InprocKey)
  RegDeleteKey_(#HKEY_CLASSES_ROOT, ?N_ClsidKey)
  ProcedureReturn #S_OK_
EndProcedure

ProcedureDLL.l DllRegisterServer()
  Protected *path = GetMem(2048), err.l, hr.l
  If gGoodID = 0 : FreeMem(*path) : ProcedureReturn #E_FAIL_ : EndIf
  If *path = 0 : ProcedureReturn #E_OUTOFMEMORY_ : EndIf
  GetModuleFileName_(gInstance, *path, 1000)
  err = SetKey(?N_ClsidKey, 0, ?N_Camera)
  If err = 0 : err = SetKey(?N_InprocKey, 0, *path) : EndIf
  If err = 0 : err = SetKey(?N_InprocKey, ?N_Threading, ?N_Both) : EndIf
  FreeMem(*path)
  If err
    ProcedureReturn $80070000 | (err & $FFFF)
  EndIf
  hr = ChangeCameraList(#True)
  If hr < 0
    DllUnregisterServer()
  EndIf
  ProcedureReturn hr
EndProcedure

;- ---- For the program that sends pictures. Same functions as softcam.dll. ---------------------------------------------
; Pictures are BGR, 24 bits, top line first
ProcedureCDLL.i scCreateCamera(width.l, height.l, fps.f)
  Protected *s.VSender, *h.VHeader, tries, size.i
  If GoodSize(width, height) = 0 Or fps < 0.0 Or *gSender
    ProcedureReturn 0
  EndIf
  *s = GetMem(SizeOf(VSender))
  If *s = 0 : ProcedureReturn 0 : EndIf
  size = #HEADER + width * height * 3
  *s\link\mutex = CreateMutex_(0, 0, ?N_Mutex)
  For tries = 1 To 30                      ; an app may hold a dead program's memory for a moment
    *s\link\map = CreateFileMapping_(#INVALID_HANDLE_VALUE, 0, #PAGE_READWRITE, 0, size, ?N_Memory)
    If *s\link\map And GetLastError_() <> 183   ; 183: another program is already sending
      Break
    EndIf
    If *s\link\map
      CloseHandle_(*s\link\map)
      *s\link\map = 0
    EndIf
    Sleep_(100)
  Next
  If *s\link\map
    *s\link\head = MapViewOfFile_(*s\link\map, #FILE_MAP_WRITE, 0, 0, 0)
  EndIf
  If *s\link\head = 0 Or *s\link\mutex = 0
    LinkClose(@*s\link)
    FreeMem(*s)
    ProcedureReturn 0
  EndIf
  *s\link\width  = width
  *s\link\height = height
  *s\link\fps    = fps
  *h = *s\link\head
  If LinkLock(@*s\link)
    *h\imageOffset = #HEADER
    *h\width       = width
    *h\height      = height
    *h\fps         = fps
    *h\senderTick  = GetTickCount64_()
    *h\active      = 1
    *h\magic       = #MAGIC
    LinkUnlock(@*s\link)
  EndIf
  *gSender = *s
  ProcedureReturn *s
EndProcedure

ProcedureCDLL scDeleteCamera(*camera.VSender)
  Protected *h.VHeader
  If *camera = 0 Or *camera <> *gSender
    ProcedureReturn
  EndIf
  *gSender = 0
  *h = *camera\link\head
  *h\active = 0
  LinkClose(@*camera\link)
  FreeMem(*camera)
EndProcedure

ProcedureCDLL scSendFrame(*camera.VSender, *picture)
  Protected *h.VHeader
  If *camera = 0 Or *camera <> *gSender Or *picture = 0
    ProcedureReturn
  EndIf
  *h = *camera\link\head
  If LinkLock(@*camera\link)
    CopyMemory(*picture, *h + #HEADER, *camera\link\width * *camera\link\height * 3)
    *h\counter + 1
    *h\senderTick = GetTickCount64_()
    LinkUnlock(@*camera\link)
  EndIf
EndProcedure

ProcedureCDLL.i scIsConnected(*camera.VSender)
  Protected *h.VHeader, tick.q
  If *camera = 0 Or *camera <> *gSender
    ProcedureReturn 0
  EndIf
  *h = *camera\link\head
  tick = *h\receiverTick
  ProcedureReturn Bool(tick > 0 And GetTickCount64_() - tick < #STALE_MS)
EndProcedure

ProcedureCDLL.i scWaitForConnection(*camera.VSender, timeout.f)
  Protected started.q = GetTickCount64_()
  If *camera = 0 Or *camera <> *gSender
    ProcedureReturn 0
  EndIf
  While scIsConnected(*camera) = 0
    If timeout > 0.0 And GetTickCount64_() - started >= timeout * 1000.0
      ProcedureReturn 0
    EndIf
    Sleep_(5)
  Wend
  ProcedureReturn 1
EndProcedure
