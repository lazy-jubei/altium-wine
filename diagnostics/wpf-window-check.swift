// Copyright 2026 lazy-jubei. SPDX-License-Identifier: MIT
// Checks the calm windows of wpf-window-stress.cs, see README.md. Arguments: SECONDS [PICTURE_PREFIX]
// A window counts as bad only if it is still wrong half a second later.
import ScreenCaptureKit
import AppKit
func look(_ w:SCWindow,_ i:Int) async->(Int,CGImage)?{
  let f = SCContentFilter(desktopIndependentWindow: w)
  // A fixed 2x target can leave transparent padding on 1x displays.
  let scale = CGFloat(f.pointPixelScale)
  let g = SCStreamConfiguration()
  g.width = Int((w.frame.width * scale).rounded())
  g.height = Int((w.frame.height * scale).rounded())
  g.showsCursor = false
  g.ignoreShadowsSingleWindow = true
  guard let im=try? await SCScreenshotManager.captureImage(contentFilter:f,configuration:g) else{return nil}
  guard im.width >= 4, im.height >= 12 else { return nil }
  let W=im.width,H=im.height;var px=[UInt8](repeating:0,count:W*H*4);let cx=CGContext(data:&px,width:W,height:H,bitsPerComponent:8,bytesPerRow:W*4,space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!;cx.draw(im,in:CGRect(x:0,y:0,width:W,height:H))
  var wrong=0;if i==6{func q(_ x:Int,_ y:Int)->[Int]{let p=(y*W+x)*4;return (0..<4).map{Int(px[p+$0])}};let e=q(W/2,10),c=[q(1,1),q(W-2,1),q(1,H-2),q(W-2,H-2)];if e[1]<200||e[0]>90||e[2]>90{wrong+=1};if c.contains(where:{$0[3]>40}){wrong+=1}}else{for k in 0..<24{let x=Int(CGFloat(40+(k%6)*44)*scale),y=Int(CGFloat(80+(k/6)*44)*scale);if x>=W||y>=H{return nil};let p=(y*W+x)*4;let e=cols[(k+i)%8];if (0..<3).contains(where:{abs(Int(px[p+$0])-e[$0])>90}){wrong+=1}}}
  return (wrong,im)}
let cols:[[Int]]=[[255,0,0],[0,255,0],[0,0,255],[255,255,0],[255,0,255],[0,255,255],[255,165,0],[255,255,255]]
func palette(_ im:CGImage)->Int{let W=im.width,H=im.height;var px=[UInt8](repeating:0,count:W*H*4);let cx=CGContext(data:&px,width:W,height:H,bitsPerComponent:8,bytesPerRow:W*4,space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!;cx.draw(im,in:CGRect(x:0,y:0,width:W,height:H));var n=[Int](repeating:0,count:8);for y in stride(from:0,to:H,by:6){for x in stride(from:0,to:W,by:6){let p=(y*W+x)*4;for (j,e) in cols.enumerated() where (0..<3).allSatisfy({abs(Int(px[p+$0])-e[$0])<80}){n[j]+=1}}};return n.filter{$0>60}.count}
nonisolated(unsafe) var shots=0,bad=0
nonisolated(unsafe) var kinds=[Int](repeating:0,count:7),tot=[Int](repeating:0,count:7)
nonisolated(unsafe) var first=0,unsure=0,lag=0
nonisolated(unsafe) var saved=0
nonisolated(unsafe) var badSeeds=Set<String>(),seeds=Set<String>()
func report(){print("pictures \(shots), stayed bad \(bad) (first look \(first), resize lag \(lag), unresolved \(unsure)); per window bad \(kinds) of \(tot), runs seen \(seeds.count), runs with a bad window \(badSeeds.count) \(badSeeds.sorted())")}
// Require two observations of the same window before blaming the renderer.
func resultCode() -> Int32 {
    if bad > 0 { return 1 }
    if shots == 0 || unsure > 0 { return 2 }
    return 0
}

func identify(_ title: String?) -> (index: Int, seed: String)? {
    guard let parts = title?.split(separator: " "), parts.count == 4,
          parts[0] == "stress", parts[3] == "calm",
          let index = Int(parts[1]), (0...6).contains(index) else { return nil }
    return (index, String(parts[2]))
}

@main struct M {
    static func main() async {
        let args = CommandLine.arguments
        guard args.count >= 2, let seconds = Double(args[1]), seconds.isFinite, seconds > 0 else {
            print("Usage: wpf-window-check SECONDS [PICTURE_PREFIX]")
            exit(2)
        }
        guard CGPreflightScreenCaptureAccess() else {
            print("No screen capture permission. No graphics result.")
            exit(2)
        }
        let prefix = args.count > 2 ? args[2] : ""
        _ = NSApplication.shared
        // A capture can hang when its window disappears. Do not read mutable
        // counters from this queue or report a successful run on timeout.
        DispatchQueue.global().asyncAfter(deadline: .now() + seconds + 10) {
            print("Window capture timed out. No complete graphics result.")
            exit(2)
        }
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            guard let content = try? await SCShareableContent.excludingDesktopWindows(
                true, onScreenWindowsOnly: true) else { print("No content"); exit(2) }
            for window in content.windows {
                guard let (i, seed) = identify(window.title) else { continue }
                guard var (wrong, image) = await look(window, i) else { unsure += 1; continue }
                if wrong > 0 {
                    first += 1
                    try? await Task.sleep(nanoseconds: 500_000_000)
                    guard let next = try? await SCShareableContent.excludingDesktopWindows(
                        true, onScreenWindowsOnly: true),
                        let same = next.windows.first(where: { $0.windowID == window.windowID }),
                        same.title == window.title, same.frame.size == window.frame.size,
                        let second = await look(same, i) else {
                        if i < 6 && palette(image) >= 7 { lag += 1; continue }
                        unsure += 1
                        if unsure < 12 { save(image, prefix, "unsure", seed, i, unsure) }
                        continue
                    }
                    (wrong, image) = second
                }
                seeds.insert(seed)
                shots += 1
                tot[i] += 1
                if wrong > 0 {
                    badSeeds.insert(seed)
                    bad += 1
                    kinds[i] += 1
                    if saved < 6 {
                        saved += 1
                        save(image, prefix, "bad", seed, i, saved)
                    }
                }
            }
            try? await Task.sleep(nanoseconds: 60_000_000)
        }
        report()
        exit(resultCode())
    }
}

func save(_ image: CGImage, _ prefix: String, _ kind: String, _ seed: String, _ i: Int, _ n: Int) {
    guard !prefix.isEmpty else { return }
    let label = seed.filter { $0.isLetter || $0.isNumber }.prefix(32)
    let url = URL(fileURLWithPath: "\(prefix)-\(kind)-\(label)-\(i)-\(n).png")
    let bitmap = NSBitmapImageRep(cgImage: image)
    try? bitmap.representation(using: .png, properties: [:])?.write(to: url)
}
