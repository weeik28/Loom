import Foundation
import Metal

func footprint() -> Double {
    var info = task_vm_info_data_t()
    var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
    let result = withUnsafeMutablePointer(to: &info) { pointer in
        pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
            task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
        }
    }
    return result == KERN_SUCCESS ? Double(info.phys_footprint) / 1_048_576 : -1
}

func unmappedGraphics() -> String {
    let file = FileManager.default.temporaryDirectory.appendingPathComponent("gpui-probe-\(getpid()).txt")
    FileManager.default.createFile(atPath: file.path, contents: nil)
    guard let output = try? FileHandle(forWritingTo: file) else { return "?" }
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/footprint")
    process.arguments = ["-v", "\(getpid())"]
    process.standardOutput = output
    process.standardError = FileHandle.nullDevice
    guard (try? process.run()) != nil else { return "?" }
    process.waitUntilExit()
    let text = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
    try? FileManager.default.removeItem(at: file)
    var pages: [Int: Int] = [:]
    for line in text.split(separator: "\n") where line.contains("(unmapped) (graphics)") {
        let fields = line.split(separator: " ")
        if fields.count > 6, let dirty = Int(fields[5]) { pages[dirty, default: 0] += 1 }
    }
    let total = pages.reduce(0) { $0 + $1.key * $1.value }
    let largest = pages.sorted { $0.key > $1.key }.prefix(6).map { "\($0.value)x\(Double($0.key) * 16 / 1024)MB" }
    return String(format: "%.1f MB: ", Double(total) * 16 / 1024) + largest.joined(separator: " ")
}

var last = 0.0
func report(_ step: String) {
    usleep(400_000)
    let now = footprint()
    print(step.padding(toLength: 58, withPad: " ", startingAt: 0), String(format: "%7.1f MB %+7.1f", now, now - last), " unmapped graphics", unmappedGraphics())
    last = footprint()
}

let source = """
#include <metal_stdlib>
using namespace metal;
struct Corner { float4 position [[position]]; };
vertex Corner corner(uint v [[vertex_id]], uint i [[instance_id]]) {
    float2 c = float2(v & 1, v >> 1), o = float2(i % 97, (i / 97) % 89) / float2(97, 89);
    Corner out;
    out.position = float4((o + c * 0.02) * 2 - 1, 0.5, 1);
    return out;
}
fragment float4 plain() { return float4(1, 0, 0, 1); }
fragment float4 deep(Corner in [[stage_in]]) {
    float a[256];
    for (int i = 0; i < 256; i++) a[i] = sin(in.position.x * i);
    int k = int(in.position.y) & 255;
    return float4(a[k], a[(k * 7) & 255], a[(k * 13) & 255], 1);
}
kernel void touch(device float *out [[buffer(0)]], uint i [[thread_position_in_grid]]) { out[i] = i; }
"""

print("start", String(format: "%.1f MB", footprint()))
last = footprint()
let device = MTLCreateSystemDefaultDevice()!
print(device.name, "recommendedMaxWorkingSetSize", device.recommendedMaxWorkingSetSize / 1_048_576, "MB, RAM", ProcessInfo.processInfo.physicalMemory / 1_073_741_824, "GB")
report("device")
let library = try device.makeLibrary(source: source, options: nil)

func pipeline(_ fragment: String, depth: Bool = false) throws -> MTLRenderPipelineState {
    let descriptor = MTLRenderPipelineDescriptor()
    descriptor.vertexFunction = library.makeFunction(name: "corner")
    descriptor.fragmentFunction = library.makeFunction(name: fragment)
    descriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
    if depth { descriptor.depthAttachmentPixelFormat = .depth32Float }
    return try device.makeRenderPipelineState(descriptor: descriptor)
}

func texture(_ width: Int, _ height: Int, _ format: MTLPixelFormat = .bgra8Unorm, _ storage: MTLStorageMode = .private) -> MTLTexture {
    let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: width, height: height, mipmapped: false)
    descriptor.usage = .renderTarget
    descriptor.storageMode = storage
    return device.makeTexture(descriptor: descriptor)!
}

