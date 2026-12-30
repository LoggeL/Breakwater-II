// Breakwater II. Native camera review for the autonomous stage.
// ARC Objective-C++, no network, default mute. Frame index in the UI is global.
#import <AppKit/AppKit.h>
#import <AVFoundation/AVFoundation.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#include "Metal10.hpp"
#include <atomic>
#include <optional>
using namespace ll;

namespace style {
static NSColor* rgb(uint32_t c,double alpha=1){
    return [NSColor colorWithSRGBRed:((c>>16)&255)/255. green:((c>>8)&255)/255. blue:(c&255)/255. alpha:alpha];
}
static constexpr uint32_t ground=0x12161a,base=0x0b0e11,divider=0x2a3036,soft=0x848e98,muted=0xb3bbc3,ink=0xf5f6f7,
    active=0xf8b560,over=0x272d33,small=0x1d2329;
static NSRect R(double x,double y,double w,double h){return NSMakeRect(x,y,w,h);}
static void fill(NSRect r,uint32_t c,double a=1,double radius=0){
    [rgb(c,a) setFill];
    if(radius>0)[[NSBezierPath bezierPathWithRoundedRect:r xRadius:radius yRadius:radius] fill];
    else NSRectFillUsingOperation(r,NSCompositingOperationSourceOver);
}
static void stroke(NSRect r,uint32_t c,float radius,double alpha=1){
    [rgb(c,alpha) setStroke];
    auto p=[NSBezierPath bezierPathWithRoundedRect:NSInsetRect(r,.5,.5) xRadius:radius yRadius:radius];p.lineWidth=1;[p stroke];
}
static NSFont* font(double size,double weight=NSFontWeightRegular,bool mono=false){
    return mono?[NSFont monospacedDigitSystemFontOfSize:size weight:weight]:[NSFont systemFontOfSize:size weight:weight];
}
static void label(NSString* title,NSRect r,double size,uint32_t color,double weight=NSFontWeightRegular,
         NSTextAlignment align=NSTextAlignmentLeft,bool mono=false,double tracking=0.){
    if(!title||r.size.width<1.)return;
    NSMutableParagraphStyle *ps=[NSMutableParagraphStyle new];ps.alignment=align;ps.lineBreakMode=NSLineBreakByTruncatingTail;
    auto f=font(size,weight,mono);
    NSDictionary* info=@{NSFontAttributeName:f,NSForegroundColorAttributeName:rgb(color),NSParagraphStyleAttributeName:ps,NSKernAttributeName:@(tracking)};
    double h=ceil([title sizeWithAttributes:info].height);
    r.origin.y+=round((r.size.height-h)*.5);
    r.size.height=h+1;
    [title drawInRect:r withAttributes:info];
}
static NSImage* symbol(NSString* title,double size,uint32_t color){
    auto f=[NSImage imageWithSystemSymbolName:title accessibilityDescription:title];
    if(!f)return nil;
    auto cfg=[NSImageSymbolConfiguration configurationWithPointSize:size weight:NSFontWeightMedium];
    cfg=[cfg configurationByApplyingConfiguration:[NSImageSymbolConfiguration configurationWithHierarchicalColor:rgb(color)]];
    NSImage* a=[f imageWithSymbolConfiguration:cfg];
    return a;
}
static void icon(NSString* title,NSRect r,double size,uint32_t color){
    auto a=symbol(title,size,color);
    if(!a)return;
    NSSize s=a.size;
    NSRect q=R(round(NSMidX(r)-s.width/2),round(NSMidY(r)-s.height/2),s.width,s.height);
    [a drawInRect:q fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1 respectFlipped:YES hints:nil];
}
static void picture(NSImage* img,NSRect r,bool crop=false,float opacity=1){
    if(!img)return;
    NSSize s=img.size;
    NSRect a=NSZeroRect;
    if(crop&&s.width>0&&s.height>0){
        double scale=std::max(r.size.width/s.width,r.size.height/s.height);
        NSSize n=NSMakeSize(r.size.width/scale,r.size.height/scale);
        a=R((s.width-n.width)/2,(s.height-n.height)/2,n.width,n.height);
    }
    [img drawInRect:r fromRect:a operation:NSCompositingOperationSourceOver fraction:opacity respectFlipped:YES hints:nil];
}
static NSString* tc(int f){
    int n=std::max(0,f);
    return [NSString stringWithFormat:@"%02d:%02d:%02d",n/1440,(n/24)%60,n%24];
}
static void clip(NSRect r,double round){[[NSBezierPath bezierPathWithRoundedRect:r xRadius:round yRadius:round] addClip];}
static NSImage* frameImg(NSData* b,int w,int h){
    CGDataProviderRef data=CGDataProviderCreateWithCFData((__bridge CFDataRef)b);
    CGColorSpaceRef space=CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGImageRef ref=CGImageCreate(w,h,8,32,w*4,space,CGBitmapInfo(kCGImageAlphaNoneSkipFirst)|kCGBitmapByteOrder32Little,
        data,nullptr,true,kCGRenderingIntentDefault);
    NSImage *out=[[NSImage alloc] initWithCGImage:ref size:NSMakeSize(w,h)];
    CGImageRelease(ref);CGColorSpaceRelease(space);CGDataProviderRelease(data);return out;
}
static double now(){return [[NSProcessInfo processInfo]systemUptime];}
static NSImage* readimage(NSString *file){return [[NSImage alloc] initWithContentsOfFile:file];}
static NSString *audioName(int i){return i==1?@"Effekte":i==2?@"Filmmix":@"Ton aus";}
static NSArray* speeds(){return @[@.25,@.5,@1.,@2.];}
static NSString *speedLabel(int i){return @[@"0,25×",@"0,5×",@"1×",@"2×"][i];}
static constexpr int resolution[]={1280,1920,2560,1920};
static bool canTrace10(){id<MTLDevice> renderer=MTLCreateSystemDefaultDevice();return renderer&&[renderer supportsRaytracing];}
static NSString *qualityLabel(int i){return @[@"1.280 × 544",@"1.920 × 816",@"2.560 × 1.088",@"1.920  ·  RT"][i];}
}
using namespace style;
namespace {
enum Zone{Znone=0,Zphoto,Zcamera,Zquality,Zhelp,Zsave,Ztime,ZstepL,ZstepR,Zprev,Znext,Zplay,Zsound,Zspeed,Zloop,Zreset,Zmenu,Zfull,Zbook,Zhide,Ztrack,Ztitle,Zdual,Zexchange,ZfirstCamera=100};
struct Hotspot{int key; NSRect r;};
struct ShotState {int angle=0,frame=0,quality=1;bool compare=false; float yaw=0,pitch=0,zoom=1;float3 shift{};};
bool useCulling10=true;
struct Preview {
    std::unique_ptr<Metal10> model;
    int quality=-1;std::string mode;
    void ensureModel(int q,const fs::path& home,std::string scene){
        if(!model || quality!=q || mode!=scene){
            model.reset();
            Set10 o;o.home=home;o.shot=scene;o.width=resolution[q];o.soft=q==0?2048:q==1?3072:4096;o.samples=q==3?12:9;o.march=27;
            o.rayMode=q==3?4:0;
            o.cull=useCulling10;
            model=std::make_unique<Metal10>(o);
            quality=q;mode=scene;
        }
    }
    NSData* get(ShotState s,const fs::path& home,bool fine,double* time){
        bool fleet=s.angle<14||s.angle>=16;
        ensureModel(s.quality,home,fleet?"fleet":s.angle==14?"underwing":"junction");
        Set10 &o=model->opt;
        o.camera=fleet?s.angle:0;o.panInView=true;
        o.yaw=s.yaw;o.pitch=s.pitch;o.zoom=s.zoom;o.offset=s.shift;
        o.samples=fine?(s.quality==0?4:s.quality==1?6:s.quality==3?12:9):1;
        o.march=fine?(s.quality==3?36:28):s.quality==0?12:18;
        // Playback remains responsive. The same pose is refined when paused.
        o.traceThisExposure=fine;
        int local=fleet?s.frame+1:s.frame-(s.angle==14?96:309)+1;
        auto metrics=model->draw(local);
        *time=metrics.gpu;
        return [NSData dataWithBytes:model->pixels() length:model->W()*model->H()*4];
    }
};
}

