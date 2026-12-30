// Breakwater II. Windows stage control. Only GDI+ presents the CUDA frames.
// Can run the complete UI offscreen from real reference frames via --panel-test.
#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <windows.h>
#include <windowsx.h>
#include <objidl.h>
#include <gdiplus.h>
#include <mmsystem.h>
#include <mmreg.h>
#include <shellapi.h>
#include <dwmapi.h>
#include "desk10.h"
#include "desklabels10.h"
#include <cstdint>
#include <cstring>
#include <cmath>
#include <algorithm>
#include <string>
#include <array>
#include <vector>
#include <memory>
#include <filesystem>
#include <fstream>
#include <iostream>
#include <chrono>
#include <stdexcept>
#pragma comment(lib,"gdiplus.lib")
#pragma comment(lib,"user32.lib")
#pragma comment(lib,"gdi32.lib")
#pragma comment(lib,"winmm.lib")
#pragma comment(lib,"dwmapi.lib")
#pragma comment(lib,"shell32.lib")
#pragma comment(lib,"ole32.lib")
namespace wr10 {
using namespace Gdiplus;
using std::wstring;
namespace fs=std::filesystem;
constexpr int count=int(std::size(cameras10)),total=3907;
static_assert(count==19&&cameras10[18].first==886&&cameras10[18].last==2312,"Regenerate the camera U labels");
constexpr unsigned ink=0xf5f6f7,muted=0xb3bbc3,soft=0x8e99a5,base=0xb0e11,ground=0x12161a,line=0x2a3036,accent=0xf8b560,over=0x262e36;
constexpr int sizes[]={1280,1920,2560,1920};
constexpr float rates[]={.25f,.5f,1.f,2.f};
const wchar_t *speeds[]={L"0,25×",L"0,5×",L"1×",L"2×"};
const wchar_t *tracks[]={L"Ton aus",L"Effekte",L"Filmmix"};
inline double seconds(){return std::chrono::duration<double>(std::chrono::steady_clock::now().time_since_epoch()).count();}
inline wstring stamp(int f){wchar_t text[32];swprintf_s(text,L"%02d:%02d:%02d",f/1440,(f/24)%60,f%24);return text;}
inline Color tint(unsigned colour,int alpha=255){return Color((unsigned(alpha)<<24)|colour);}
struct GDIGuard{
    ULONG_PTR token{};
    GDIGuard(){GdiplusStartupInput input;
        if(GdiplusStartup(&token,&input,nullptr)!=Ok)throw std::runtime_error("GDI+ unavailable");}
    ~GDIGuard(){GdiplusShutdown(token);}
};
struct Audio{
    HWAVEOUT out=nullptr;
    WAVEHDR buffer{};
    std::vector<char> pcm;
    bool queued=false;
    static constexpr size_t frameBytes=2000*2*sizeof(int16_t);
    int track=0,startFrame=0;
    void stop(){
        if(!out)return;
        if(queued){
            waveOutReset(out);
            waveOutUnprepareHeader(out,&buffer,sizeof(buffer));queued=false;
        }
        waveOutClose(out);out=nullptr;
    }
    ~Audio(){stop();}
    bool load(const char* path,int frames){
        // 48 kHz stereo float WAV, 2000 stereo samples per film frame.
        std::ifstream f(path,std::ios::binary);
        char magic[12];f.read(magic,12);
        if(!f||std::memcmp(magic,"RIFF",4)||std::memcmp(magic+8,"WAVE",4))return false;
        bool formatOK=false;
        for(int i=0;i<32&&f;i++){
            uint32_t len=0;char name[4]{};
            f.read(name,4);f.read((char*)&len,4);if(!f||len>80000000)return false;
            if(std::memcmp(name,"fmt ",4)==0){
                if(len<16)return false;
                WAVEFORMATEX fmt{};f.read((char*)&fmt,16);
                bool ieee=fmt.wFormatTag==WAVE_FORMAT_IEEE_FLOAT;
                uint32_t used=16;
                if(fmt.wFormatTag==WAVE_FORMAT_EXTENSIBLE&&len>=40){
                    // Extensible WAV locates the subformat GUID at byte 24.
                    unsigned char suffix[24]{};
                    static const unsigned char subtype[]={3,0,0,0,0,0,16,0,128,0,0,170,0,56,155,113};
                    f.read((char*)suffix,24);used=40;
                    ieee=!std::memcmp(suffix+8,subtype,sizeof(subtype));
                }
                formatOK=f&&ieee&&fmt.nSamplesPerSec==48000&&fmt.nChannels==2&&
                         fmt.wBitsPerSample==32&&fmt.nBlockAlign==8;
                f.seekg(len-used+(len&1u),std::ios::cur);
                continue;
            }
            if(std::memcmp(name,"data",4)==0){
                if(!formatOK||len!=size_t(frames)*2000*8)return false;
                pcm.resize(size_t(frames)*frameBytes);
                std::array<float,4096> raw;
                for(size_t j=0;j<len/4;j+=raw.size()){
                    size_t n=std::min(raw.size(),size_t(len/4)-j);
                    f.read((char*)raw.data(),n*sizeof(float));if(!f)return false;
                    for(size_t k=0;k<n;++k){
                        float x=raw[k];
                        int16_t v=std::isfinite(x)?static_cast<int16_t>(std::clamp(x,-.99997f,.99997f)*32767.f):0;
                        std::memcpy(pcm.data()+(j+k)*2,&v,2);
                    }
                }
                return true;
            }
            f.seekg(len+(len&1u),std::ios::cur);
        }
        return false;
    }
    void select(int option,int angle){
        stop();pcm.clear();track=0;startFrame=0;
        if(!option)return;
        const auto& u=cameras10[18];
        if(option==1&&angle==18&&load("audio/reelU.wav",u.last-u.first+1)){
            startFrame=u.first;track=1;return;
        }
        if(load(option==1?"audio/foley.wav":"audio/sound.wav",total))track=option;
        else pcm.clear();
    }
    bool span(int frame,int last,size_t& offset,size_t& bytes)const{
        if(frame<startFrame||last<frame||size_t(last-startFrame)>=pcm.size()/frameBytes)return false;
        offset=size_t(frame-startFrame)*frameBytes;
        bytes=size_t(last-frame+1)*frameBytes;
        return true;
    }
    bool play(int frame,int last,int speed){
        stop(); if(!track)return true;
        size_t offset=0,bytes=0;
        if(!span(frame,last,offset,bytes))return false;
        WAVEFORMATEX fmt{};
        fmt.wFormatTag=WAVE_FORMAT_PCM;fmt.nChannels=2;fmt.nSamplesPerSec=48000;
        fmt.nAvgBytesPerSec=192000;fmt.nBlockAlign=4;fmt.wBitsPerSample=16;
        if(waveOutOpen(&out,WAVE_MAPPER,&fmt,0,0,CALLBACK_NULL)!=MMSYSERR_NOERROR){out=nullptr;return false;}
        if(speed!=2&&waveOutSetPlaybackRate(out,DWORD(rates[speed]*65536))!=MMSYSERR_NOERROR){stop();return false;}
        buffer={};
        buffer.lpData=pcm.data()+offset;
        buffer.dwBufferLength=DWORD(bytes);
        if(waveOutPrepareHeader(out,&buffer,sizeof(buffer))!=MMSYSERR_NOERROR){stop();return false;}
        queued=true;
        if(waveOutWrite(out,&buffer,sizeof(buffer))!=MMSYSERR_NOERROR){stop();return false;}
        return true;
    }
};
enum Area{None,Photo,Switch,Cards,Context,Quality,Home,Export,Info,Full,Prev,Back,Play,Step,Next,Rate,Loop,Track,Scrub,Shot,Aux,Clear,Pick=100};
inline wchar_t keyFor(int i){return i==18?L'U':i==17?L'S':wchar_t(L'A'+i);}
struct Hot{int id;RectF r;};
struct Paint {
    Graphics& g;
    Paint(Graphics& app):g(app){
        g.SetSmoothingMode(SmoothingModeAntiAlias);
        g.SetTextRenderingHint(TextRenderingHintAntiAliasGridFit);
        g.SetInterpolationMode(InterpolationModeHighQualityBilinear);
        g.SetPixelOffsetMode(PixelOffsetModeHalf);
    }
    void box(const RectF& r,unsigned col,float radius=0,int opacity=255){
        SolidBrush b(tint(col,opacity));
        if(radius<=0){g.FillRectangle(&b,r);return;}
        GraphicsPath p;float d=std::min({radius*2,r.Height,r.Width});
        p.AddArc(r.X,r.Y,d,d,180.f,90.f);
        p.AddArc(r.X+r.Width-d,r.Y,d,d,270.f,90.f);
        p.AddArc(r.X+r.Width-d,r.Y+r.Height-d,d,d,0.f,90.f);
        p.AddArc(r.X,r.Y+r.Height-d,d,d,90.f,90.f);p.CloseFigure();g.FillPath(&b,&p);
    }
    void txt(const wstring &s,RectF r,float sz,unsigned c=ink,bool bold=false,int align=0,const wchar_t *type=L"Segoe UI"){
        if(r.Width<=1||r.Height<=1)return;
        SolidBrush br(tint(c));
        Font f(type,sz,bold?FontStyleBold:FontStyleRegular,UnitPixel);
        StringFormat fmt;fmt.SetAlignment(align<0?StringAlignmentNear:align>0?StringAlignmentFar:StringAlignmentCenter);
        fmt.SetLineAlignment(StringAlignmentCenter);fmt.SetFormatFlags(StringFormatFlagsNoWrap);
        fmt.SetTrimming(StringTrimmingEllipsisCharacter);
        g.DrawString(s.c_str(),-1,&f,r,&fmt,&br);
    }
    void glyph(wchar_t ch,RectF r,unsigned c=ink,float size=16){txt(wstring(1,ch),r,size,c,false,0,L"Segoe MDL2 Assets");}
    void image(Image* im,const RectF& r,bool crop=false){
        if(!im||!im->GetWidth()||!im->GetHeight()||r.Width<=0||r.Height<=0)return;
        float w=float(im->GetWidth()),h=float(im->GetHeight());
        float sw=w,sh=h;
        if(crop){
            // Preserve the image proportions in the short gallery slots.
            // The scrubber still displays the entire timeline.
            float scale=std::max(r.Width/w,r.Height/h);
            sw=std::min(w,r.Width/scale);sh=std::min(h,r.Height/scale);
        }
        ImageAttributes wrap;wrap.SetWrapMode(WrapModeTileFlipXY);
        g.DrawImage(im,r,(w-sw)*.5f,(h-sh)*.5f,sw,sh,UnitPixel,&wrap);
    }
};
struct Lens{
    float yaw=0,pitch=0,zoom=1,dx=0,dy=0;
};
struct Review {
    DeskCallback10 draw;
    HWND hwnd=nullptr;
    int w=1280,h=744;
    int angle=0,frame=0,quality=0,speed=2,hot=0,held=0;
    bool playing=false,repeat=false,compare=false,book=false,help=false,bare=false,drag=false,again=false,theatre=false;
    bool redo=true,paint=true,finalPass=false,failedAudio=false,hasRay=false;
    WINDOWPLACEMENT old{sizeof(WINDOWPLACEMENT)};
    double origin=0,stat=0,scroll=0;
    float mouse=0,anchorX=0,anchorY=0;
    Lens lens{},backup{};
    Audio audio;
    std::vector<Hot> buttons;
    std::unique_ptr<Bitmap> poster[count],rail[count];
    std::vector<uint8_t> pixels,sub;
    int imgW=0,subW=0;
    explicit Review(DeskCallback10 call,int cam,int width,int rayChoice):draw(call){
        hasRay=rayChoice!=0;
        angle=std::clamp(cam,0,count-1);frame=cameras10[angle].first;
        quality=rayChoice==2?3:width<=1280?0:width<=1920?1:2;
        for(int i=0;i<count;i++){
            auto path=wstring(L"dailies/")+keyFor(i);
            poster[i].reset(Bitmap::FromFile((path+L"-angle.jpg").c_str()));
            rail[i].reset(Bitmap::FromFile((path+L".jpg").c_str()));
            if(!poster[i]||!rail[i]||poster[i]->GetLastStatus()!=Ok||rail[i]->GetLastStatus()!=Ok)throw std::runtime_error("Missing camera preview "+std::to_string(i));
        }
    }
    int first()const{return cameras10[angle].first;}
    int last()const{return cameras10[angle].last;}
    int cutCount()const{return angle==17?int(std::size(directed10)):int(std::size(shots10));}
    const Item10* edits()const{return angle==17?directed10:shots10;}
    int chapter()const{int n=0;while(n+1<cutCount()&&edits()[n].last<frame)n++;return n;}
    RectF screen()const{
        float top=bare?0.f:53.f,bottom=bare?0.f:141.f;
        float width=std::max(1.f,std::min(float(w),(h-top-bottom)*40/17)),height=width*17/40;
        return {roundf((w-width)/2),roundf(top+(h-top-bottom-height)/2),roundf(width),roundf(height)};
    }
    RectF track()const{return {22.f,h-79.f,w-44.f,43.f};}
    int pick(int a,int b)const{
        for(auto i=buttons.rbegin();i!=buttons.rend();i++)if(i->r.Contains(float(a),float(b)))return i->id;
        return None;
    }
    int where(float x)const{return first()+int(std::lround((last()-first())*std::clamp((x-22)/(w-44),0.f,1.f)));}
    RectF set(int action,const RectF& r){buttons.push_back({action,r});return r;}
    void update(){redo=paint=true;}
    void rebase(){
        failedAudio=false;audio.stop();
        if(playing)failedAudio=!audio.play(frame,last(),speed);
        origin=seconds()-frame/(24.*rates[speed]);
        paint=true;
    }
    void active(bool newState){
        playing=newState;
        if(playing&&frame==last()){frame=first();update();}
        rebase();
        if(!playing)update();
    }
    void change(int cam,int f){
        const int before=angle;
        angle=std::clamp(cam,0,count-1);
        frame=(f<first()||f>last())?first():f;
        lens={};book=help=false;
        if(playing){audio.stop();again=true;playing=false;}
        if(audio.track==1&&((before==18)!=(angle==18))){
            audio.select(1,angle);failedAudio=audio.track!=1;
        }
        update();
    }
    void seek(int f){frame=std::clamp(f,first(),last());rebase();update();}
    void hop(int k){
        int n=chapter();if(k<0&&frame>edits()[n].first+2)k=0;
        int n0=std::clamp(n+k,0,cutCount()-1),f=edits()[n0].first;
        if(f<first()||f>last())change(0,f);else seek(f);
    }
    DeskRequest10 exposure(bool aux,bool fine)const{
        int width=aux&&(angle==14||angle==15)?1280:sizes[quality];
        bool trace=quality==3&&width==1920;
        int n=fine&&!aux?(trace?12:quality?6:4):1;
        Lens p=aux?Lens{}:lens;
        return {aux?(angle==0?1:0):angle,frame,width,n,p.yaw,p.pitch,p.zoom,p.dx,p.dy,aux,trace};
    }
    void tick(){
        if(playing){
            int f=int(floor((seconds()-origin)*24*rates[speed]));
            if(f>last()){
                if(repeat){frame=first()+(f-first())%(last()-first()+1);rebase();update();}
                else{frame=last();active(false);}
            }else if(f!=frame){frame=std::max(first(),f);update();}
        }
        bool fine=!drag&&!playing&&!again&&seconds()-scroll>.18;
        if(redo||(!finalPass&&fine)){
            auto one=[&](bool aux,std::vector<uint8_t>& target,int& width){
                const auto request=exposure(aux,fine);
                width=request.width;
                int height=width*17/40;
                if(!draw){
                    // Cached --panel-test uses the selected lens's own poster.
                    target.resize(size_t(width)*height*4);
                    Bitmap buf(width,height,width*4,PixelFormat32bppRGB,target.data());
                    Graphics view(&buf);Paint proxy(view);
                    proxy.image(poster[request.angle].get(),{0,0,float(width),float(height)});
                    return;
                }
                auto q=draw(request);
                if(!q.bgra)throw std::runtime_error("Renderer returned empty frame");
                const uint8_t* v=(const uint8_t*)q.bgra;
                target.assign(v,v+size_t(width)*height*4);
                stat+=q.ms;
            };
            stat=0;one(false,pixels,imgW);
            if(compare)one(true,sub,subW);
            finalPass=fine;redo=false;paint=true;
            if(again){again=false;active(true);}
        }
    }
    void tool(Paint& p,int id,RectF r,wchar_t code,bool on=false){
        set(id,r);if(hot==id||held==id||on)p.box(r,on?0x463222:over,6);
        p.glyph(code,r,on?accent:hot==id?ink:muted);
    }
    void sheet(Paint& p){
        p.box({0,0,float(w),float(h)},0x040608,0,212);buttons.clear();
        float card=std::min({float(w-100)/4.f,(h-238.f)/4.f*40/17,320.f});
        float pic=roundf(card*17/40),wide=card*4+75,high=pic*4+219;
        float x=roundf((w-wide)/2),y=roundf((h-high)/2);
        p.box({x,y,wide,high},ground,12);
        p.txt(L"Kamerawahl",{x+18,y+4,200,40},18,ink,true,-1);
        p.txt(L"A bis Q   ·   S Filmschnitt   ·   U Am Geschütz",{x+198,y+4,wide-254,40},13,soft,false,1);
        tool(p,Cards,{x+wide-46,y+6,30,30},0xE711);
        for(int i=0;i<count;i++){
            bool big=i>=16;
            float a=x+18+(i%4)*(card+13),b=y+45+(i/4)*(pic+26);
            float width=big?(wide-62.f)/3.f:card,height=big?48:pic;
            if(big)a=x+18+(i-16)*(width+13);
            auto hit=set(Pick+i,{a,b,width,big?height:height+21});
            if(i==angle||hot==Pick+i)p.box({a-2,b-2,hit.Width+4,height+4},i==angle?accent:soft,6);
            bool compact=big&&width<182.f;
            if(big){
                p.box({a,b,width,height},over,5);
                // Give all three long takes the same width. At small
                // window sizes reserve the space for the title and time.
                bool strip=width>=266.f;
                float indent=compact?28.f:39.f;
                float label=strip?155.f:width-indent-(compact?4.f:7.f);
                if(strip)p.image(rail[i].get(),{a+200,b+5,width-206,height-10},true);
                p.txt(cameras10[i].title,{a+indent,b+2,label,22},width<190?12:13,i==angle?accent:ink,true,-1);
                const wchar_t* length=i==16?L"00:57:00  ·  36,96 s":i==17?L"Gesamte Szene  ·  2:43":L"00:36:22  ·  59,46 s";
                p.txt(length,{a+indent,b+24,label,20},width<190?11:12,muted,false,-1);
            }else{
                p.image(poster[i].get(),{a,b,width,height});
                bool overlay=width<208.f;
                bool longTitle=std::char_traits<wchar_t>::length(cameras10[i].title)>16;
                float size=longTitle&&width<145.f?(width<130.f?10.5f:11.5f):12.f;
                p.txt(cameras10[i].title,{a,b+pic,overlay?width:width-65,22},size,i==angle?accent:ink,true,-1);
                if(!overlay)p.txt(stamp(cameras10[i].first),{a+width-62,b+pic,62,22},11,soft,false,1);
                else if(width>=104.f){
                    RectF tag(a+width-66,b+8,59,20);
                    p.box(tag,base,4,192);
                    p.txt(stamp(cameras10[i].first),tag,11,ink);
                }
            }
            auto slot=compact?RectF(a+4,b+5,19,19):RectF(a+7,b+7,23,23);
            p.box(slot,i==angle?accent:base,4,236);
            p.txt(wstring(1,keyFor(i)),slot,13,i==angle?base:ink,true);
        }
    }

