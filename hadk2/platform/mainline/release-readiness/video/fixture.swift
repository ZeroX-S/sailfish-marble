import Foundation
import CoreMedia
import CoreVideo
import VideoToolbox

let large = CommandLine.arguments.contains("--hd")
let width = large ? 1920 : 320
let height = large ? 1080 : 240
let frames = large ? 48 : 8
final class Fixture {
    var packets: [Data] = []
    var status: OSStatus = 0
}
let fixture = Fixture()
let callback: VTCompressionOutputCallback = { ref, _, status, _, buffer in
    let fixture = Unmanaged<Fixture>.fromOpaque(ref!).takeUnretainedValue()
    guard status == 0, let buffer, let fmt = CMSampleBufferGetFormatDescription(buffer),
          let data = CMSampleBufferGetDataBuffer(buffer) else { fixture.status = status == 0 ? -1 : status; return }
    let startCode: [UInt8] = [0, 0, 0, 1]
    var pset: UnsafePointer<UInt8>?
    var size = 0, count = 0
    var prefix: Int32 = 0
    guard CMVideoFormatDescriptionGetH264ParameterSetAtIndex(fmt, parameterSetIndex: 0,
        parameterSetPointerOut: &pset, parameterSetSizeOut: &size, parameterSetCountOut: &count,
        nalUnitHeaderLengthOut: &prefix) == 0, prefix == 4 else { fixture.status = -2; return }
    var packet = Data()
    for i in 0..<count {
        guard CMVideoFormatDescriptionGetH264ParameterSetAtIndex(fmt, parameterSetIndex: i,
            parameterSetPointerOut: &pset, parameterSetSizeOut: &size, parameterSetCountOut: nil,
            nalUnitHeaderLengthOut: nil) == 0, let pset else { fixture.status = -3; return }
        packet.append(contentsOf: startCode)
        packet.append(pset, count: size)
    }
    var compressed = [UInt8](repeating: 0, count: CMBlockBufferGetDataLength(data))
    guard CMBlockBufferCopyDataBytes(data, atOffset: 0, dataLength: compressed.count,
        destination: &compressed) == 0 else { fixture.status = -4; return }
    var offset = 0
    while offset + 4 <= compressed.count {
        let length = compressed[offset..<(offset+4)].reduce(0) { ($0 << 8) | Int($1) }
        offset += 4
        guard length > 0, offset + length <= compressed.count else { fixture.status = -5; return }
        packet.append(contentsOf: startCode)
        packet.append(contentsOf: compressed[offset..<(offset+length)])
        offset += length
    }
    guard offset == compressed.count else { fixture.status = -6; return }
    fixture.packets.append(packet)
}

var sessionOpt: VTCompressionSession?
precondition(VTCompressionSessionCreate(allocator: nil, width: Int32(width), height: Int32(height),
    codecType: kCMVideoCodecType_H264, encoderSpecification: nil, imageBufferAttributes: nil,
    compressedDataAllocator: nil, outputCallback: callback,
    refcon: Unmanaged.passUnretained(fixture).toOpaque(), compressionSessionOut: &sessionOpt) == 0)
let session = sessionOpt!
precondition(VTSessionSetProperty(session, key: kVTCompressionPropertyKey_ProfileLevel,
                                  value: kVTProfileLevel_H264_Baseline_AutoLevel) == 0)
precondition(VTSessionSetProperty(session, key: kVTCompressionPropertyKey_AllowFrameReordering, value: kCFBooleanFalse) == 0)
precondition(VTSessionSetProperty(session, key: kVTCompressionPropertyKey_MaxKeyFrameInterval, value: (large ? 24 : 1) as CFNumber) == 0)
precondition(VTCompressionSessionPrepareToEncodeFrames(session) == 0)

for index in 0..<frames {
    var pb: CVPixelBuffer?
    precondition(CVPixelBufferCreate(kCFAllocatorDefault, width, height,
        kCVPixelFormatType_32BGRA, nil, &pb) == 0)
    let pixel = pb!
    CVPixelBufferLockBaseAddress(pixel, [])
    let bytes = CVPixelBufferGetBaseAddress(pixel)!.assumingMemoryBound(to: UInt8.self)
    let stride = CVPixelBufferGetBytesPerRow(pixel)
    for y in 0..<height {
        for x in 0..<width {
            let black = ((x / 40) + (y / 40) + (index % 2)) % 2 == 0
            let gray: UInt8 = black ? 34 : 222
            let base = stride*y+x*4
            bytes[base] = gray
            bytes[base+1] = gray
            bytes[base+2] = gray
            bytes[base+3] = 255
        }
    }
    CVPixelBufferUnlockBaseAddress(pixel, [])
    precondition(VTCompressionSessionEncodeFrame(session, imageBuffer: pixel,
        presentationTimeStamp: CMTime(value: Int64(index), timescale: 24),
        duration: CMTime(value: 1, timescale: 24), frameProperties: nil,
        sourceFrameRefcon: nil, infoFlagsOut: nil) == 0)
}
precondition(VTCompressionSessionCompleteFrames(session, untilPresentationTimeStamp: .invalid) == 0)
precondition(fixture.status == 0 && fixture.packets.count == frames)
var file = Data()
for packet in fixture.packets {
    var size = UInt32(packet.count).littleEndian
    withUnsafeBytes(of: &size) { file.append(contentsOf: $0) }
    file.append(packet)
}
try file.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
print("iris_fixture=generated|codec=h264|frames=\(frames)|width=\(width)|height=\(height)|pattern=alternating-checkerboard|bytes=\(file.count)")
