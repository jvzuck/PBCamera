// Tests a virtual camera DLL without registering it. Uses Windows' own DirectShow parts, not PureBasic.
//   camtest <dll> <clsid>        run all tests (about 40 seconds)
//   camtest send <dll> <w> <h> <fps> <ms>    used by the tests: a separate sending program
#include <windows.h>
#include <dshow.h>
#include <psapi.h>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include <vector>
#include <algorithm>
#include <atomic>
#include <initguid.h>
DEFINE_GUID(cSampleGrabber,0xC1F400A0,0x3F08,0x11D3,0x9F,0x0B,0x00,0x60,0x08,0x03,0x9E,0x37);
DEFINE_GUID(cNullRenderer,0xC1F400A4,0x3F08,0x11D3,0x9F,0x0B,0x00,0x60,0x08,0x03,0x9E,0x37);
DEFINE_GUID(iSampleGrabber,0x6B652FFF,0x11FE,0x4FCE,0x92,0xAD,0x02,0x66,0xB5,0xD7,0xC7,0x8F);
DEFINE_GUID(iSampleGrabberCB,0x0579154A,0x2B53,0x4994,0xB0,0xD0,0xE7,0x73,0x14,0x8E,0xFF,0x85);
DEFINE_GUID(pPin,0x9B00F101,0x1567,0x11D1,0xB3,0xF1,0x00,0xAA,0x00,0x37,0x61,0xC5);
struct IGrabCB : IUnknown { virtual HRESULT WINAPI SampleCB(double,IMediaSample*)=0; virtual HRESULT WINAPI BufferCB(double,BYTE*,LONG)=0; };
struct IGrab : IUnknown { virtual HRESULT WINAPI SetOneShot(BOOL)=0; virtual HRESULT WINAPI SetMediaType(const AM_MEDIA_TYPE*)=0;
 virtual HRESULT WINAPI GetConnectedMediaType(AM_MEDIA_TYPE*)=0; virtual HRESULT WINAPI SetBufferSamples(BOOL)=0;
 virtual HRESULT WINAPI GetCurrentBuffer(LONG*,LONG*)=0; virtual HRESULT WINAPI GetCurrentSample(IMediaSample**)=0; virtual HRESULT WINAPI SetCallback(IGrabCB*,LONG)=0; };

static int passed,failed; static std::wstring dllPath; static GUID clsid;
#define CHECK(ok,...) do{ bool r_=(ok); (r_?passed:failed)++; printf("%s  ",r_?"ok  ":"FAIL"); printf(__VA_ARGS__); printf("\n"); fflush(stdout);}while(0)
static LONGLONG qpc(){LARGE_INTEGER x;QueryPerformanceCounter(&x);return x.QuadPart;}
static double ms(LONGLONG d){static LARGE_INTEGER f; if(!f.QuadPart)QueryPerformanceFrequency(&f);return 1000.0*d/f.QuadPart;}
static LONG WINAPI crash(EXCEPTION_POINTERS*e){HMODULE m=0;char n[260]="?";GetModuleHandleExA(6,(LPCSTR)e->ExceptionRecord->ExceptionAddress,&m);GetModuleFileNameA(m,n,260);
 printf("CRASH %08lx in %s +%llx\n",e->ExceptionRecord->ExceptionCode,n,(unsigned long long)((char*)e->ExceptionRecord->ExceptionAddress-(char*)m));fflush(stdout);TerminateProcess(GetCurrentProcess(),99);return 0;}

// ---- sending program
typedef void*(__cdecl*Create)(int,int,float); typedef void(__cdecl*Del)(void*); typedef void(__cdecl*Send)(void*,const void*); typedef bool(__cdecl*Conn)(void*);
static int sender(int c,wchar_t**v){ // send dll w h fps ms
  HMODULE m=LoadLibraryW(v[2]); if(!m)return 2; int w=_wtoi(v[3]),h=_wtoi(v[4]); float fps=(float)_wtof(v[5]); int dur=_wtoi(v[6]);
  auto cr=(Create)GetProcAddress(m,"scCreateCamera");auto de=(Del)GetProcAddress(m,"scDeleteCamera");auto se=(Send)GetProcAddress(m,"scSendFrame");auto co=(Conn)GetProcAddress(m,"scIsConnected");
  void*cam=cr(w,h,fps); if(!cam)return 3; std::vector<BYTE>p(w*h*3); timeBeginPeriod(1);
  LONGLONG t0=qpc(),n=0; int seen=0; double cost=0;
  while(ms(qpc()-t0)<dur){ n++; memset(p.data(),(int)(n%200),p.size());
    for(int x=0;x<w;x++){BYTE*a=&p[x*3],*b=&p[(size_t)(h-1)*w*3+x*3];a[0]=10;a[1]=20;a[2]=30;b[0]=200;b[1]=100;b[2]=50;}
    LONGLONG q=qpc(); memcpy(&p[w*3],&n,8);memcpy(&p[w*3+8],&q,8); se(cam,p.data()); cost=std::max(cost,ms(qpc()-q)); if(co(cam))seen=1;
    double next=n*1000.0/fps-ms(qpc()-t0); if(next>0)Sleep((DWORD)next); }
  de(cam); return seen?10:11; }