@interface Bridge : NSView <NSWindowDelegate> {
    NSString *_dataRoot;
    NSArray *_angles,*_chapters;
    NSMutableArray *_strips,*_posters;
    NSDictionary *_doc;
    NSImage *_frame,*_inset;
    ShotState _desired,_shown;
    BOOL _queuedPhoto;
    BOOL _active,_busy,_repeat,_help,_chooser,_bare,_fine,_hasImage,_resume,_keyMode;
    int _trackFirst,_sound,_speed,_hot,_held,_hoverFrame,_generation;
    double _start,_startFrame,_renderTime,_latestScroll;
    NSPoint _drag,_pointer;
    ShotState _initial;
    std::vector<Hotspot> _buttons;
    std::shared_ptr<Preview> _backend,_wideAngle;
    NSTimer *_timer;
    NSTrackingArea *_tracking;
    AVAudioPlayer *_track;
    NSString *_lastError;
    dispatch_queue_t _work;
}
-(instancetype)initWithRoot:(NSString*)root;
-(void)refreshFrame;
-(void)snapshot:(NSString*)folder;
-(void)keys:(NSEvent*)e;
-(void)jump:(int)angle;
-(void)setPlaying:(BOOL)value;
-(void)saveFrame:(id)sender;
@end
@implementation Bridge
-(instancetype)initWithRoot:(NSString*)root{
    if((self=[super initWithFrame:R(0,0,1320,784)])){
        _dataRoot=root;
        auto path=[root stringByAppendingPathComponent:@"dailies/show.json"];
        _doc=[NSJSONSerialization JSONObjectWithData:[NSData dataWithContentsOfFile:path] options:0 error:nil];
        _angles=_doc[@"labels"];_chapters=_doc[@"cuts"];
        if(_angles.count!=19||_chapters.count!=36||[_doc[@"chapters"] count]!=38)return nil;
        _strips=[NSMutableArray array];_posters=[NSMutableArray array];
        for(NSDictionary *row in _angles){
            NSString *file=[root stringByAppendingPathComponent:[NSString stringWithFormat:@"dailies/%@",row[@"key"]]];
            [_strips addObject:readimage([file stringByAppendingString:@".jpg"])?:[NSImage new]];
            [_posters addObject:readimage([file stringByAppendingString:@"-angle.jpg"])?:[NSImage new]];
        }
        _desired.angle=17;_shown.frame=-1;_hoverFrame=-1;_speed=2;
        _backend=std::make_shared<Preview>();_wideAngle=std::make_shared<Preview>();
        _work=dispatch_queue_create("dev.breakwater.viewer",DISPATCH_QUEUE_SERIAL);
        self.autoresizingMask=NSViewWidthSizable|NSViewHeightSizable;
        self.wantsLayer=YES;
    }return self;
}
-(BOOL)isFlipped{return YES;}
-(BOOL)isOpaque{return YES;}
-(BOOL)acceptsFirstResponder{return YES;}
-(int)first{return [_angles[_desired.angle][@"first"] intValue];}
-(int)last{return [_angles[_desired.angle][@"last"] intValue];}
-(int)section{
    int k=0;
    for(NSDictionary *chapter in _chapters){
        if([chapter[@"last"] intValue]>=_desired.frame)break;
        k++;
    }
    return std::min(k,int(_chapters.count)-1);
}
-(NSRect)screenRect{
    double w=NSWidth(self.bounds),h=NSHeight(self.bounds);
    double top=_bare?0:54,bottom=_bare?0:155;
    double vw=std::min(w,(h-top-bottom)*40./17.);
    return R(round((w-vw)/2),round(top+(h-top-bottom-vw*17./40.)/2),round(vw),round(vw*17./40.));
}
-(void)updateTrackingAreas{
    if(_tracking)[self removeTrackingArea:_tracking];
    _tracking=[[NSTrackingArea alloc]initWithRect:NSZeroRect options:NSTrackingMouseMoved|NSTrackingMouseEnteredAndExited|NSTrackingActiveInKeyWindow|NSTrackingInVisibleRect owner:self userInfo:nil];
    [self addTrackingArea:_tracking];[super updateTrackingAreas];
}
-(int)zone:(NSPoint)p{
    for(auto j=_buttons.rbegin();j!=_buttons.rend();++j)if(NSPointInRect(p,j->r))return j->key;
    return Znone;
}
-(NSRect)where:(int)k{
    for(auto x:_buttons)if(x.key==k)return x.r;
    return NSZeroRect;
}
-(BOOL)button:(int)k bounds:(NSRect)r{
    _buttons.push_back({k,r});
    return _hot==k||_held==k;
}
-(void)tool:(int)k glyph:(NSString*)glyph area:(NSRect)r scale:(double)scale active:(BOOL)on{
    BOOL over0=[self button:k bounds:r];
    if(over0||on)fill(r,on?active:over,on?.14f:1,6);
    icon(glyph,r,scale,on?active:(over0?ink:muted));
}
-(void)renderHeader{
    double w=NSWidth(self.bounds);
    fill(R(0,0,w,54),ground);fill(R(0,53,w,1),divider);
    NSRect pick=R(18,9,242,35);
    NSDictionary *selected=_angles[_desired.angle];
    BOOL on=[self button:Zcamera bounds:pick];
    fill(pick,on?over:small,1,7);stroke(pick,on?soft:divider,7);
    NSRect chip=R(26,15,23,23);
    fill(chip,active,1,5);
    label(selected[@"key"],chip,13,ground,NSFontWeightBold,NSTextAlignmentCenter);
    label(selected[@"name"],R(59,10,168,33),14,ink,NSFontWeightMedium);
    icon(@"chevron.down",R(226,13,24,27),11,muted);
    [self tool:Zbook glyph:@"square.grid.2x2" area:R(269,10,34,33) scale:16 active:_chooser];
    [self tool:Zdual glyph:@"pip" area:R(309,10,34,33) scale:17 active:_desired.compare];
    if(w>1010){
        double mid=w*.5;
        label(@"BREAKWATER",R(mid-94,5,170,44),14,ink,NSFontWeightSemibold,NSTextAlignmentCenter,false,3.8);
        fill(R(mid+73,19,3,15),active,1,1);fill(R(mid+80,19,3,15),active,1,1);
    }
    auto quality=R(w-305,10,135,33);
    if([self button:Zquality bounds:quality])fill(quality,over,1,6);
    label(qualityLabel(_desired.quality),R(quality.origin.x,10,110,33),13,muted,NSFontWeightMedium,NSTextAlignmentCenter,true);
    icon(@"chevron.down",R(w-202,10,25,33),10,muted);
    fill(R(w-161,16,1,21),divider);
    [self tool:Zreset glyph:@"scope" area:R(w-152,10,31,33) scale:17 active:_desired.yaw!=0||_desired.pitch!=0||_desired.zoom!=1||simd_length(_desired.shift)>0];
    [self tool:Zsave glyph:@"camera" area:R(w-117,10,31,33) scale:16 active:NO];
    [self tool:Zhelp glyph:@"questionmark.circle" area:R(w-82,10,31,33) scale:16 active:_help];
    [self tool:Zfull glyph:@"arrow.up.left.and.arrow.down.right" area:R(w-47,10,31,33) scale:14 active:NO];
}
-(NSRect)trackBounds{return R(22,NSHeight(self.bounds)-86,NSWidth(self.bounds)-44,48);}
-(int)frameFor:(double)x{
    auto r=[self trackBounds];
    double s=std::clamp((x-r.origin.x)/r.size.width,0.,1.);
    return [self first]+int(lround(s*([self last]-[self first])));
}
-(void)controls{
    double w=NSWidth(self.bounds),h=NSHeight(self.bounds),y=h-155,c=round(w/2);
    fill(R(0,y,w,155),ground);fill(R(0,y,w,1),divider);
    auto l=[self first],r=[self last];int at=_desired.frame;
    label(tc(at),R(22,y+6,115,41),21,ink,NSFontWeightMedium,NSTextAlignmentLeft,true,.33);
    label([NSString stringWithFormat:@"/  %@",tc(r)],R(133,y+7,93,41),13,soft,NSFontWeightMedium,NSTextAlignmentLeft,true);
    [self tool:Zprev glyph:@"backward.end.fill" area:R(c-120,y+9,35,35) scale:14 active:NO];
    [self tool:ZstepL glyph:@"backward.frame.fill" area:R(c-76,y+9,35,35) scale:15 active:NO];
    auto p=R(c-20,y+7,40,40);
    BOOL hovered=[self button:Zplay bounds:p];
    fill(p,hovered?0xffcd83:active,1,20);
    icon(_active?@"pause.fill":@"play.fill",NSOffsetRect(p,_active?0:1,0),17,ground);
    [self tool:ZstepR glyph:@"forward.frame.fill" area:R(c+41,y+9,35,35) scale:15 active:NO];
    [self tool:Znext glyph:@"forward.end.fill" area:R(c+85,y+9,35,35) scale:14 active:NO];
    auto speed=R(w-227,y+10,56,33);
    if([self button:Zspeed bounds:speed])fill(speed,over,1,5);
    label(speedLabel(_speed),speed,14,_speed==2?muted:active,NSFontWeightMedium,NSTextAlignmentCenter,true);
    [self tool:Zloop glyph:@"repeat" area:R(w-169,y+10,34,33) scale:17 active:_repeat];
    auto sound=R(w-128,y+10,108,33);
    if([self button:Zsound bounds:sound])fill(sound,over,1,5);
    icon(_sound?@"speaker.wave.2.fill":@"speaker.slash",R(w-124,y+9,26,35),15,_sound?active:muted);
    label(audioName(_sound),R(w-90,y+10,68,33),13,_sound?ink:muted,NSFontWeightMedium);
    NSRect rail=[self trackBounds];double rx=rail.origin.x,ry=rail.origin.y,width=NSWidth(rail);
    [self button:Ztrack bounds:NSInsetRect(rail,0,-12)];
    auto getX=[&](int f){return round(rx+(f-l)*width/double(r-l));};
    [NSGraphicsContext saveGraphicsState];clip(rail,6);
    picture(_strips[_desired.angle],rail,false,.84f);
    fill(rail,base,.12);
    for(NSDictionary *row in _chapters){
        int frame=[row[@"first"] intValue];if(frame<=l||frame>=r)continue;
        fill(R(getX(frame),ry,1,NSHeight(rail)),base,.86);
    }
    [NSGraphicsContext restoreGraphicsState];
    stroke(rail,divider,6,.83f);
    for(int k=0;k<=180;k++){
        double x=rx+width*(k/180.);
        bool longTick=k%10==0;
        fill(R(round(x),ry-(longTick?9:5),1,longTick?7:3),longTick?soft:0x434d58);
    }
    double tx=getX(at);
    fill(R(tx-1,ry-9,2,NSHeight(rail)+14),active);
    fill(R(tx-4,ry-12,8,5),active,1,1.5);
    if(_hot==Ztrack&&_hoverFrame>=l&&_hoverFrame<=r){
        double x=getX(_hoverFrame),left=std::clamp(x-44.,7.,w-96.);
        fill(R(x,ry-4,1,52),ink,.89);
        fill(R(left,ry-32,88,23),0x333b45,1,6);
        label(tc(_hoverFrame),R(left,ry-32,88,23),12,ink,NSFontWeightMedium,NSTextAlignmentCenter,true);
    }
    int j=[self section];
    NSRect chapter=R(16,h-33,280,29);
    if([self button:Zmenu bounds:chapter])fill(chapter,over,1,5);
    label([NSString stringWithFormat:@"%02d",j+1],R(23,h-33,25,29),12,active,NSFontWeightSemibold,NSTextAlignmentLeft,true);
    label(_chapters[j][@"label"],R(51,h-33,211,29),13,muted,NSFontWeightRegular);
    icon(@"chevron.down",R(263,h-33,23,29),10,soft);
    NSString *status=[NSString stringWithFormat:@"Bild %d    ·    24 fps",at+1];
    if(_renderTime>0 && w>980)status=[status stringByAppendingFormat:@"    ·    %.1f ms GPU",_renderTime];
    label(status,R(w-338,h-33,316,29),12,soft,NSFontWeightRegular,NSTextAlignmentRight,true);
    if(w>1080)label(@"Ziehen zum Schwenken    ·    Scrollen zum Zoomen",R(c-188,h-33,376,29),12,soft,NSFontWeightRegular,NSTextAlignmentCenter);
}