    void hints(Paint &p){
        p.box({0,0,float(w),float(h)},0x040608,0,203);buttons.clear();
        float x=(w-560)*.5f,y=(h-468)*.5f;
        p.box({x,y,560,468},ground,13);
        p.txt(L"Im Flottenraum",{x+22,y+10,320,44},22,ink,true,-1);
        tool(p,Info,{x+514,y+12,32,32},0xE711);
        const wchar_t* labels[][2]={
            {L"Leertaste",L"Wiedergabe starten oder pausieren"},
            {L"←   →",L"Ein Bild zurück oder vor"},
            {L"Umschalt + ←   →",L"Zum vorigen oder nächsten Schnitt"},
            {L"A   B   ·   S",L"Zwei Plansequenzen oder der Filmschnitt"},
            {L"C bis N   ·   Q   U",L"Nahaufnahmen, Bruchstück und Geschütz"},
            {L"O   P",L"Detailstudien der beiden Schiffe"},
            {L"1   2   3   4   5",L"Korvette, Hangar, Turm, Aufprall, Abtauchen"},
            {L"6   7",L"Lauf am Geländer oder Sturz über die Bordkante"},
            {L"T   ·   X",L"Zweite Ansicht einblenden oder Kamerawahl öffnen"},
            {L"Ziehen   ·   Mausrad",L"Schwenken und die Brennweite ändern"},
            {L"Umschalt + Ziehen",L"Den Kamerastandort in der Bildebene verschieben"},
            {L"R   ·   Doppelklick",L"Zum Kamerapfad zurückkehren"},
            {L"V   ·   F11",L"Bedienelemente ausblenden oder Vollbild"},
            {L"Strg + S",L"Ein Bild im Ordner Standbilder speichern"},
            {L"F1   ·   Esc",L"Hilfe öffnen oder schließen"}};
        for(int i=0;i<int(std::size(labels));++i){
            float top=y+57+i*26;
            p.box({x+22,top,514,1},line);
            p.txt(labels[i][0],{x+22,top,164,26},13,accent,true,-1);
            p.txt(labels[i][1],{x+193,top,354,26},13,ink,false,-1);
        }
    }
    void render(Graphics& g){
        Paint p(g);
        buttons.clear();
        g.Clear(tint(base));
        if(playing||drag)g.SetInterpolationMode(InterpolationModeBilinear);
        RectF pic=set(Photo,screen());
        if(imgW&&!pixels.empty()){
            Bitmap raw(imgW,imgW*17/40,imgW*4,PixelFormat32bppRGB,pixels.data());
            p.image(&raw,pic);
        }
        if(compare&&subW&&!sub.empty()){
            float dw=std::min(486.f,std::max(238.f,pic.Width*.28f)),dh=dw*17/40;
            auto in=set(Aux,{pic.GetRight()-dw-16,pic.GetBottom()-dh-16,dw,dh});
            p.box({in.X-3,in.Y-3,dw+6,dh+6},hot==Aux?accent:line,8);
            Bitmap raw(subW,subW*17/40,subW*4,PixelFormat32bppRGB,sub.data());
            p.image(&raw,in);
            p.box({in.X+6,in.Y+6,150,23},base,5,217);
            p.txt(hot==Aux?L"Groß anzeigen":angle==0?L"B    Gesamte Flotte":L"A    Begleitfahrt",{in.X+6,in.Y+6,150,23},12,ink,true);
        }
        if(!bare){
            float mid=roundf(w*.5f),y=h-141.f;
            p.box({0,0,float(w),53},ground);p.box({0,52,float(w),1},line);
            p.box(set(Switch,{16,9,244,35}),hot==Switch?over:0x1d2329,6);
            p.box({22,15,23,23},accent,4);
            p.txt(wstring(1,keyFor(angle)),{22,15,23,23},13,base,true);
            p.txt(cameras10[angle].title,{54,9,173,35},14,ink,true,-1);
            p.glyph(0xE70D,{228,9,21,35},muted,11);
            tool(p,Cards,{269,9,36,35},0xECA5,book);
            tool(p,Context,{311,9,36,35},0xE8B3,compare);
            if(w>1000){
                p.txt(L"B R E A K W A T E R",{mid-113,4,205,44},15,ink,true);
                p.box({mid+81,18,3,16},accent);p.box({mid+88,18,3,16},accent);
            }
            int q=sizes[quality];
            auto sizebox=set(Quality,{w-306.f,9,131,35});
            if(hot==Quality)p.box(sizebox,over,5);
            p.txt(quality==3?L"1.920  ·  RT":std::to_wstring(q)+L" × "+std::to_wstring(q*17/40),{w-304.f,9,105,35},14,muted);
            p.glyph(0xE70D,{w-198.f,9,20,35},muted,11);
            p.box({w-167.f,16,1,21},line);
            tool(p,Home,{w-156.f,9,33,35},0xE707,lens.yaw||lens.pitch||lens.dx||lens.dy||lens.zoom!=1);
            tool(p,Export,{w-119.f,9,33,35},0xE722);
            tool(p,Info,{w-82.f,9,33,35},0xE897,help);
            tool(p,Full,{w-45.f,9,33,35},theatre?0xE73F:0xE740);
            p.box({0,y,float(w),141},ground);p.box({0,y,float(w),1},line);
            p.txt(stamp(frame),{21,y+4,116,43},22,ink,true,-1);
            p.txt(L"/   "+stamp(last()),{139,y+6,114,42},14,soft,false,-1);
            tool(p,Prev,{mid-120,y+9,35,35},0xE892);
            tool(p,Back,{mid-76,y+9,35,35},0xE76B);
            auto btn=set(Play,{mid-20,y+6,40,40});
            p.box(btn,hot==Play?0xffce81:accent,20);p.glyph(playing?0xE769:0xE768,btn,base,18);
            tool(p,Step,{mid+41,y+9,35,35},0xE76C);tool(p,Next,{mid+85,y+9,35,35},0xE893);
            auto rate=set(Rate,{w-239.f,y+9,57,35});
            if(hot==Rate)p.box(rate,over,6);
            p.txt(speeds[speed],rate,14,speed==2?muted:accent,true);
            tool(p,Loop,{w-174.f,y+9,36,35},0xE895,repeat);
            auto sound=set(Track,{w-125.f,y+9,107,35});
            if(hot==Track)p.box(sound,over,6);
            p.glyph(audio.track&&!failedAudio?0xE767:0xE74F,{w-121.f,y+9,23,35},audio.track?accent:muted,15);
            p.txt(failedAudio?L"Ton aus":tracks[audio.track],{w-95.f,y+9,70,35},14,muted,false,-1);
            auto strip=track();
            set(Scrub,{strip.X,strip.Y-10,strip.Width,strip.Height+16});
            p.image(rail[angle].get(),strip);
            auto xof=[&](int t){return roundf(strip.X+strip.Width*float(t-first())/float(last()-first()));};
            for(int i=1;i<cutCount();++i){int f=edits()[i].first;if(f>first()&&f<=last())p.box({xof(f),strip.Y,1,strip.Height},base,0,196);}
            for(int i=0;i<=180;++i){
                float x=roundf(22+strip.Width*i/180);
                p.box({x,strip.Y-(i%10?5:9),1,i%10?3.f:7.f},i%10?0x444f57:soft);
            }
            float cursor=xof(frame);
            p.box({cursor-1,strip.Y-8,2,strip.Height+12},accent);
            p.box({cursor-4,strip.Y-10,8,4},accent,1);
            if(hot==Scrub){
                float x=std::clamp(mouse,53.f,w-53.f);
                p.box({x-45,strip.Y-33,90,25},over,5);
                p.txt(stamp(where(mouse)),{x-45,strip.Y-33,90,25},13,ink,true);
            }
            auto shot=set(Shot,{17,h-31.f,285,28});
            if(hot==Shot)p.box(shot,over,6);
            int k=chapter();
            p.txt((k<9?L"0":L"")+std::to_wstring(k+1),{23,h-31.f,28,28},13,accent,true,-1);
            p.txt(edits()[k].title,{53,h-31.f,217,28},13,muted,false,-1);
            p.glyph(0xE70D,{270,h-31.f,20,28},soft,10);
            if(w>1110)p.txt(L"Ziehen zum Schwenken    ·    Mausrad zum Zoomen",{mid-200,h-31.f,400,28},13,soft);
            p.txt(L"Bild "+std::to_wstring(frame+1)+L"    ·    24 fps    ·    "+std::to_wstring(int(stat+.5))+L" ms",{w-352.f,h-31.f,330,28},13,soft,false,1);
        }
        if(help)hints(p);else if(book)sheet(p);
    }
    void fullscreen(){
        if(!hwnd)return;
        if(!theatre){
            GetWindowPlacement(hwnd,&old);
            MONITORINFO m{sizeof(MONITORINFO)};
            GetMonitorInfoW(MonitorFromWindow(hwnd,MONITOR_DEFAULTTONEAREST),&m);
            SetWindowLongPtrW(hwnd,GWL_STYLE,WS_VISIBLE|WS_POPUP);
            SetWindowPos(hwnd,HWND_TOP,m.rcMonitor.left,m.rcMonitor.top,m.rcMonitor.right-m.rcMonitor.left,m.rcMonitor.bottom-m.rcMonitor.top,SWP_FRAMECHANGED);
        }else{
            SetWindowLongPtrW(hwnd,GWL_STYLE,WS_VISIBLE|WS_OVERLAPPEDWINDOW);
            SetWindowPlacement(hwnd,&old);
            SetWindowPos(hwnd,nullptr,0,0,0,0,SWP_FRAMECHANGED|SWP_NOMOVE|SWP_NOSIZE|SWP_NOZORDER);
        }
        theatre=!theatre;paint=true;
    }
    void writePng(const wstring& path){
        Bitmap raw(imgW,imgW*17/40,imgW*4,PixelFormat32bppRGB,pixels.data());
        CLSID png={0x557cf406,0x1a04,0x11d3,{0x9a,0x73,0x00,0x00,0xf8,0x1e,0xf3,0x2e}};
        if(raw.Save(path.c_str(),&png)!=Ok)throw std::runtime_error("PNG export failed");
    }
    void save(){
        if(imgW==0||pixels.empty())return;
        active(false);
        fs::create_directories("Standbilder");
        wstring stem=L"Standbilder/Breakwater "+wstring(1,keyFor(angle))+L" "+std::to_wstring(frame+1);
        wstring path=stem+L".png";
        for(int k=2;fs::exists(path);++k)path=stem+L" ("+std::to_wstring(k)+L").png";
        writePng(path);
        ShellExecuteW(hwnd,L"open",L"explorer.exe",(L"/select,\""+fs::absolute(path).wstring()+L"\"").c_str(),nullptr,SW_SHOWNORMAL);
    }
    void menu(int item,int x,int y){
        bool was=playing;active(false);
        HMENU options=CreatePopupMenu();
        int n=item==Quality?(hasRay?4:3):item==Switch?count:item==Rate?4:item==Track?3:cutCount();
        int selected=item==Quality?quality:item==Switch?angle:item==Rate?speed:item==Track?audio.track:chapter();
        for(int i=0;i<n;++i){
            wstring text;
            if(item==Switch)text=wstring(1,keyFor(i))+L"     "+cameras10[i].title;
            if(item==Quality)text=i==3?L"1.920 × 816     Raytracing bei Pause":std::to_wstring(sizes[i])+L" × "+std::to_wstring(sizes[i]*17/40);
            if(item==Rate)text=speeds[i];
            if(item==Track)text=tracks[i];
            if(item==Shot)text=stamp(edits()[i].first)+L"     "+edits()[i].title;
            AppendMenuW(options,MF_STRING|(i==selected?MF_CHECKED:0),i+1,text.c_str());
        }
        POINT pt{x,y};ClientToScreen(hwnd,&pt);
        int k=TrackPopupMenu(options,TPM_RETURNCMD|TPM_NONOTIFY,pt.x,pt.y,0,hwnd,nullptr)-1;
        DestroyMenu(options);
        if(k>=0){
            if(item==Switch)change(k,angle==k&&k>=2?-1:frame);
            if(item==Quality)quality=k;
            if(item==Track){audio.select(k,angle);failedAudio=audio.track!=k;}
            if(item==Rate)speed=k;
            if(item==Shot){int f=edits()[k].first;if(f<first()||f>last())change(0,f);else seek(f);}
        }
        if(was)again=true;
        update();
    }