static HANDLE startSender(int w,int h,double fps,int dur){ wchar_t me[MAX_PATH],cmd[2000]; GetModuleFileNameW(0,me,MAX_PATH);
  swprintf(cmd,2000,L"\"%ls\" send \"%ls\" %d %d %f %d",me,dllPath.c_str(),w,h,fps,dur); STARTUPINFOW si={sizeof si};PROCESS_INFORMATION pi={};
  if(!CreateProcessW(0,cmd,0,0,0,CREATE_NO_WINDOW,0,0,&si,&pi))return 0; CloseHandle(pi.hThread);return pi.hProcess;}
static int finish(HANDLE p,DWORD t=15000){DWORD c=~0u;WaitForSingleObject(p,t);GetExitCodeProcess(p,&c);CloseHandle(p);return (int)c;}

// ---- receiving
struct Grab:IGrabCB{ int w,h; std::atomic<int> n{0},bad{0},torn{0},repeats{0},dark{0},live{0}; LONGLONG last=0,lastAt=0; std::vector<double>lat,gap; double lastTime=-1; int backwards=0; int lost=0; int bpp=24;
  Grab(int a,int b):w(a),h(b){}
  HRESULT WINAPI QueryInterface(REFIID i,void**o)override{if(i==IID_IUnknown||i==iSampleGrabberCB){*o=this;return S_OK;}*o=0;return E_NOINTERFACE;} ULONG WINAPI AddRef()override{return 2;} ULONG WINAPI Release()override{return 1;}
  HRESULT WINAPI SampleCB(double,IMediaSample*)override{return S_OK;}
  HRESULT WINAPI BufferCB(double t,BYTE*p,LONG len)override{ LONGLONG now=qpc(); n++; if(t<=lastTime)backwards++; lastTime=t;
    if(bpp!=24){return S_OK;} size_t L=(size_t)w*3; if(len!=(LONG)(L*h)){bad++;return S_OK;}
    BYTE*top=p+L*(h-1),*bot=p,*row=p+L*(h-2);
    if(top[0]==10&&top[1]==20&&top[2]==30&&bot[0]==200&&bot[1]==100&&bot[2]==50&&top[L-1]==30&&bot[L-1]==50){ live++;
      LONGLONG k,q;memcpy(&k,row,8);memcpy(&q,row+8,8); BYTE want=(BYTE)(k%200);
      for(size_t i=L;i<L*(h-2);i+=997)if(p[i]!=want){torn++;break;}
      if(k==last)repeats++;else{ lat.push_back(ms(now-q)); if(last){gap.push_back(ms(now-lastAt)); if(k>last+1)lost+=(int)(k-last-1);} last=k;lastAt=now;}
    } else if((top[0]==2&&top[1]==5&&top[2]==7&&bot[0]==50)||(top[0]==0&&bot[0]==0)) dark++; else bad++;
    return S_OK; } };