-(void)gallery{
    double w=NSWidth(self.bounds),h=NSHeight(self.bounds);
    fill(self.bounds,0x020407,.8);
    double CW=std::min({(w-112)/4.,(h-263.)/4.*40/17,325.});
    double ch=round(CW*17/40),pw=CW*4+77,ph=4*ch+230,x=round((w-pw)*.5),y=round((h-ph)*.5);
    NSRect panel=R(x,y,pw,ph);
    fill(panel,ground,1,16);stroke(panel,divider,16);
    label(@"Kamerawahl",R(x+21,y+9,189,34),18,ink,NSFontWeightSemibold);
    label(@"A bis Q   ·   S Filmschnitt   ·   U Am Geschütz",R(x+201,y+10,pw-262,34),12,soft,NSFontWeightMedium,NSTextAlignmentRight);
    [self tool:Zbook glyph:@"xmark" area:R(x+pw-48,y+11,30,30) scale:13 active:NO];
    for(int k=0;k<16;++k){
        double xx=x+19+(CW+13)*(k%4),yy=y+52+(ch+25)*(k/4);
        NSDictionary *s=_angles[k];
        auto area=R(xx,yy,CW,ch);bool cur=k==_desired.angle;
        BOOL hover=[self button:ZfirstCamera+k bounds:R(xx,yy,CW,ch+22)];
        [NSGraphicsContext saveGraphicsState];
        clip(area,7);picture(_posters[k],area,true,hover?1.f:.92f);
        [NSGraphicsContext restoreGraphicsState];
        if(cur||hover)stroke(NSInsetRect(area,-1,-1),cur?active:muted,8);
        auto chip=R(xx+7,yy+7,21,21);
        fill(chip,cur?active:base,cur?1:.8,5);
        label(s[@"key"],chip,12,cur?ground:ink,NSFontWeightBold,NSTextAlignmentCenter);
        BOOL narrow=CW<204;
        label(s[@"name"],R(xx+2,yy+ch+1,CW-(narrow?4:68),20),12,cur?active:ink,NSFontWeightMedium);
        NSString *stamp=tc([s[@"first"] intValue]);
        if(narrow){
            NSRect tile=R(xx+CW-74,yy+7,67,20);
            fill(tile,base,.83,5);
            label(stamp,tile,11,ink,NSFontWeightMedium,NSTextAlignmentCenter,true);
        }else label(stamp,R(xx+CW-70,yy+ch+1,68,20),11,soft,NSFontWeightMedium,NSTextAlignmentRight,true);
    }
    double span=(pw-64)/3.;
    for(int i=0;i<3;++i){
        int k=16+i;
        double xx=x+19+i*(span+13);
        NSRect longRow=R(xx,y+ph-76,span,57);
        BOOL hq=[self button:ZfirstCamera+k bounds:longRow];bool cur=_desired.angle==k;
        fill(longRow,hq?over:small,1,7);stroke(longRow,cur?active:hq?soft:divider,7);
        auto box=R(xx+10,NSMinY(longRow)+16,25,25);fill(box,cur?active:base,1,5);
        label(_angles[k][@"key"],box,13,cur?base:ink,NSFontWeightBold,NSTextAlignmentCenter);
        label(_angles[k][@"name"],R(xx+45,NSMinY(longRow)+5,150,25),13,cur?active:ink,NSFontWeightSemibold);
        NSString *duration=@[@"00:57:00  ·  36,96 s",@"Gesamte Szene  ·  2:43",@"00:36:22  ·  59,46 s"][i];
        label(duration,R(xx+45,NSMinY(longRow)+25,153,25),12,soft,NSFontWeightMedium,NSTextAlignmentLeft,true);
        if(span<266)continue;
        NSRect strip=R(xx+200,NSMinY(longRow)+7,span-210,43);
        [NSGraphicsContext saveGraphicsState];clip(strip,4);
        picture(_strips[k],strip,true,.96);[NSGraphicsContext restoreGraphicsState];
    }
}
-(void)instructions{
    double w=NSWidth(self.bounds),h=NSHeight(self.bounds);
    fill(self.bounds,0x020407,.73);
    double pw=546,ph=508,x=round((w-pw)*.5),y=round((h-ph)*.5);
    auto area=R(x,y,pw,ph);fill(area,ground,1,16);stroke(area,divider,16);
    label(@"Im Flottenraum",R(x+26,y+16,pw-90,32),21,ink,NSFontWeightSemibold);
    [self tool:Zhelp glyph:@"xmark" area:R(x+pw-52,y+15,31,31) scale:13 active:NO];
    label(@"Die Szene wird auf diesem Mac live in 3D gerendert.",R(x+26,y+47,pw-50,25),14,muted);
    NSArray *rows=@[
        @[@"Leertaste",@"Wiedergabe starten oder pausieren"],@[@"←   →",@"Ein Bild zurück oder vor"],
        @[@"⇧  ←   →",@"Zum nächsten oder vorigen Schnitt"],@[@"A   B   ·   S",@"Zwei Plansequenzen oder der Filmschnitt"],
        @[@"C bis N   ·   Q   U",@"Nahaufnahmen, Bruchstück und Geschütz"],@[@"O   P",@"Detailstudien der beiden Schiffe"],
        @[@"1   2   3   4   5",@"Korvette, Hangar, Turm, Aufprall, Abtauchen"],
        @[@"6   7",@"Lauf am Geländer oder Sturz über die Bordkante"],
        @[@"T   ·   X",@"Zweite Ansicht einblenden oder Kamerawahl öffnen"],
        @[@"Ziehen   ·   Scrollen",@"Schwenken und die Brennweite ändern"],@[@"⇧  Ziehen",@"Die Kamera seitlich oder nach oben versetzen"],
        @[@"R   ·   Doppelklick",@"Zum Kamerapfad zurückkehren"],@[@"V",@"Bedienelemente ein- oder ausblenden"],
        @[@"⌘  S",@"Aktuelles Bild als PNG speichern"],@[@"?   ·   esc",@"Hilfe öffnen oder schließen"]];
    int n=0;
    for(NSArray *row in rows){
        double yy=y+85+n++*25;
        fill(R(x+26,yy-1,pw-52,1),divider,.7);
        label(row[0],R(x+26,yy,141,28),12,active,NSFontWeightMedium);
        label(row[1],R(x+175,yy,pw-205,28),13,ink);
    }
    label(@"Die Zeitleiste zeigt Minuten, Sekunden und Bilder bei 24 fps.",R(x+26,y+468,pw-52,31),12,soft);
}
-(void)drawRect:(NSRect)dirty{
    (void)dirty;
    _buttons.clear();
    fill(self.bounds,base);
    auto screen=[self screenRect];
    [self button:Zphoto bounds:screen];
    if(_hasImage){
        picture(_frame,screen);
        if(_shown.compare&&_inset&&_desired.compare){
            double ww=round(std::clamp(NSWidth(screen)*.277,265.,490.)),hh=round(ww*17/40);
            NSRect p=R(NSMaxX(screen)-ww-18,NSMaxY(screen)-hh-18,ww,hh);
            BOOL hover=[self button:Zexchange bounds:p];
            fill(NSInsetRect(p,-3,-3),base,.69,10);
            [NSGraphicsContext saveGraphicsState];clip(p,7);
            picture(_inset,p);
            int k=_shown.angle==0?1:0;
            NSString *str=[NSString stringWithFormat:@"%@   %@",_angles[k][@"key"],_angles[k][@"name"]];
            auto box=R(p.origin.x+7,p.origin.y+7,hover?161:132,23);
            fill(box,base,.78,5);
            label(hover?@"Groß anzeigen":str,NSInsetRect(box,7,0),12,ink,NSFontWeightMedium);
            if(hover)icon(@"arrow.up.left.and.arrow.down.right",R(NSMaxX(box)-28,NSMinY(box),26,23),12,muted);
            [NSGraphicsContext restoreGraphicsState];stroke(p,hover?active:soft,7,.81);
        }
    }else{
        picture(_posters[_desired.angle],screen,true,.28);
        fill(screen,base,.25);
    }
    if(!_hasImage||_lastError){
        if(_lastError){
            label(@"Szene konnte nicht geladen werden",R(20,NSMidY(screen)-35,NSWidth(self.bounds)-40,34),20,ink,NSFontWeightSemibold,NSTextAlignmentCenter);
            label(_lastError,R(40,NSMidY(screen)+9,NSWidth(self.bounds)-80,22),13,muted,NSFontWeightRegular,NSTextAlignmentCenter);
        }else{
            label(@"Lade 3D-Szene …",R(30,NSMidY(screen)-20,NSWidth(self.bounds)-60,40),17,ink,NSFontWeightMedium,NSTextAlignmentCenter);
        }
    }
    if(!_bare){[self renderHeader];[self controls];}
    if(_chooser||_help){
        _buttons.clear();
        if(_chooser)[self gallery];else [self instructions];
    }
}
-(void)userInput{
    _lastError=nil;
    [self setNeedsDisplay:YES];
    [self refreshFrame];
}
-(void)refreshFrame{
    if(_busy||_lastError)return;
    BOOL fine=!(_active||_held==Ztrack||_held==Zphoto||now()-_latestScroll<.15);
    ShotState s=_desired,t=_shown;
    BOOL same=_hasImage&&s.frame==t.frame&&s.angle==t.angle&&s.quality==t.quality&&s.compare==t.compare&&
        s.yaw==t.yaw&&s.pitch==t.pitch&&s.zoom==t.zoom&&simd_length_squared(s.shift-t.shift)<1.e-10f;
    if(same&&(_fine||!fine)){
        if(_queuedPhoto&&_fine&&fine){
            _queuedPhoto=NO;
            [self saveFrame:nil];
        }
        return;
    }
    _busy=YES;
    auto render=_backend;
    auto wide=(s.angle<14||s.angle>=16)?_backend:_wideAngle;
    int serial=_generation;
    NSString *root=_dataRoot;
    __weak Bridge *weakSelf=self;
    dispatch_async(_work,^{
        @autoreleasepool {
            NSData *pixels=nil,*inset=nil;double ms=0;NSString* error=nil;
            try{
                pixels=render->get(s,fs::path(root.fileSystemRepresentation),fine,&ms);
                if(s.compare){
                    double extra=0;
                    ShotState alt{};
                    alt.angle=s.angle==0?1:0;alt.frame=s.frame;alt.quality=(s.angle<14||s.angle>=16)?s.quality:0;
                    inset=wide->get(alt,fs::path(root.fileSystemRepresentation),false,&extra);
                    ms+=extra;
                }
            }catch(std::exception &problem){error=[NSString stringWithUTF8String:problem.what()];}
            dispatch_async(dispatch_get_main_queue(),^{
                Bridge *me=weakSelf;
                if(!me)return;
                me->_busy=NO;
                if(serial==me->_generation){
                    if(!pixels){
                        me->_queuedPhoto=NO;[me setPlaying:NO];me->_lastError=error?:@"Fehlende GPU-Bilddaten";
                    }else{
                        me->_frame=frameImg(pixels,resolution[s.quality],resolution[s.quality]*17/40);
                        int wi=resolution[(s.angle<14||s.angle>=16)?s.quality:0];
                        me->_inset=inset?frameImg(inset,wi,wi*17/40):nil;
                        me->_shown=s;me->_fine=fine;me->_hasImage=YES;me->_renderTime=ms;
                    }
                    [me setNeedsDisplay:YES];
                }
                [me refreshFrame];
            });
        }
    });
}
-(void)startTimer{
    if(_timer)return;
    __weak Bridge *ref=self;
    _timer=[NSTimer timerWithTimeInterval:1./60 repeats:YES block:^(NSTimer *t){
        Bridge *me=ref;
        if(!me){[t invalidate];return;}
        if(me->_active){
            int next=int(floor(me->_startFrame+(now()-me->_start)*24.*[speeds()[me->_speed] doubleValue]));
            int last=[me last];
            if(next>last){
                if(me->_repeat){
                    int first=[me first];
                    next=first+(next-first)%(last-first+1);
                    me->_desired.frame=next;
                    [me rebase];
                }else{next=last;[me setPlaying:NO];}
            }
            if(next!=me->_desired.frame){me->_desired.frame=next;[me setNeedsDisplay:YES];}
        }
        [me refreshFrame];
    }];
    _timer.tolerance=.002;
    [[NSRunLoop mainRunLoop]addTimer:_timer forMode:NSRunLoopCommonModes];
    [self refreshFrame];
}
-(void)rebase{
    _startFrame=_desired.frame;
    if(_track){
        [_track pause];_track.currentTime=std::max(0,_desired.frame-_trackFirst)/24.;
        _track.rate=[speeds()[_speed] floatValue];
        if(_active)[_track play];
    }
    _start=now();
}
-(void)audio:(int)k{
    [_track stop];_track=nil;_sound=0;_trackFirst=0;
    if(k){
        NSString *file=k==1?@"foley.wav":@"sound.wav";
        NSString *path=[[_dataRoot stringByAppendingPathComponent:@"audio"] stringByAppendingPathComponent:file];
        if(![[NSFileManager defaultManager]fileExistsAtPath:path])
            path=[[_dataRoot stringByAppendingPathComponent:@"../cache/rev10/single-c"] stringByAppendingPathComponent:file];
        if(k==1&&_desired.angle==18){
            NSString *local=[_dataRoot stringByAppendingPathComponent:@"audio/reelU.wav"];
            if([[NSFileManager defaultManager]fileExistsAtPath:local]){
                path=local;_trackFirst=886;
            }
        }
        NSError *err=nil;
        _track=[[AVAudioPlayer alloc]initWithContentsOfURL:[NSURL fileURLWithPath:path] error:&err];
        if(_track){
            _sound=k;_track.enableRate=YES;[_track prepareToPlay];[self rebase];
        }else if(err)[self presentError:err];
    }
    [self setNeedsDisplay:YES];
}
-(void)setPlaying:(BOOL)value{
    if(value&&_lastError)return;
    if(_active==value)return;
    if(value&&_desired.frame==[self last])_desired.frame=[self first];
    _active=value;
    if(value)[self rebase];else [_track pause];
    [self setNeedsDisplay:YES];
}
-(void)origin{
    _desired.yaw=0;_desired.pitch=0;_desired.zoom=1;_desired.shift=float3{};
}
-(void)jump:(int)angle{
    if(angle<0||angle>=19)return;
    _chooser=NO;_help=NO;
    BOOL change=angle!=_desired.angle;
    BOOL switchFX=(_sound==1&&change&&(angle==18||_desired.angle==18));
    _desired.angle=angle;
    _chapters=_doc[angle==17?@"cuts":@"chapters"];
    if(_desired.frame<[self first]||_desired.frame>[self last]||(!change&&angle>=2))_desired.frame=[self first];
    _generation++;_hasImage=NO;_latestScroll=now();
    [self origin];if(switchFX)[self audio:1];else [self rebase];[self userInput];
}
-(void)seek:(int)index{
    _desired.frame=std::clamp(index,[self first],[self last]);
    if(_active)[self rebase];
    [self userInput];
}
-(void)chapter:(int)k{
    k=std::clamp(k,0,int(_chapters.count)-1);
    int f=[_chapters[k][@"first"] intValue];
    if(f<[self first]||f>[self last]){
        _desired.frame=f;
        [self jump:0];
    }else [self seek:f];
}
-(void)step:(int)delta{
    [self setPlaying:NO];[self seek:_desired.frame+delta];
}
-(void)skip:(int)delta{
    int k=[self section];
    if(delta<0&&_desired.frame>[_chapters[k][@"first"] intValue]+2)delta=0;
    [self chapter:k+delta];
}