@discardableResult
func render(_ queue: MTLCommandQueue, _ target: MTLTexture, _ state: MTLRenderPipelineState? = nil, instances: Int = 1, depth: MTLTexture? = nil, wait: Bool = true) -> MTLCommandBuffer {
    let pass = MTLRenderPassDescriptor()
    pass.colorAttachments[0].texture = target
    pass.colorAttachments[0].loadAction = .clear
    pass.colorAttachments[0].storeAction = .store
    if let depth {
        pass.depthAttachment.texture = depth
        pass.depthAttachment.loadAction = .clear
        pass.depthAttachment.storeAction = .dontCare
    }
    let buffer = queue.makeCommandBuffer()!, encoder = buffer.makeRenderCommandEncoder(descriptor: pass)!
    if let state {
        encoder.setRenderPipelineState(state)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: instances)
    }
    encoder.endEncoding()
    buffer.commit()
    if wait { buffer.waitUntilCompleted() }
    return buffer
}

let plain = try pipeline("plain"), deep = try pipeline("deep"), plainDepth = try pipeline("plain", depth: true)
let small = texture(64, 64), large = texture(1920, 2720)
report("library, three pipelines, 64x64 and 1920x2720 textures")
let first = device.makeCommandQueue()!
report("queue 1 made")
let empty = first.makeCommandBuffer()!
empty.commit()
empty.waitUntilCompleted()
report("queue 1: empty command buffer")
render(first, small)
report("queue 1: clear 64x64")
render(first, large)
report("queue 1: clear 1920x2720")
render(first, large, plain)
report("queue 1: 1 quad")
render(first, large, plain, instances: 2_000)
report("queue 1: 2,000 quads")
render(first, large, plain, instances: 50_000)
report("queue 1: 50,000 quads")
var flying: [MTLCommandBuffer] = []
for _ in 0..<3 { flying.append(render(first, large, plain, instances: 2_000, wait: false)) }
flying.forEach { $0.waitUntilCompleted() }
report("queue 1: three frames in flight")
let depth = texture(1920, 2720, .depth32Float, device.supportsFamily(.apple1) ? .memoryless : .private)
render(first, large, plainDepth, instances: 2_000, depth: depth)
report("queue 1: memoryless depth")
render(first, large, deep, instances: 200)
report("queue 1: fragment shader with 1 KB of stack")
let second = device.makeCommandQueue()!
render(second, large, plain, instances: 2_000)
report("queue 2: 2,000 quads")
let third = device.makeCommandQueue(maxCommandBufferCount: 3)!
render(third, large, plain, instances: 2_000)
report("queue 3 (at most 3 buffers): 2,000 quads")
let fourth = device.makeCommandQueue()!, data = device.makeBuffer(length: 65_536, options: .storageModePrivate)!
let copy = fourth.makeCommandBuffer()!, blit = copy.makeBlitCommandEncoder()!
blit.fill(buffer: data, range: 0..<65_536, value: 1)
blit.endEncoding()
copy.commit()
copy.waitUntilCompleted()
report("queue 4: blit only")
let fifth = device.makeCommandQueue()!, kernel = try device.makeComputePipelineState(function: library.makeFunction(name: "touch")!)
let work = fifth.makeCommandBuffer()!, compute = work.makeComputeCommandEncoder()!
compute.setComputePipelineState(kernel)
compute.setBuffer(data, offset: 0, index: 0)
compute.dispatchThreads(MTLSize(width: 16_384, height: 1, depth: 1), threadsPerThreadgroup: MTLSize(width: 64, height: 1, depth: 1))
compute.endEncoding()
work.commit()
work.waitUntilCompleted()
report("queue 5: compute only")
sleep(6)
report("after 6 idle seconds")
withExtendedLifetime((first, second, third, fourth, fifth, flying, depth)) {}