typedef HRESULT(WINAPI*GCO)(REFCLSID,REFIID,void**); typedef HRESULT(WINAPI*CUN)();
static HMODULE dll; static GCO gco; static CUN cun;
static bool load(){dll=LoadLibraryW(dllPath.c_str());if(!dll)return false;gco=(GCO)GetProcAddress(dll,"DllGetClassObject");cun=(CUN)GetProcAddress(dll,"DllCanUnloadNow");return gco&&cun;}
static IBaseFilter*make(){IClassFactory*f=0;IBaseFilter*b=0;if(FAILED(gco(clsid,IID_IClassFactory,(void**)&f)))return 0;f->CreateInstance(0,IID_IBaseFilter,(void**)&b);f->Release();return b;}
static IPin*pin(IBaseFilter*f,int out){IEnumPins*e=0;IPin*p=0;if(FAILED(f->EnumPins(&e)))return 0;while(e->Next(1,&p,0)==S_OK){PIN_DIRECTION d;p->QueryDirection(&d);if((int)d==out)break;p->Release();p=0;}e->Release();return p;}
struct Graph{ IGraphBuilder*g=0;IBaseFilter*cam=0,*gr=0,*nul=0;IMediaControl*mc=0;IGrab*ig=0;HRESULT hr=E_FAIL;
  bool build(Grab*cb,bool clock=false,bool convert=false){ if(!(cam=make()))return false; if(FAILED(hr=CoCreateInstance(CLSID_FilterGraph,0,CLSCTX_INPROC_SERVER,IID_IGraphBuilder,(void**)&g)))return false;
    if(FAILED(hr=CoCreateInstance(cSampleGrabber,0,CLSCTX_INPROC_SERVER,IID_IBaseFilter,(void**)&gr)))return false; if(FAILED(hr=CoCreateInstance(cNullRenderer,0,CLSCTX_INPROC_SERVER,IID_IBaseFilter,(void**)&nul)))return false;
    g->AddFilter(cam,L"Camera");g->AddFilter(gr,L"Grab");g->AddFilter(nul,L"Null"); gr->QueryInterface(iSampleGrabber,(void**)&ig);
    AM_MEDIA_TYPE mt={};mt.majortype=MEDIATYPE_Video;mt.subtype=convert?MEDIASUBTYPE_RGB32:MEDIASUBTYPE_RGB24;ig->SetMediaType(&mt);ig->SetBufferSamples(FALSE);ig->SetCallback(cb,1);
    IPin*a=pin(cam,1),*b=pin(gr,0),*c=pin(gr,1),*d=pin(nul,0); hr=convert?g->Connect(a,b):g->ConnectDirect(a,b,0); if(SUCCEEDED(hr))hr=g->ConnectDirect(c,d,0);
    for(IPin*x:{a,b,c,d})if(x)x->Release(); if(FAILED(hr))return false;
    if(!clock){IMediaFilter*mf;g->QueryInterface(IID_IMediaFilter,(void**)&mf);mf->SetSyncSource(0);mf->Release();}
    g->QueryInterface(IID_IMediaControl,(void**)&mc);return true;}
  double stop(){LONGLONG t=qpc();if(mc)mc->Stop();return ms(qpc()-t);}
  ULONG close(){stop();if(ig){ig->SetCallback(0,1);ig->Release();}if(mc)mc->Release();if(g)g->Release();if(gr)gr->Release();if(nul)nul->Release();ULONG r=99;if(cam)r=cam->Release();return r;} };
static bool waitFor(std::atomic<int>&x,int v,int t){LONGLONG s=qpc();while(x<v){if(ms(qpc()-s)>t)return false;Sleep(2);}return true;}
static void stats(const char*n,std::vector<double>v){if(v.empty())return;std::sort(v.begin(),v.end());double s=0;for(double x:v)s+=x;printf("      %s: average %.2f ms, 99%% under %.2f, worst %.2f\n",n,s/v.size(),v[v.size()*99/100],v.back());}

static DWORD WINAPI oldThread(void*p){ HANDLE*h=(HANDLE*)p; WaitForSingleObject(h[0],INFINITE); CoInitializeEx(0,COINIT_APARTMENTTHREADED); Grab g(1280,720);int ok=0;{Graph a;if(a.build(&g)){a.mc->Run();ok=waitFor(g.live,5,3000);}if(a.close()!=0)ok=0;}CoUninitialize();return ok;}

