import AppKit
// Original layered icon, 1024-pt artboard. Re-rendered for every density.
func c(_ n:Int, _ a:Double=1) -> NSColor {
    return NSColor(srgbRed:CGFloat(n>>16)/255,green:CGFloat((n>>8)&255)/255,blue:CGFloat(n&255)/255,alpha:a)
}
func shape(_ xy:[CGFloat]) -> NSBezierPath {
    let v=NSBezierPath()
    for i in stride(from:0,to:xy.count,by:2){
        let p=NSPoint(x:xy[i],y:xy[i+1])
        if i==0 {v.move(to:p)} else {v.line(to:p)}
    }
    v.close()
    return v
}
func fill(_ xy:[CGFloat], _ n:Int,_ a:Double=1){c(n,a).setFill();shape(xy).fill()}
func gradient(_ path:NSBezierPath,_ x:Int,_ y:Int,_ ang:CGFloat){
    NSGradient(starting:c(x),ending:c(y))!.draw(in:path,angle:ang)
}
func draw(_ s:Int) -> Data {
    let rep=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:s,pixelsHigh:s,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:4*s,bitsPerPixel:32)!
    let ctx=NSGraphicsContext(bitmapImageRep:rep)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current=ctx
    ctx.cgContext.translateBy(x:0,y:CGFloat(s))
    ctx.cgContext.scaleBy(x:CGFloat(s)/1024,y:-CGFloat(s)/1024)
    let square=NSBezierPath(roundedRect:NSRect(x:100,y:100,width:824,height:824),xRadius:192,yRadius:192)
    NSGraphicsContext.saveGraphicsState()
    let shade=NSShadow()
    shade.shadowOffset=NSSize(width:0,height:-10)
    shade.shadowColor=c(0x000307,0.35);shade.shadowBlurRadius=CGFloat(s)*0.023;shade.set()
    c(0x102234).setFill();square.fill()
    NSGraphicsContext.restoreGraphicsState()
    square.addClip()
    gradient(square,0x243b51,0x07121d,77)
    let bg=NSGradient(starting:c(0xffdfb5,0.25),ending:c(0x5ca7dc,0))!
    bg.draw(fromCenter:NSPoint(x:722,y:323),radius:0,toCenter:NSPoint(x:722,y:323),radius:551,options:[])
    // Sun behind the superstructure, cold reflection and split horizon.
    gradient(NSBezierPath(ovalIn:NSRect(x:444,y:204,width:336,height:336)),0xffd697,0xf78b41,80)
    for (x,y,w) in [(0,549,1100),(51,586,763),(122,662,1010),(340,686,612),(378,763,497),(241,801,527)]{
        let px=CGFloat(x),py=CGFloat(y),wd=CGFloat(w)
        fill([px,py,px+wd,py-17,px+wd-90,py-6,px+48,py+5],0x7695a7,0.4)
    }
    fill([188,525,251,481,330,466,332,416,390,416,404,445,447,427,447,376,477,369,477,330,501,330,501,283,521,283,521,328,551,328,557,346,586,346,551,407,570,416,594,396,646,397,665,413,799,391,799,404,665,428,670,441,744,430,843,456,764,614,328,677,256,609],0x102133)
    gradient(shape([206,510,246,474,413,443,454,424,456,394,536,391,562,418,617,409,634,426,756,409,842,451,769,543,317,609]),0xfaf8ef,0xaecad7,81)
    fill([206,510,317,609,319,664,245,600],0x5c7d95)
    fill([777,513,752,579,319,664,317,609],0x274159)
    fill([338,624,740,548,720,567,349,638],0x102133)
    fill([386,568,436,563,432,588,379,596],0xff9b54)
    fill([704,427,743,422,697,555,662,563],0xe67438)
    fill([713,553,692,588,655,593,668,558],0xa53c24)
    fill([491,441,557,426,620,426,651,461,381,505,430,471],0x617e90)
    fill([432,392,542,374,558,390,451,408],0xa1b6c1)
    fill([460,371,570,353,550,386,454,396],0xf3f4ea)
    fill([464,380,548,366,542,378,468,389],0x2d4556)
    fill([487,392,521,387,527,430,492,437],0x91abb6)
    // Reflected lift jets
    for (x,y) in [(387,655),(643,606)]{
        let xx=CGFloat(x), yy=CGFloat(y)
        let glow=NSGradient(starting:c(0xdaf8ff,0.91),ending:c(0x7dcfec,0))!
        glow.draw(in:shape([xx-34,yy,xx+38,yy-12,xx+83,830,xx-48,830]),angle:85)
        fill([xx-25,yy+4,xx+29,yy-5,xx+11,yy+94],0xeafdff,0.68)
    }
    fill([151,777,531,743,377,775,703,757,408,805,467,780],0x7c9aaf,0.92)
    fill([473,725,780,700,721,719,837,721,628,745,686,724],0xffbc66,0.93)
    fill([233,863,528,818,413,844,802,798,629,839,358,865,398,849],0x567994,0.77)
    square.lineWidth=7;c(0xd6e9f9,0.23).setStroke();square.stroke()
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using:.png,properties:[:])!
}
let output=URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
try FileManager.default.createDirectory(at:output,withIntermediateDirectories:true)
for size in [16,32,128,256,512]{
    for scale in [1,2]{
        let name="icon_\(size)x\(size)"+(scale==1 ? "" : "@2x")+".png"
        try draw(size*scale).write(to:output.appendingPathComponent(name))
    }
}