    bool resumeDrag=false;
    std::string error;
    void activate(int id,int x=0,int y=0){
        if(id>=Pick&&id<Pick+count){change(id-Pick,frame);return;}
        switch(id){
            case Context:compare=!compare;update();break;
            case Aux:change(angle==0?1:0,frame);break;
            case Info:help=!help;book=false;if(help)active(false);break;
            case Cards:book=!book;help=false;if(book)active(false);break;
            case Switch: case Shot: case Quality: case Rate: case Track:menu(id,x,y);break;
            case Home:lens={};update();break;
            case Export:if(playing)active(false);scroll=0;again=false;if(redo||!finalPass)tick();save();break;
            case Full:fullscreen();break;
            case Prev:case Next:hop(id==Next?1:-1);break;
            case Back:case Step:active(false);seek(frame+(id==Step?1:-1));break;
            case Loop:repeat=!repeat;break;
            case Play:book=help=false;active(!playing);break;
            case Clear:book=help=false;break;
            default:break;
        }
        paint=true;
    }
    void key(WPARAM key,LPARAM flags){
        bool shift=(GetKeyState(VK_SHIFT)&0x8000)!=0,ctrl=(GetKeyState(VK_CONTROL)&0x8000)!=0;
        if(flags&(1LL<<30)&&key!=VK_LEFT&&key!=VK_RIGHT)return;
        if(ctrl){
            if(key=='S')activate(Export);
            return;
        }
        if(key>='1'&&key<='7'){
            static const int marks[]={691,1126,1734,2058,2659,954,1891};
            active(false);again=false;change(key<='5'?17:18,marks[key-'1']);return;
        }
        if(key=='U'){change(18,angle==18?-1:frame);return;}
        if(key=='S'){change(17,angle==17?-1:frame);return;}
        if(key>='A'&&key<='Q'){
            int k=int(key-'A');change(k,angle==k&&k>=2?-1:frame);return;
        }
        switch(key){
            case VK_ESCAPE:
                if(book||help)activate(Clear);
                else if(bare)bare=false;
                else if(theatre)fullscreen();
                else if(hwnd)PostMessageW(hwnd,WM_CLOSE,0,0);
                break;
            case VK_SPACE:activate(Play);break;
            case VK_LEFT:activate(shift?Prev:Back);break;
            case VK_RIGHT:activate(shift?Next:Step);break;
            case VK_F1:case VK_OEM_2:activate(Info);break;
            case VK_F11:activate(Full);break;
            case VK_HOME:seek(first());break;
            case VK_END:active(false);seek(last());break;
            case 'R':activate(Home);break;
            case 'V':bare=!bare;break;
            case 'X':activate(Cards);break;
            case 'T':activate(Context);break;
        }
        paint=true;
    }
    void stopDrag(){
        held=None;
        if(drag){
            drag=false;
            if(resumeDrag){resumeDrag=false;again=true;}
            update();
        }
        paint=true;
    }
    void motion(int x,int y,bool pan){
        int k=pick(x,y);if(k!=hot||k==Scrub)paint=true;
        hot=k;mouse=float(x);
        if(held==Scrub){
            int f=where(mouse);if(f!=frame)seek(f);
        }else if(held==Photo){
            float s=1.f/screen().Width;
            float dx=(x-anchorX)*s,dy=(y-anchorY)*s;
            if(pan){
                float scale=angle==9||angle==10?.08f:angle==8?.94f:angle<2?2.2f:.41f;
                lens.dx=backup.dx-dx*scale*630.f/lens.zoom;
                lens.dy=backup.dy+dy*scale*630.f/lens.zoom;
            }else{
                lens.yaw=std::clamp(backup.yaw-dx*1.14f/lens.zoom,-3.3f,3.3f);
                lens.pitch=std::clamp(backup.pitch+dy*1.14f/lens.zoom,-2.4f,2.4f);
            }
            update();
        }
    }
    void down(int x,int y){
        held=pick(x,y);
        if(!held&&(book||help))held=Clear;
        if(held&&hwnd)SetCapture(hwnd);
        if(held==Photo||held==Scrub){
            drag=true;anchorX=float(x);anchorY=float(y);backup=lens;
            if(held==Scrub){resumeDrag=playing;active(false);seek(where(float(x)));}
        }
        paint=true;
    }
    void up(int x,int y){
        int id=held;stopDrag();
        if(hwnd&&GetCapture()==hwnd)ReleaseCapture();
        if(id==Clear||(id!=Photo&&id!=Scrub&&id==pick(x,y)))activate(id,x,y);
    }
    void zoomBy(float k){
        if(help||book)return;
        lens.zoom=std::clamp(lens.zoom*expf(k*.087f),.34f,6.f);
        scroll=seconds();update();
    }
    void snap(const fs::path& path){
        Bitmap buf(w,h,PixelFormat32bppRGB);
        {Graphics view(&buf);render(view);}
        CLSID png={0x557cf406,0x1a04,0x11d3,{0x9a,0x73,0x00,0x00,0xf8,0x1e,0xf3,0x2e}};
        if(buf.Save(path.c_str(),&png)!=Ok)throw std::runtime_error("Cannot export interface preview");
    }
    void exercise(const fs::path& dest){
        auto check=[](bool pass,const char* s){if(!pass)throw std::runtime_error(s);};
        auto path=[&](const char* end){auto p=dest;p+=end;return p;};
        w=1320;h=770;
        change(14,96);
        quality=1;
        if(draw)tick();
        else{
            imgW=1920;pixels.resize(1920*816*4);
            std::ifstream f("frames/wing01/f0001.bgra",std::ios::binary);
            if(!f.read((char*)pixels.data(),pixels.size()))tick();
        }
        snap(path(".png"));
        check(pick(280,24)==Cards&&pick(w/2,h-122)==Play,"Bad layout");
        down(280,24);up(280,24);
        check(book,"Gallery");
        snap(path("_gallery.png"));
        auto it=std::find_if(buttons.begin(),buttons.end(),[](auto& a){return a.id==Pick+16;});
        check(it!=buttons.end(),"Camera Q missing");
        int x=int(it->r.X)+24,y=int(it->r.Y)+21;
        down(x,y);up(x,y);
        check(angle==16&&frame==1368&&!book,"Camera Q clock");
        if(draw){tick();snap(path("_fragment.png"));}
        key(VK_RIGHT,0);check(frame==1369,"Frame advance");key(VK_END,0);
        check(frame==2254,"Frame end");key('A',0);check(angle==0&&frame==2254,"Clock mismatch");
        key('S',0);check(angle==17&&frame==2254,"Edit clock");
        check(cutCount()==36,"S cuts");
        for(int i=0;i<cutCount();i++){seek(edits()[i].first);check(chapter()==i,"S marker mismatch");}
        seek(598);hop(1);check(frame==706,"Edit skip");
        key('A',0);check(cutCount()==38,"Coverage cuts");seek(598);hop(1);check(frame==672,"Coverage skip");
        key('2',0);check(angle==17&&frame==1126&&!playing,"Hangar bookmark");
        if(draw){seek(1720);tick();snap(path("_cut.png"));}
        if(draw&&hasRay){
            quality=3;seek(1124);tick();snap(path("_rt.png"));
            check(finalPass&&imgW==1920,"Ray still");
            drag=true;seek(1749);tick();check(!finalPass,"Preview did not return");
            drag=false;tick();check(finalPass&&frame==1749,"Still after preview");
            snap(path("_rtdeck.png"));quality=1;
        }
        // Exercise the long take at the small client size as well as
        // the normal studio size. The frame clock always stays global.
        key(VK_HOME,0);key('X',0);w=820;h=472;
        snap(path("_gallerySmall.png"));
        int ux=0,uy=0;
        for(int i=0;i<count;++i){
            auto hit=std::find_if(buttons.begin(),buttons.end(),[&](const Hot& b){return b.id==Pick+i;});
            check(hit!=buttons.end(),"Missing camera tile");
            auto r=hit->r;
            int cx=int(r.X+r.Width*.5f),cy=int(r.Y+r.Height*.5f);
            check(r.X>=0&&r.Y>=0&&r.GetRight()<=w&&r.GetBottom()<=h&&pick(cx,cy)==Pick+i,"Small gallery layout");
            if(i==18){ux=cx;uy=cy;}
        }
        down(ux,uy);up(ux,uy);
        check(angle==18&&frame==886&&!book&&keyFor(angle)==L'U',"Camera U selection");
        check(last()==2312&&last()-first()+1==1427&&where(22)==first()&&where(float(w-22))==last(),"U filmstrip");
        key(VK_END,0);key(VK_RIGHT,0);check(frame==2312,"U end");
        key(VK_SPACE,0);check(playing&&frame==886,"U restart");key(VK_SPACE,0);
        key('6',0);check(angle==18&&frame==954&&!playing,"U first bookmark");
        w=1320;h=770;tick();snap(path("_U.png"));
        if(draw){
            check(finalPass&&imgW==1920,"U still resolution");
            writePng(path("_U_still.png").wstring());
        }
        key('T',0);key('7',0);tick();
        const auto main=exposure(false,true),inset=exposure(true,true);
        check(compare&&angle==18&&frame==1891&&!playing&&subW==imgW&&!sub.empty(),"U comparison");
        check(main.angle==18&&inset.angle==0&&main.frame==1891&&main.frame==inset.frame,"U inset clock");
        snap(path("_U_both.png"));key('T',0);
        key('S',0);check(angle==17&&frame==1891,"U to film clock");
        key('U',0);check(angle==18&&frame==1891,"Film to U clock");
        key('U',0);check(frame==886,"U rewind");
        key('O',0);check(angle==14&&frame==96,"Camera O mapping");tick();
        key(VK_F1,0);snap(path("_help.png"));key(VK_ESCAPE,0);
        if(draw){key('T',0);tick();snap(path("_both.png"));key('T',0);}
        w=880;h=554;snap(path("_small.png"));
        down(32,h-66);motion(w-22,h-67,false);up(w-22,h-67);
        check(frame==last()&&!playing,"Scrub");
        down(170,170);motion(212,180,false);up(212,180);
        check(lens.yaw<0,"Viewing angle");
        zoomBy(1);check(lens.zoom>1,"Zoom");key('R',0);
        check(lens.zoom==1&&lens.yaw==0,"Reset");
        key(VK_SPACE,0);check(playing&&frame==first(),"Play");key(VK_SPACE,0);
        // Check the actual mixer sources and ranges without opening a device.
        check(!playing&&!audio.out,"Offscreen audio should be silent");
        audio.select(1,angle);
        check(audio.track==1&&audio.startFrame==0&&audio.pcm.size()==size_t(total)*Audio::frameBytes,"Fleet effects");
        const bool local=fs::is_regular_file("audio/reelU.wav");
        const int start=local?886:0;
        size_t offset=0,bytes=0;
        key('6',0);
        check(audio.track==1&&audio.startFrame==start&&
              audio.pcm.size()==size_t(local?1427:total)*Audio::frameBytes,"U effects source");
        check(audio.span(886,2312,offset,bytes)&&offset==size_t(886-start)*Audio::frameBytes&&
              bytes==1427*Audio::frameBytes,"U full audio span");
        std::cout<<"AUDIO_U "<<(local?"reelU.wav":"foley.wav")<<" first=886 samples=2854000 offset="
                 <<offset<<" bytes="<<bytes<<" playback=off\n";
        key('7',0);
        check(audio.span(frame,last(),offset,bytes)&&offset==size_t(1891-start)*Audio::frameBytes&&
              bytes==422*Audio::frameBytes,"U seek offset");
        check(audio.span(2312,2312,offset,bytes)&&bytes==Audio::frameBytes,"U last frame");
        if(local)check(!audio.span(885,886,offset,bytes)&&!audio.span(2312,2313,offset,bytes),"U audio limits");
        key('S',0);
        check(audio.track==1&&audio.startFrame==0&&audio.pcm.size()==size_t(total)*Audio::frameBytes,"Restore fleet effects");
        key('U',0);check(audio.track==1&&audio.startFrame==start,"Re-enter U effects");
        audio.select(2,angle);key('A',0);key('U',0);
        check(audio.track==2&&audio.startFrame==0&&audio.pcm.size()==size_t(total)*Audio::frameBytes,"Global film mix");
        check(!audio.out&&!audio.queued&&!playing,"Unexpected offscreen playback");
        audio.select(0,angle);
        std::cout<<"OFFSCREEN "<<(draw?"CUDA":"CACHED")<<" controls=OK cameras=19 shots=38 directed=36 markers=7 audio=2 muted=1 U=886..2312\n";
    }
    LRESULT message(UINT code,WPARAM wp,LPARAM lp){
        int x=GET_X_LPARAM(lp),y=GET_Y_LPARAM(lp);
        switch(code){
            case WM_GETMINMAXINFO:{
                auto m=reinterpret_cast<MINMAXINFO*>(lp);
                m->ptMinTrackSize={860,550};return 0;
            }
            case WM_SIZE:
                if(wp==SIZE_MINIMIZED){active(false);return 0;}
                w=std::max(1,int(LOWORD(lp)));h=std::max(1,int(HIWORD(lp)));paint=true;return 0;
            case WM_ERASEBKGND:return 1;
            case WM_MOUSEMOVE:{
                TRACKMOUSEEVENT req{sizeof(req),TME_LEAVE,hwnd,0};TrackMouseEvent(&req);
                motion(x,y,(wp&MK_SHIFT)!=0);return 0;
            }
            case WM_MOUSELEAVE:hot=None;paint=true;return 0;
            case WM_LBUTTONDOWN:down(x,y);return 0;
            case WM_LBUTTONUP:up(x,y);return 0;
            case WM_LBUTTONDBLCLK:if(pick(x,y)==Photo)activate(Home);else down(x,y);return 0;
            case WM_CAPTURECHANGED:stopDrag();return 0;
            case WM_MOUSEWHEEL:{
                POINT pt{x,y};ScreenToClient(hwnd,&pt);
                if(pick(pt.x,pt.y)==Photo)zoomBy(GET_WHEEL_DELTA_WPARAM(wp)/float(WHEEL_DELTA));
                return 0;
            }
            case WM_SETCURSOR:
                if(LOWORD(lp)==HTCLIENT){
                    auto c=held==Photo?IDC_SIZEALL:hot==Scrub?IDC_SIZEWE:hot&&hot!=Photo?IDC_HAND:IDC_ARROW;
                    SetCursor(LoadCursor(nullptr,c));return TRUE;
                }break;
            case WM_KEYDOWN:key(wp,lp);return 0;
            case WM_PAINT:{
                PAINTSTRUCT ps;HDC dc=BeginPaint(hwnd,&ps);
                if(w&&h&&dc){
                    Bitmap b(w,h,PixelFormat32bppRGB);
                    {Graphics app(&b);render(app);}
                    Graphics dest(dc);dest.DrawImage(&b,0,0);
                }
                EndPaint(hwnd,&ps);paint=false;return 0;
            }
            case WM_DESTROY:audio.stop();PostQuitMessage(0);return 0;
        }
        return DefWindowProcW(hwnd,code,wp,lp);
    }
    static LRESULT CALLBACK trampoline(HWND hwnd,UINT m,WPARAM wp,LPARAM lp){
        Review* self=reinterpret_cast<Review*>(GetWindowLongPtrW(hwnd,GWLP_USERDATA));
        if(m==WM_NCCREATE){
            self=(Review*)((CREATESTRUCTW*)lp)->lpCreateParams;
            SetWindowLongPtrW(hwnd,GWLP_USERDATA,(LONG_PTR)self);self->hwnd=hwnd;
        }
        if(!self)return DefWindowProcW(hwnd,m,wp,lp);
        try{return self->message(m,wp,lp);}
        catch(const std::exception& e){self->error=e.what();}
        catch(...){self->error="Window error";}
        PostQuitMessage(1);return 0;
    }
    void run(){
        WNDCLASSEXW wc{};wc.cbSize=sizeof(wc);wc.style=CS_DBLCLKS;
        wc.lpfnWndProc=&Review::trampoline;wc.lpszClassName=L"BreakwaterIIStage";
        wc.hInstance=GetModuleHandleW(nullptr);wc.hCursor=LoadCursor(nullptr,IDC_ARROW);
        wc.hIcon=LoadIconW(wc.hInstance,MAKEINTRESOURCEW(101));
        wc.hIconSm=(HICON)LoadImageW(wc.hInstance,MAKEINTRESOURCEW(101),IMAGE_ICON,GetSystemMetrics(SM_CXSMICON),GetSystemMetrics(SM_CYSMICON),LR_SHARED);
        if(!RegisterClassExW(&wc))throw std::runtime_error("Window registration failed");
        RECT area{};SystemParametersInfoW(SPI_GETWORKAREA,0,&area,0);
        int ww=std::max(860L,std::min(1510L,area.right-area.left-80));
        int hh=std::max(550L,std::min(LONG(ww*17/40+236),area.bottom-area.top-70));
        HWND app=CreateWindowExW(0,wc.lpszClassName,L"Breakwater II    |    Flottenraum",
            WS_OVERLAPPEDWINDOW,(area.right+area.left-ww)/2,(area.top+area.bottom-hh)/2,
            ww,hh,nullptr,nullptr,wc.hInstance,this);
        if(!app)throw std::runtime_error("Window creation failed");
        BOOL dark=TRUE;DwmSetWindowAttribute(app,20,&dark,sizeof(dark));
        ShowWindow(app,SW_SHOWNORMAL);
        MSG msg{};
        bool busy=true;
        while(busy){
            while(PeekMessageW(&msg,nullptr,0,0,PM_REMOVE)){
                if(msg.message==WM_QUIT){busy=false;break;}
                TranslateMessage(&msg);DispatchMessageW(&msg);
            }
            if(!busy)break;
            if(IsIconic(app)){WaitMessage();continue;}
            tick();
            if(paint){InvalidateRect(app,nullptr,FALSE);UpdateWindow(app);}
            if(!playing&&!again&&(finalPass||drag))WaitMessage();else Sleep(2);
        }
        if(IsWindow(app))DestroyWindow(app);
        if(!error.empty())throw std::runtime_error(error);
    }
};
}
int desktop10(DeskCallback10 call,int cam,int width,const char* proof,int rayChoice){
    SetProcessDPIAware();
    wr10::GDIGuard gd;
    wr10::Review viewer(call,cam,width,rayChoice);
    if(proof)viewer.exercise(std::filesystem::path(proof));
    else viewer.run();
    return 0;
}

