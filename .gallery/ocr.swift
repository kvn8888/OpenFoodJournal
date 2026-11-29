// Hosted QA on source PNGs. The gallery preserves the original pixels.
import Foundation
import Vision
let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
for item in try FileManager.default.contentsOfDirectory(at:root,includingPropertiesForKeys:nil) {
    let lane=URL(fileURLWithPath:item.resolvingSymlinksInPath().path,isDirectory:true)
    guard FileManager.default.fileExists(atPath:lane.appendingPathComponent("manifest.json").path) else {continue}
    var pages:[String:[String]] = [:]
    for url in try FileManager.default.contentsOfDirectory(at:lane,includingPropertiesForKeys:nil) where url.pathExtension=="png" && !url.lastPathComponent.hasPrefix("settings-scroll") && url.lastPathComponent != "settings-full.png" {
        autoreleasepool {
            let request=VNRecognizeTextRequest()
            request.recognitionLevel = .fast
            request.recognitionLanguages=["en-US"]
            request.usesLanguageCorrection=false
            do {
                try VNImageRequestHandler(url:url).perform([request])
                pages[url.lastPathComponent] = request.results?.compactMap { $0.topCandidates(1).first?.string } ?? []
            } catch { print(url,error) }
        }
    }
    try JSONSerialization.data(withJSONObject:pages,options:[.prettyPrinted,.sortedKeys]).write(to:lane.appendingPathComponent("ocr.json"))
}
