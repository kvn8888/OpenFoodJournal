// Prints text recognised in the top strip of a PNG (status-bar probe).
import AppKit
import Vision

let url = URL(fileURLWithPath: CommandLine.arguments[1])
guard let image = NSImage(contentsOf: url) else { exit(2) }
var rect = CGRect(origin: .zero, size: image.size)
guard let cg = image.cgImage(forProposedRect: &rect, context: nil, hints: nil) else { exit(2) }
let strip = cg.cropping(to: CGRect(x: 0, y: 0, width: cg.width, height: max(1, cg.height / 20)))!
let request = VNRecognizeTextRequest()
request.recognitionLevel = .accurate
request.usesLanguageCorrection = false
try VNImageRequestHandler(cgImage: strip).perform([request])
for observation in request.results ?? [] {
    print(observation.topCandidates(1).first?.string ?? "")
}
