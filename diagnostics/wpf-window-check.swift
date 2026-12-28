// Copyright 2026 lazy-jubei. SPDX-License-Identifier: MIT
// Checks the calm windows of wpf-window-stress.cs, see README.md. Arguments: SECONDS [PICTURE_PREFIX]
// A window counts as bad only if it is still wrong half a second later.
import ScreenCaptureKit
import AppKit
func look(_ w:SCWindow,_ i:Int) async->(Int,CGImage)?{
  let f=SCContentFilter(desktopIndependentWindow:w);let g=SCStreamConfiguration();g.width=Int(w.frame.width*2);g.height=Int(w.frame.height*2);g.showsCursor=false;g.ignoreShadowsSingleWindow=true
  guard let im=try? await SCScreenshotManager.captureImage(contentFilter:f,configuration:g) else{return nil}
  let W=im.width,H=im.height;var px=[UInt8](repeating:0,count:W*H*4);let cx=CGContext(data:&px,width:W,height:H,bitsPerComponent:8,bytesPerRow:W*4,space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!;cx.draw(im,in:CGRect(x:0,y:0,width:W,height:H))
  var wrong=0;if i==6{func q(_ x:Int,_ y:Int)->[Int]{let p=(y*W+x)*4;return (0..<4).map{Int(px[p+$0])}};let e=q(W/2,10),c=[q(1,1),q(W-2,1),q(1,H-2),q(W-2,H-2)];if e[1]<200||e[0]>90||e[2]>90{wrong+=1};if c.contains(where:{$0[3]>40}){wrong+=1}}else{for k in 0..<24{let x=(20+(k%6)*44+20)*2,y=(60+(k/6)*44+20)*2;if x>=W||y>=H{continue};let p=(y*W+x)*4;let e=cols[(k+i)%8];if (0..<3).contains(where:{abs(Int(px[p+$0])-e[$0])>90}){wrong+=1}}}
  return (wrong,im)}
let cols:[[Int]]=[[255,0,0],[0,255,0],[0,0,255],[255,255,0],[255,0,255],[0,255,255],[255,165,0],[255,255,255]]
func palette(_ im:CGImage)->Int{let W=im.width,H=im.height;var px=[UInt8](repeating:0,count:W*H*4);let cx=CGContext(data:&px,width:W,height:H,bitsPerComponent:8,bytesPerRow:W*4,space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!;cx.draw(im,in:CGRect(x:0,y:0,width:W,height:H));var n=[Int](repeating:0,count:8);for y in stride(from:0,to:H,by:6){for x in stride(from:0,to:W,by:6){let p=(y*W+x)*4;for (j,e) in cols.enumerated() where (0..<3).allSatisfy({abs(Int(px[p+$0])-e[$0])<80}){n[j]+=1}}};return n.filter{$0>60}.count}
nonisolated(unsafe) var shots=0,bad=0
nonisolated(unsafe) var kinds=[Int](repeating:0,count:7),tot=[Int](repeating:0,count:7),run=[Int](repeating:0,count:7),long=[Int](repeating:0,count:7)
nonisolated(unsafe) var first=0,unsure=0,lag=0
nonisolated(unsafe) var saved=0
nonisolated(unsafe) var badSeeds=Set<String>(),seeds=Set<String>()
func report(){print("pictures \(shots), stayed bad \(bad) (first look \(first), resize lag \(lag), unresolved \(unsure)); per window bad \(kinds) of \(tot), runs seen \(seeds.count), runs with a bad window \(badSeeds.count) \(badSeeds.sorted())")}
@main struct M{static func main() async{let a=CommandLine.arguments;let secs=Double(a[1])!;let save=a.count>2 ? a[2]:"";_=NSApplication.shared
// A screenshot of a window that closes meanwhile may never return.
DispatchQueue.global().asyncAfter(deadline:.now()+secs+10){report();exit(0)}
let end=Date().addingTimeInterval(secs);while Date()<end{guard let c=try? await SCShareableContent.excludingDesktopWindows(true,onScreenWindowsOnly:true) else{print("no content");exit(2)}
 for w in c.windows where (w.title ?? "").hasPrefix("stress ")&&w.title!.hasSuffix("calm"){guard let i=Int(w.title!.dropFirst(7).prefix(1)),let r1=await look(w,i) else{continue}
  var wrong=r1.0,im=r1.1
  if wrong>0{first+=1;try? await Task.sleep(nanoseconds:500_000_000);guard let c2=try? await SCShareableContent.excludingDesktopWindows(true,onScreenWindowsOnly:true),let w2=c2.windows.first(where:{$0.windowID==w.windowID}),w2.title==w.title,w2.frame.size==w.frame.size,let r2=await look(w2,i) else{if i<6&&palette(im)>=7{lag+=1;continue};unsure+=1;if save != "" && unsure<12{let r=NSBitmapImageRep(cgImage:im);try? r.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:"\(save)-unsure\(i)-\(unsure).png"))};continue};wrong=r2.0;im=r2.1}
  let sd=String(w.title!.split(separator:" ")[2]);seeds.insert(sd);shots+=1;tot[i]+=1;if wrong>0{badSeeds.insert(sd);bad+=1;kinds[i]+=1;run[i]+=1;long[i]=max(long[i],run[i]);if save != "" && saved<6{saved+=1;let r=NSBitmapImageRep(cgImage:im);try? r.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:"\(save)-\(i)-\(saved).png"))}}else{run[i]=0}}
 try? await Task.sleep(nanoseconds:60_000_000)}
report()}}