-(void)choice:(NSMenuItem*)item{
    int kind=(int)(item.tag/100),k=(int)(item.tag%100);
    if(kind==Zcamera)[self jump:k];
    else if(kind==Zmenu)[self chapter:k];
    else if(kind==Zquality){
        if(_desired.quality!=k){
            _generation++;_desired.quality=k;
            [self userInput];
        }
    }
    else if(kind==Zspeed){_speed=k;[self rebase];}
    else if(kind==Zsound)[self audio:k];
    [self setNeedsDisplay:YES];
}
-(void)popup:(int)zone{
    NSMenu *m=[[NSMenu alloc]initWithTitle:@"Ansicht"];
    m.autoenablesItems=NO;m.font=font(14);
    int count=zone==Zcamera?19:zone==Zmenu?int(_chapters.count):zone==Zspeed?4:zone==Zquality&&canTrace10()?4:3;
    int selected=zone==Zcamera?_desired.angle:zone==Zmenu?[self section]:zone==Zquality?_desired.quality:zone==Zsound?_sound:_speed;
    NSMenuItem *match=nil;
    for(int k=0;k<count;k++){
        if(zone==Zcamera&&(k==2||k==14||k==16))[m addItem:[NSMenuItem separatorItem]];
        NSString *title=nil;
        if(zone==Zmenu){
            NSDictionary *chapter=_chapters[k];
            title=[NSString stringWithFormat:@"%@     %@",tc([chapter[@"first"] intValue]),chapter[@"label"]];
        }else if(zone==Zcamera){
            NSDictionary *row=_angles[k];
            title=[NSString stringWithFormat:@"%@     %@",row[@"key"],row[@"name"]];
        }else if(zone==Zsound)title=audioName(k);
        else if(zone==Zquality)title=k==3?@"1.920 × 816     Raytracing bei Pause":qualityLabel(k);
        else title=speedLabel(k);
        auto item=[m addItemWithTitle:title action:@selector(choice:) keyEquivalent:@""];
        item.target=self;
        item.tag=zone*100+k;
        if(k==selected){item.state=NSControlStateValueOn;match=item;}
    }
    auto r=[self where:zone];
    [m popUpMenuPositioningItem:match atLocation:NSMakePoint(r.origin.x+6,r.origin.y+4) inView:self];
    _hot=Znone;
}
static NSData *pngImage(NSImage* image){
    if(!image)return nil;
    NSBitmapImageRep *src=[NSBitmapImageRep imageRepWithData:[image TIFFRepresentation]];
    return [src representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
}
-(void)saveFrame:(id)sender{
    (void)sender;
    if(!_hasImage||_lastError)return;
    [self setPlaying:NO];
    if(_busy||!_fine||_shown.quality!=_desired.quality||_shown.frame!=_desired.frame||_shown.angle!=_desired.angle){
        _queuedPhoto=YES;
        [self refreshFrame];return;
    }
    ShotState s=_shown;
    NSImage *photo=_frame;
    NSSavePanel *panel=NSSavePanel.savePanel;
    panel.title=@"Bild speichern";
    panel.allowedContentTypes=@[UTTypePNG];
    panel.canCreateDirectories=YES;
    panel.nameFieldStringValue=[NSString stringWithFormat:@"Breakwater II - %@ %04d.png",_angles[s.angle][@"name"],s.frame+1];
    [panel beginSheetModalForWindow:self.window completionHandler:^(NSModalResponse result){
        if(result==NSModalResponseOK){
            NSData *png=pngImage(photo);NSError *err=nil;
            if(![png writeToURL:panel.URL options:NSDataWritingAtomic error:&err]&&err)[self presentError:err];
        }
    }];
}
-(void)activate:(int)k{
    if(k>=ZfirstCamera){[self jump:k-ZfirstCamera];return;}
    if(k==Zbook||k==Zhelp){
        if(k==Zbook){_help=NO;_chooser=!_chooser;}
        else{_chooser=NO;_help=!_help;}
        if(_help||_chooser)[self setPlaying:NO];
    }else if(_chooser||_help){_help=NO;_chooser=NO;}
    else switch(k){
        case Zcamera:case Zquality:case Zsound:case Zspeed:case Zmenu:[self popup:k];break;
        case Zprev:[self skip:-1];break;
        case Znext:[self skip:1];break;
        case ZstepL:[self step:-1];break;
        case ZstepR:[self step:1];break;
        case Zplay:[self setPlaying:!_active];break;
        case Zloop:_repeat=!_repeat;break;
        case Zreset:[self origin];[self userInput];break;
        case Zsave:[self saveFrame:nil];break;
        case Zfull:[self.window toggleFullScreen:nil];break;
        case Zhide:_bare=!_bare;break;
        case Zdual:_desired.compare=!_desired.compare;[self userInput];break;
        case Zexchange:[self jump:_desired.angle==0?1:0];break;
        default:break;
    }
    [self setNeedsDisplay:YES];
}
-(void)mouseExited:(NSEvent*)e{_hot=Znone;_hoverFrame=-1;[self setNeedsDisplay:YES];}
-(void)mouseMoved:(NSEvent*)e{
    _pointer=[self convertPoint:e.locationInWindow fromView:nil];
    int k=[self zone:_pointer];
    _hoverFrame=k==Ztrack?[self frameFor:_pointer.x]:-1;
    if(k!=_hot||k==Ztrack){_hot=k;[self setNeedsDisplay:YES];}
}
-(void)mouseDown:(NSEvent*)e{
    [self.window makeFirstResponder:self];
    _drag=[self convertPoint:e.locationInWindow fromView:nil];
    _held=[self zone:_drag];_initial=_desired;
    if(_held==Ztrack){
        _resume=_active;
        [self setPlaying:NO];[self seek:[self frameFor:_drag.x]];
    }
    if(_held==Zphoto&&e.clickCount==2){[self origin];_initial=_desired;[self userInput];}
    if(_held==Zphoto)[[NSCursor closedHandCursor]push];
    [self setNeedsDisplay:YES];
}
-(void)mouseDragged:(NSEvent*)e{
    NSPoint point=[self convertPoint:e.locationInWindow fromView:nil];
    if(_held==Ztrack){
        _hoverFrame=[self frameFor:point.x];[self seek:_hoverFrame];
    }
    if(_held==Zphoto){
        float unit0=1.f/float(NSWidth([self screenRect]));
        float dx=(point.x-_drag.x)*unit0,dy=(point.y-_drag.y)*unit0;
        if(e.modifierFlags&NSEventModifierFlagShift){
            float d=_desired.angle==9||_desired.angle==10?.08f:_desired.angle==8?.94f:_desired.angle<2?2.2f:.41f;
            _desired.shift=_initial.shift+float3{-dx,dy,0}*(d*630.f/_desired.zoom);
        }else{
            _desired.yaw=std::clamp(_initial.yaw-dx*1.14f/_initial.zoom,-3.3f,3.3f);
            _desired.pitch=std::clamp(_initial.pitch+dy*1.14f/_initial.zoom,-2.4f,2.4f);
        }
        [self userInput];
    }
}
-(void)mouseUp:(NSEvent*)e{
    auto pt=[self convertPoint:e.locationInWindow fromView:nil];
    int held=_held;_held=Znone;
    if(held==Zphoto)[NSCursor pop];
    else if(held==Ztrack){if(_resume)[self setPlaying:YES];_resume=NO;}
    else if(held==[self zone:pt])[self activate:held];
    [self setNeedsDisplay:YES];[self refreshFrame];
}
-(void)scrollWheel:(NSEvent*)e{
    auto p=[self convertPoint:e.locationInWindow fromView:nil];
    if(_chooser||_help)return;
    float dy=e.scrollingDeltaY;
    if([self zone:p]==Ztrack){
        if(!e.momentumPhase)[self step:int(lround(dy))];
    }else if(NSPointInRect(p,[self screenRect])){
        _desired.zoom=std::clamp(_desired.zoom*expf(dy*(e.hasPreciseScrollingDeltas?.004f:.074f)),.34f,6.f);
        _latestScroll=now();[self userInput];
    }
}
-(void)magnifyWithEvent:(NSEvent*)e{
    if(_chooser||_help)return;
    _desired.zoom=std::clamp(_desired.zoom*(1.f+(float)e.magnification),.34f,6.f);
    _latestScroll=now();[self userInput];
}
-(void)highlight:(int)k{
    static const int marks[]={691,1126,1734,2058,2659,954,1891};
    if(k<0||k>=int(std::size(marks)))return;
    [self setPlaying:NO];[self jump:(k<5?17:18)];[self seek:marks[k]];
}
-(void)keyDown:(NSEvent*)e{[self keys:e];}
-(void)keys:(NSEvent*)e{
    if(e.modifierFlags&(NSEventModifierFlagCommand|NSEventModifierFlagControl|NSEventModifierFlagOption)){[super keyDown:e];return;}
    BOOL shift=(e.modifierFlags&NSEventModifierFlagShift)!=0;
    NSString *s=e.charactersIgnoringModifiers.uppercaseString;
    if(e.keyCode==53){
        if(_help||_chooser){_help=_chooser=NO;}
        else if(_bare)_bare=NO;
        else if(self.window.styleMask&NSWindowStyleMaskFullScreen)[self.window toggleFullScreen:nil];
        [self setNeedsDisplay:YES];return;
    }
    if([e.characters isEqualToString:@"?"]){[self activate:Zhelp];return;}
    if([s isEqualToString:@" "]){if(!e.isARepeat)[self activate:Zplay];return;}
    if(e.keyCode==123||e.keyCode==124){
        int d=e.keyCode==123?-1:1;
        if(shift)[self skip:d];else [self step:d];
        return;
    }
    if(e.keyCode==115){[self seek:[self first]];return;}
    if(e.keyCode==119){[self seek:[self last]];return;}
    if(e.isARepeat)return;
    if(s.length==1&&[s characterAtIndex:0]>='1'&&[s characterAtIndex:0]<='7'){
        [self highlight:int([s characterAtIndex:0]-'1')];return;
    }
    if([s isEqualToString:@"R"]){[self activate:Zreset];return;}
    if([s isEqualToString:@"S"]){[self jump:17];return;}
    if([s isEqualToString:@"U"]){[self jump:18];return;}
    if([s isEqualToString:@"T"]){[self activate:Zdual];return;}
    if([s isEqualToString:@"V"]){[self activate:Zhide];return;}
    if([s isEqualToString:@"X"]){[self activate:Zbook];return;}
    if(s.length==1){int k=[s characterAtIndex:0]-'A';if(k>=0&&k<17)[self jump:k];}
}
-(void)windowWillClose:(NSNotification*)note{
    [_timer invalidate];_timer=nil;[_track stop];
}


-(void)capture:(NSString*)name folder:(NSString*)dir{
    int w=NSWidth(self.bounds),h=NSHeight(self.bounds);
    NSBitmapImageRep *src=[[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:w pixelsHigh:h bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSCalibratedRGBColorSpace bytesPerRow:w*4 bitsPerPixel:32];
    [NSGraphicsContext saveGraphicsState];
    auto bitmap=[NSGraphicsContext graphicsContextWithBitmapImageRep:src];
    NSGraphicsContext.currentContext=[NSGraphicsContext graphicsContextWithCGContext:bitmap.CGContext flipped:YES];
    CGAffineTransform flip=CGAffineTransformMake(1,0,0,-1,0,h);
    CGContextConcatCTM(NSGraphicsContext.currentContext.CGContext,flip);
    [self drawRect:self.bounds];
    [NSGraphicsContext restoreGraphicsState];
    NSData *png=[src representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
    ensure([png writeToFile:[dir stringByAppendingPathComponent:name] atomically:YES],"PNG write failed");
}
-(void)waitForFrame{
    // Only the offline --proof harness waits synchronously. A cold library
    // and the first tiered acceleration build can outlast an ordinary seek.
    const double began=now(),until=began+600;
    double notice=began+10;
    [self refreshFrame];
    while(now()<until&&(!_hasImage||_busy||!_fine)&&!_lastError){
        if(now()>=notice){
            fprintf(stderr,"Waiting for angle %d frame %d, quality %d, busy %d, fine %d, %.1f s\n",
                  _desired.angle,_desired.frame+1,_desired.quality,int(_busy),int(_fine),now()-began);
            notice=now()+15;
        }
        @autoreleasepool {[[NSRunLoop currentRunLoop]runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.015]];}
        [self refreshFrame];
    }
    if(_lastError)throw std::runtime_error(std::string(_lastError.UTF8String));
    ensure(_hasImage&&_fine&&!_busy&&_desired.angle==_shown.angle&&_desired.frame==_shown.frame,"Final resolution did not arrive");
    if(now()-began>3.)fprintf(stderr,"Loaded angle %d frame %d in %.2f s\n",_desired.angle,_desired.frame+1,now()-began);
}
-(void)snapshot:(NSString*)folder{
    fs::create_directories(fs::path(folder.fileSystemRepresentation));
    int samples[]={410,1282,38,609,1106,1449,2643,3110,3770,652,1097,1617,1738,913,141,347,1820,1757,1892};
    [self setFrameSize:NSMakeSize(1320,770)];
    for(int k: {9,10,12,5,6,8,7,0,1,2,3,4,11,13,14,15,16,17,18}){
        @autoreleasepool{
            _desired.frame=samples[k]-1;
            [self jump:k];
            _latestScroll=0;
            [self waitForFrame];
            ensure(_frame.size.width==1920&&_frame.size.height==816,"Wrong image size");
            printf("%s %d %.3f ms\n",[_angles[k][@"name"] UTF8String],_shown.frame+1,_renderTime);
            [self capture:[NSString stringWithFormat:@"View%c.png",k==18?'U':k==17?'S':'A'+k] folder:folder];
            if(k==9){
                [self activate:Zbook];
                [self capture:@"Cameras.png" folder:folder];
                ensure([self zone:NSMakePoint(NSMidX([self where:ZfirstCamera+10]),NSMidY([self where:ZfirstCamera+10]))]==ZfirstCamera+10,"Gallery hit test");
                [self activate:Zhelp];[self capture:@"Help.png" folder:folder];[self activate:Zhelp];
            }
            if(k==12||k==9||k==14||k>=16){
                [self activate:Zdual];[self waitForFrame];
                ensure(_shown.compare&&_inset!=nil,"Second camera missing");
                [self capture:[NSString stringWithFormat:@"Both%c.png",k==18?'U':k==17?'S':'A'+k] folder:folder];
                [self activate:Zdual];[self waitForFrame];
            }
            if(k==0){
                [self setFrameSize:NSMakeSize(840,525)];[self capture:@"Small.png" folder:folder];
                ensure([self frameFor:0]==0&&[self frameFor:840]==3906,"End stops");
                [self activate:Zbook];[self capture:@"CamerasSmall.png" folder:folder];
                NSRect button=[self where:ZfirstCamera+18];
                ensure(NSWidth(button)>180&&[self zone:NSMakePoint(NSMidX(button),NSMidY(button))]==ZfirstCamera+18,"U small");
                [self activate:Zbook];
                [self setFrameSize:NSMakeSize(1320,770)];
            }
        }
    }
    [self jump:17];
    ensure(_chapters.count==36,"S cuts");
    for(int j=0;j<int(_chapters.count);j++){
        [self chapter:j];
        ensure([self section]==j&&_desired.frame==[_chapters[j][@"first"] intValue],"Edit marker mismatch");
    }
    [self seek:598];[self skip:1];ensure(_desired.frame==706,"Edit skips to next camera");
    [self highlight:1];ensure(_desired.angle==17&&!_active&&_desired.frame==1126,"Hangar bookmark");
    [self highlight:5];ensure(_desired.angle==18&&!_active&&_desired.frame==954,"Muzzle bookmark");
    [self highlight:6];ensure(_desired.angle==18&&!_active&&_desired.frame==1891,"Railing bookmark");
    [self jump:18];ensure(_desired.frame==886&&[self last]==2312,"Barrel track bounds");
    [self jump:1];
    ensure(_chapters.count==38,"Blender cuts");
    [self seek:598];[self skip:1];ensure(_desired.frame==672,"Coverage skip");
    [self seek:1720];[self step:1];[self waitForFrame];
    ensure(_shown.frame==1721&&_shown.angle==1,"Camera switch lost sync");
    [self jump:12];[self waitForFrame];
    ensure(_shown.frame==1721,"Same frame continuity");
    [self seek:1];[self waitForFrame];
    ensure(_shown.frame==1720,"Start clamp failed");
    [self chapter:0];[self waitForFrame];
    ensure(_shown.frame==0&&_shown.angle==0,"Chapter jump failed");
    [self seek:3906];[self waitForFrame];
    auto r=pngImage(_frame);
    ensure(r.length>10000&&[[[NSImage alloc]initWithData:r]size].width==1920,"PNG readback");
    [self startTimer];
    [self setPlaying:YES];
    [[NSRunLoop currentRunLoop]runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.55]];
    [self setPlaying:NO];[self waitForFrame];
    ensure(_shown.frame>=9&&_shown.frame<33&&_sound==0,"Playback/auto mute failed");
    _repeat=YES;
    [self seek:3903];[self setPlaying:YES];
    [[NSRunLoop currentRunLoop]runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.36]];
    [self setPlaying:NO];[self waitForFrame];ensure(_shown.frame<20,"Loop failed");
    [_timer invalidate];_timer=nil;
    [self audio:1];ensure(_sound==1&&fabs(_track.duration-3907./24)<.001&&!_track.playing,"FX track");
    [self highlight:6];
    ensure(_sound==1&&_trackFirst==886&&fabs(_track.duration-1427./24)<.001&&!_track.playing,"U FX track");
    [self rebase];ensure(fabs(_track.currentTime-(1891.-886.)/24.)<.003,"U FX clock");
    [self jump:17];ensure(_sound==1&&_trackFirst==0&&fabs(_track.duration-3907./24)<.001&&!_track.playing,"Film FX track restored");
    [self audio:2];ensure(_sound==2&&fabs(_track.duration-3907./24)<.001&&!_track.playing,"Music track");
    [self audio:0];[self activate:Zhide];_desired.quality=0;_desired.yaw=.04;
    [self waitForFrame];ensure(_frame.size.width==1280,"Playback quality setting");
    [self activate:Zreset];_desired.quality=2;
    [self waitForFrame];ensure(_frame.size.width==2560&&_shown.yaw==0,"High quality setting");
    if(canTrace10()){
        _desired.quality=3;_desired.compare=false;_bare=NO;_latestScroll=0;
        [self jump:17];[self seek:1124];[self waitForFrame];
        ensure(_shown.quality==3&&_frame.size.width==1920&&_fine,"Raytraced camera setting");
        [self capture:@"Raytracing.png" folder:folder];
        ensure(_backend->model->rebuilds()>0,"Did not build ray geometry");
        auto builds=_backend->model->rebuilds();auto updates=_backend->model->refits();
        _held=Ztrack;[self seek:1749];[self refreshFrame];
        auto end=now()+25.;
        while(_busy&&now()<end)[[NSRunLoop currentRunLoop]runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.01]];
        ensure(!_busy&&!_fine&&_backend->model->rebuilds()==builds&&_backend->model->refits()==updates,"Ray tracing active during scrubbing");
        _held=Znone;[self waitForFrame];
        ensure(_shown.frame==1749&&_backend->model->rebuilds()>builds,"Seek did not refresh ray geometry");
        [self capture:@"RayDeck.png" folder:folder];
    }
    printf("PASS 19 views | same time | full frame | quality 1280 1920 2560 | scrubbing | playback | PNG | muted FX & score\n");
}
@end

