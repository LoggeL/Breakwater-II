// Small German GUI entry. All rendering and interaction is in the two
// interchangeable CUDA executables. No global installation or network use.
#define NOMINMAX
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <shellapi.h>
#include <filesystem>
#include <string>
#include <vector>
#include <array>
namespace fs=std::filesystem;
using std::wstring;
static constexpr wchar_t name[]=L"Breakwater II    |    Flottenraum";
static int invoke(const fs::path& data, bool rt, bool proof){
    auto file=data/L"build"/(rt?L"BreakwaterRTX.exe":L"BreakwaterGPU.exe");
    if(!fs::is_regular_file(file)||(rt&&!fs::is_regular_file(data/L"build"/L"Walk.ptx")))return 2;
    wstring line=L"\""+file.wstring()+L"\" --camera 17 --scene fleet --width 1280 --samples 1";
    if(proof){
        fs::create_directories(data/L"reports");
        line+=rt?L" --studio-test reports\\RTX":L" --studio-test reports\\CUDA";
    }else line+=L" --studio";
    STARTUPINFOW start{};start.cb=sizeof(start);
    PROCESS_INFORMATION process{};
    if(!CreateProcessW(file.c_str(),line.data(),nullptr,nullptr,FALSE,CREATE_NO_WINDOW,nullptr,data.c_str(),&start,&process))return 3;
    CloseHandle(process.hThread);
    DWORD code=5;
    if(WaitForSingleObject(process.hProcess,INFINITE)==WAIT_OBJECT_0)GetExitCodeProcess(process.hProcess,&code);
    CloseHandle(process.hProcess);
    return int(code);
}
int WINAPI wWinMain(HINSTANCE,HINSTANCE,LPWSTR,int){
    int argc=0;LPWSTR* argv=CommandLineToArgvW(GetCommandLineW(),&argc);
    bool rt=true,audit=false,proof=false;
    for(int i=1;i<argc;i++){
        wstring s=argv[i];
        if(s==L"--raster")rt=false;
        else if(s==L"--check")audit=true;
        else if(s==L"--test")proof=true;
        else {LocalFree(argv);return 9;}
    }
    LocalFree(argv);
    try{
        std::array<wchar_t,32768> path{};
        auto n=GetModuleFileNameW(nullptr,path.data(),DWORD(path.size()));
        if(!n||n>=path.size())return 8;
        fs::path dir=fs::path(path.data()).parent_path();
        auto data=dir/L"System";
        if(!fs::is_directory(data))data=dir.filename()==L"build"?dir.parent_path():dir;
        bool okay=true;
        for(auto f:{L"meshtest/fleet/scene.dat",L"meshtest/fleet/triangle.bin",L"meshtest/tracks/clock.bin",L"meshtest/angles/cameraS.bin",L"meshtest/angles/cameraU.bin",L"meshtest/tiles/atlas.bin",L"dailies/S.jpg",L"dailies/U.jpg",L"audio/reelU.wav",L"audio/foley.wav",L"audio/sound.wav",L"tidetest/tide10.f16",L"build/BreakwaterGPU.exe"})
            if(!fs::is_regular_file(data/f)||!fs::file_size(data/f))okay=false;
        if(!okay){
            if(!audit&&!proof)MessageBoxW(nullptr,L"Der Szenenordner fehlt oder ist unvollständig. Entpacke alle Dateien gemeinsam und starte Flottenraum dort.",name,MB_ICONERROR);
            return 7;
        }
        if(audit)return rt&&(!fs::is_regular_file(data/L"build/BreakwaterRTX.exe")||!fs::is_regular_file(data/L"build/Walk.ptx"))?6:0;
        int ret=invoke(data,rt,proof);
        if(rt&&ret&&!proof){
            if(IDYES==MessageBoxW(nullptr,L"Die RTX-Version wurde mit einem Fehler beendet. Flottenraum mit dem CUDA-Renderer ohne Raytracing öffnen?",name,MB_ICONWARNING|MB_YESNO))ret=invoke(data,false,false);
            else return ret;
        }
        if(ret&&!proof)MessageBoxW(nullptr,L"Der Renderer konnte die Szene nicht laden. Prüfe, ob die NVIDIA-Karte verfügbar und der Ordner vollständig entpackt ist.",name,MB_ICONERROR);
        return ret;
    }catch(...){
        if(!proof&&!audit)MessageBoxW(nullptr,L"Flottenraum kann seinen Datenordner nicht lesen.",name,MB_ICONERROR);
        return 10;
    }
}
