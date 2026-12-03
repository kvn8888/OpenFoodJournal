import Foundation
import Vision

struct Line: Encodable {
    let text: String
    let x: CGFloat
    let y: CGFloat
}

let url = URL(fileURLWithPath: CommandLine.arguments[1])
let request = VNRecognizeTextRequest()
request.recognitionLanguages = ["en-US"]
request.minimumTextHeight = 0.006
try VNImageRequestHandler(url: url, options: [:]).perform([request])
let lines = (request.results ?? []).compactMap { observation -> Line? in
    guard let text = observation.topCandidates(1).first?.string else { return nil }
    let box = observation.boundingBox
    return Line(text: text, x: box.midX, y: 1 - box.midY)
}
print(String(decoding: try JSONEncoder().encode(lines), as: UTF8.self))