@interface Room:NSObject<NSApplicationDelegate>
@property(nonatomic,strong)NSWindow *window;
@property(nonatomic,strong)NSString *root;
@property(nonatomic,strong)Bridge *bridge;
@end
@implementation Room
-(BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication*)app{return YES;}
-(void)applicationDidFinishLaunching:(NSNotification*)n{
    self.bridge=[[Bridge alloc]initWithRoot:self.root];
    if(!self.bridge){
        NSAlert *a=[[NSAlert alloc]init];a.messageText=@"Kameradaten fehlen";
        a.informativeText=@"Die Datei dailies/show.json muss zusammen mit dem Szenenordner im Programmpaket liegen.";
        [a runModal];[NSApp terminate:nil];return;
    }
    auto menu=[NSMenu new];
    auto root=[menu addItemWithTitle:@"Flottenraum" action:nil keyEquivalent:@""];
    auto main=[[NSMenu alloc] initWithTitle:@"Flottenraum"];
    root.submenu=main;
    [main addItemWithTitle:@"Über Flottenraum" action:@selector(orderFrontStandardAboutPanel:) keyEquivalent:@""];
    [main addItem:NSMenuItem.separatorItem];
    [main addItemWithTitle:@"Flottenraum ausblenden" action:@selector(hide:) keyEquivalent:@"h"];
    [main addItemWithTitle:@"Flottenraum beenden" action:@selector(terminate:) keyEquivalent:@"q"];
    auto title=[menu addItemWithTitle:@"Bild" action:nil keyEquivalent:@""];
    NSMenu *edit=[[NSMenu alloc] initWithTitle:@"Bild"];title.submenu=edit;
    [edit addItemWithTitle:@"Bild sichern …" action:@selector(saveFrame:) keyEquivalent:@"s"].target=self.bridge;
    [edit addItemWithTitle:@"Fenster schließen" action:@selector(performClose:) keyEquivalent:@"w"];
    NSMenu *view=[[NSMenu alloc] initWithTitle:@"Darstellung"];
    [menu addItemWithTitle:@"Darstellung" action:nil keyEquivalent:@""].submenu=view;
    [view addItemWithTitle:@"Minimieren" action:@selector(performMiniaturize:) keyEquivalent:@"m"];
    [view addItemWithTitle:@"Vollbild" action:@selector(toggleFullScreen:) keyEquivalent:@"f"].keyEquivalentModifierMask=NSEventModifierFlagCommand|NSEventModifierFlagControl;
    NSApp.mainMenu=menu;
    NSRect screen=(NSScreen.mainScreen?:NSScreen.screens.firstObject).visibleFrame;
    double width=floor(std::min({1440.,screen.size.width*.89,(screen.size.height*.94-239.)*40/17}));
    width=std::max(840.,width);
    NSRect frame=R(0,0,width,209+floor(width*17/40));
    self.window=[[NSWindow alloc]initWithContentRect:frame styleMask:NSWindowStyleMaskTitled|NSWindowStyleMaskClosable|NSWindowStyleMaskMiniaturizable|NSWindowStyleMaskResizable backing:NSBackingStoreBuffered defer:NO];
    self.window.title=@"Flottenraum";
    self.window.releasedWhenClosed=NO;
    self.window.contentMinSize=NSMakeSize(840,525);
    self.window.backgroundColor=rgb(ground);
    self.window.contentView=self.bridge;self.window.delegate=self.bridge;
    self.window.acceptsMouseMovedEvents=YES;
    [self.window center];
    [self.window setFrameAutosaveName:@"FlottenraumFenster"];
    [self.window makeFirstResponder:self.bridge];[self.window makeKeyAndOrderFront:nil];
    if(@available(macOS 14.0,*)){[NSApp activate];}else [NSApp activateIgnoringOtherApps:YES];
    [self.bridge startTimer];
}
@end
int main(int argc,char **argv){
    @autoreleasepool{
        try{
            NSString *home=NSBundle.mainBundle.resourcePath,*proof=nil;
            for(int j=1;j<argc;j++){
                if(std::string(argv[j])=="--home"&&j+1<argc)home=[NSString stringWithUTF8String:argv[++j]];
                else if(std::string(argv[j])=="--proof"&&j+1<argc)proof=[NSString stringWithUTF8String:argv[++j]];
                else if(std::string(argv[j])=="--cull"){
                    ensure(j+1<argc,"Expected --cull 0 or 1");
                    std::string value=argv[++j];
                    ensure(value=="0"||value=="1","Expected --cull 0 or 1");
                    useCulling10=value=="1";
                }
            }
            if(!home.length)home=NSFileManager.defaultManager.currentDirectoryPath;
            if(!home.isAbsolutePath)home=[NSFileManager.defaultManager.currentDirectoryPath stringByAppendingPathComponent:home];
            home=home.stringByStandardizingPath;
            auto app=NSApplication.sharedApplication;
            [app setActivationPolicy:proof?NSApplicationActivationPolicyProhibited:NSApplicationActivationPolicyRegular];
            app.appearance=[NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
            if(proof){
                auto bridge=[[Bridge alloc]initWithRoot:home];
                ensure(bridge!=nil,"Missing camera list");[bridge snapshot:proof];return 0;
            }
            Room *delegate=[Room new];delegate.root=home;app.delegate=delegate;[app run];return 0;
        }catch(std::exception &e){fprintf(stderr,"ERROR %s\n",e.what());return 2;}
    }
}