int wmain(int c,wchar_t**v){ SetUnhandledExceptionFilter(crash); SetErrorMode(SEM_FAILCRITICALERRORS|SEM_NOGPFAULTERRORBOX); if(c>1&&!wcscmp(v[1],L"send"))return sender(c,v); if(c<3)return 1;
  wchar_t full[MAX_PATH];GetFullPathNameW(v[1],MAX_PATH,full,0);dllPath=full;CLSIDFromString(v[2],&clsid); HANDLE go[1]={CreateEvent(0,1,0,0)};HANDLE old=CreateThread(0,0,oldThread,go,0,0);Sleep(50);
  CoInitializeEx(0,COINIT_MULTITHREADED); LONGLONG begin=qpc(); CHECK(load(),"DLL loads and has the functions Windows needs"); if(!gco)return 1;

  printf("\n-- With no sending program\n");
  { IUnknown*u=0;GUID x=clsid;x.Data1^=1;CHECK(gco(x,IID_IClassFactory,(void**)&u)==CLASS_E_CLASSNOTAVAILABLE&&!u,"refuses another camera's ID");
    IBaseFilter*f=make();CHECK(f!=0,"makes a camera"); if(!f)return 1; IUnknown*a=0,*b=0;IAMStreamConfig*sc=0;IPin*p=pin(f,1);CHECK(p!=0,"has an output pin");
    f->QueryInterface(IID_IUnknown,(void**)&a);IMediaFilter*mf=0;f->QueryInterface(IID_IMediaFilter,(void**)&mf);mf->QueryInterface(IID_IUnknown,(void**)&b);CHECK(a==b,"COM identity is right");a->Release();b->Release();mf->Release();
    void*no=(void*)1;CHECK(f->QueryInterface(IID_IGraphBuilder,&no)==E_NOINTERFACE&&!no,"says no to interfaces it lacks");
    CHECK(p->QueryInterface(IID_IAMStreamConfig,(void**)&sc)==S_OK,"pin has IAMStreamConfig"); int n=0,z=0;sc->GetNumberOfCapabilities(&n,&z);AM_MEDIA_TYPE*mt=0;VIDEO_STREAM_CONFIG_CAPS k;HRESULT hr=sc->GetStreamCaps(0,&mt,(BYTE*)&k);
    if(hr==S_OK&&mt){VIDEOINFOHEADER*vi=(VIDEOINFOHEADER*)mt->pbFormat;CHECK(n==1&&z==sizeof k&&vi->bmiHeader.biWidth==1280&&vi->bmiHeader.biHeight==720&&vi->AvgTimePerFrame==333333&&k.MaxOutputSize.cy==720&&k.MaxFrameInterval==333333,"offers 1280 x 720 at 30 without a sender");
      CHECK(sc->SetFormat(mt)==S_OK,"accepts its own format");CHECK(p->QueryAccept(mt)==S_OK,"QueryAccept agrees");vi->bmiHeader.biWidth=640;CHECK(FAILED(sc->SetFormat(mt))&&p->QueryAccept(mt)!=S_OK,"refuses another size");CoTaskMemFree(mt->pbFormat);CoTaskMemFree(mt);}
    else CHECK(false,"offers a format without a sender (%08lx)",hr);
    IKsPropertySet*ks=0;p->QueryInterface(IID_IKsPropertySet,(void**)&ks);GUID cat={};DWORD got=0;CHECK(ks&&ks->Get(pPin,0,0,0,&cat,sizeof cat,&got)==S_OK&&cat==PIN_CATEGORY_CAPTURE&&got==16,"says it's a capture pin");if(ks)ks->Release();
    LPWSTR id=0;p->QueryId(&id);IPin*q=0;CHECK(id&&f->FindPin(id,&q)==S_OK&&q==p,"FindPin finds the pin by its ID");if(q)q->Release();CoTaskMemFree(id);PIN_INFO pi;p->QueryPinInfo(&pi);CHECK(pi.pFilter==f,"pin knows its camera");pi.pFilter->Release();
    CHECK(sc->SetFormat(0)!=S_OK&&p->QueryPinInfo(0)==E_POINTER&&f->EnumPins(0)==E_POINTER,"survives empty pointers"); sc->Release();p->Release();CHECK(f->Release()==0,"camera is freed"); }
  { Grab g(1280,720);Graph a;bool ok=a.build(&g);CHECK(ok,"connects in a Windows DirectShow graph (%08lx)",a.hr);if(ok){a.mc->Run();CHECK(waitFor(g.n,5,3000),"delivers pictures while nothing is sent");double t=a.stop();CHECK(t<1000,"stops in %.0f ms",t);CHECK(g.bad==0,"they are black");}CHECK(a.close()==0,"graph is freed"); }

  printf("\n-- With a sending program, 1280 x 720, 30 a second\n");
  { HANDLE s=startSender(1280,720,30,60000);Sleep(500); Grab g(1280,720),g2(1280,720);Graph a,b;bool ok=a.build(&g);CHECK(ok,"connects (%08lx)",a.hr);
    if(ok){a.mc->Run();waitFor(g.live,1,3000);LONGLONG t=qpc();int n0=(int)g.lat.size();Sleep(8000);double fps=(g.lat.size()-n0)/ms(qpc()-t)*1000;CHECK(fps>29.5&&fps<30.5,"%.2f new pictures a second",fps);CHECK(!g.bad&&!g.torn,"colors and top and bottom right, none torn (%d bad, %d torn)",(int)g.bad,(int)g.torn);CHECK(g.lost==0,"%d lost, %d repeated",g.lost,(int)g.repeats);CHECK(g.backwards==0,"times always go forward");
      std::vector<double>L=g.lat;if(!L.empty())L.erase(L.begin());stats("delay from sender to app",L);stats("time between pictures",g.gap);
      bool ok2=b.build(&g2);if(ok2)b.mc->Run();CHECK(ok2&&waitFor(g2.live,30,3000)&&!g2.bad&&!g2.torn,"a second app can use it at the same time");CHECK(b.close()==0,"second app closes");int n=g.live;CHECK(waitFor(g.live,n+10,2000),"first app carries on"); 
      a.mc->Pause();Sleep(100);a.mc->Run();n=g.live;CHECK(waitFor(g.live,n+10,2000),"pause and run again");}
    CHECK(a.close()==0,"closes and is freed");
    {Grab x(1280,720);x.bpp=32;Graph d;bool o=d.build(&x,true,true);CHECK(o,"Windows' color converter accepts it (%08lx)",d.hr);if(o){d.mc->Run();CHECK(waitFor(x.n,30,4000),"works with a converter and a clock");}d.close();}
    SetEvent(go[0]);WaitForSingleObject(old,8000);DWORD r=0;GetExitCodeThread(old,&r);CHECK(r==1,"works on a thread older than the DLL");
    { DWORD h0=0,h1=0;PROCESS_MEMORY_COUNTERS_EX m0={},m1={};double worst=0;int bad=0;for(int i=0;i<110;i++){if(i==10){GetProcessHandleCount(GetCurrentProcess(),&h0);GetProcessMemoryInfo(GetCurrentProcess(),(PROCESS_MEMORY_COUNTERS*)&m0,sizeof m0);}Grab x(1280,720);Graph y;if(!y.build(&x))bad++;else{y.mc->Run();if(!waitFor(x.live,1,2000))bad++;worst=std::max(worst,y.stop());}if(y.close())bad++;}
      GetProcessHandleCount(GetCurrentProcess(),&h1);GetProcessMemoryInfo(GetCurrentProcess(),(PROCESS_MEMORY_COUNTERS*)&m1,sizeof m1);double grow=((double)m1.PrivateUsage-m0.PrivateUsage)/1048576;CHECK(!bad,"110 times start and stop (%d went wrong), slowest stop %.0f ms",bad,worst);CHECK((int)(h1-h0)<10&&grow<8,"nothing left behind: %+d handles, %+.1f MB",(int)(h1-h0),grow);}
    printf("\n-- The sending program crashes, and comes back\n");
    {Grab x(1280,720);Graph y;if(y.build(&x)){y.mc->Run();waitFor(x.live,10,3000);TerminateProcess(s,1);finish(s);LONGLONG t=qpc();int d=x.dark;bool dk=waitFor(x.dark,d+1,5000);CHECK(dk,"shows a dark picture %.1f s after a crash",ms(qpc()-t)/1000);
      HANDLE s2=startSender(1280,720,30,4000);int n=x.live;t=qpc();CHECK(waitFor(x.live,n+5,5000),"picks up the new sending program after %.1f s",ms(qpc()-t)/1000);int code=finish(s2);CHECK(code==10,"sender knew that an app was watching (%d)",code);n=x.dark;CHECK(waitFor(x.dark,n+2,3000)&&!x.bad,"dark again after a normal end");}CHECK(y.close()==0,"freed");}
  }
  printf("\n-- Other sizes, and unloading\n");
  { HANDLE s=startSender(640,360,60,3500);Sleep(400);Grab g(640,360);Graph a;bool ok=a.build(&g);if(ok){a.mc->Run();waitFor(g.live,60,3000);}CHECK(ok&&g.live>=60&&!g.bad&&!g.torn,"640 x 360 at 60 a second");a.close();CHECK(finish(s)==10,"sender ended normally"); }
  { CoFreeUnusedLibraries();CHECK(cun()==S_OK,"says it can be unloaded");FreeLibrary(dll);CHECK(!GetModuleHandleW(dllPath.c_str()),"unloads");int bad=0;for(int i=0;i<50;i++){if(!load()){bad++;continue;}IBaseFilter*f=make();if(f)f->Release();else bad++;FreeLibrary(dll);}CHECK(!bad,"50 times load and unload"); }
  printf("\n%d ok, %d failed, %.0f seconds\n",passed,failed,ms(qpc()-begin)/1000); return failed?1:0; }
