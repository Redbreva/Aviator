import AviatorCore
import CoreGraphics
import Foundation
import ImageIO
import Metal
import simd

/// Draws the Hi-Res view's suspension bridge, Acornsville, hills and lone trees with Metal and hands them
/// back as a picture to lay over the countryside. The hills and trees come from Countryside; the bridge
/// and the town were modelled in Blender, where their light and shadows
/// were worked out once and stored with them (Blender/export_scenery.py), so all that is left to do
/// here is to put them where the cockpit sees them.
final class SceneryRenderer {
    /// None on a Mac without Metal, where the country is drawn without them.
    static let shared = SceneryRenderer()

    private let device: MTLDevice, queue: MTLCommandQueue
    private let pipeline: MTLRenderPipelineState
    private let solidDepth: MTLDepthStencilState, shadowDepth: MTLDepthStencilState

    private struct Model {
        let x: Double, z: Double
        let vertices: MTLBuffer, indices: MTLBuffer
        let shadowCount: Int, solidCount: Int
        let low: SIMD3<Double>, high: SIMD3<Double>
        let picture: MTLTexture
        /// Beyond this it has melted into the haze.
        var farthest = SceneryRenderer.farthest
    }
    private var models: [Model] = []

    private var target: (colour: MTLTexture, depth: MTLTexture, picture: MTLTexture)?
    private var spare: [MTLBuffer] = []
    private let spareLock = NSLock()
    private var last: (key: [Double], width: Int, height: Int, image: CGImage?)?

    private static let samples = 4
    private static let vertexSize = 20
    private static let farthest = 46000.0

    /// What the shaders are told for each model. The layout matches Frame in the shaders.
    private struct Frame {
        var view = simd_float4x4()
        var eye = SIMD4<Float>()
        /// How far off the haze starts to hide it, where it has gone, and which monitor is shown
        var haze = SIMD4<Float>()
    }

    // MARK: Setting up

    private init?() {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(),
              let folder = SceneryRenderer.folder(), let data = try? Data(contentsOf: folder.appendingPathComponent("Scenery.mesh")),
              data.count > 8, data.prefix(4) == Data("AVS1".utf8) else { return nil }
        self.device = device
        self.queue = queue
        do {
            let library = try device.makeLibrary(source: sceneryShaders, options: nil)
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = library.makeFunction(name: "sceneryVertex")
            d.fragmentFunction = library.makeFunction(name: "sceneryFragment")
            d.depthAttachmentPixelFormat = .depth32Float
            d.rasterSampleCount = SceneryRenderer.samples
            let c = d.colorAttachments[0]!
            c.pixelFormat = .rgba8Unorm
            c.isBlendingEnabled = true
            c.sourceRGBBlendFactor = .one
            c.sourceAlphaBlendFactor = .one
            c.destinationRGBBlendFactor = .oneMinusSourceAlpha
            c.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            pipeline = try device.makeRenderPipelineState(descriptor: d)
        } catch {
            NSLog("Aviator: the scenery could not start: %@", String(describing: error))
            return nil
        }
        // Depth runs from 1 close by to 0 far away, which keeps it fine enough at every distance.
        let solid = MTLDepthStencilDescriptor()
        solid.depthCompareFunction = .greater
        solid.isDepthWriteEnabled = true
        let flat = MTLDepthStencilDescriptor()
        flat.depthCompareFunction = .always
        guard let a = device.makeDepthStencilState(descriptor: solid), let b = device.makeDepthStencilState(descriptor: flat) else { return nil }
        solidDepth = a; shadowDepth = b

        var at = 4
        func word() -> UInt32 { defer { at += 4 }; return data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: at, as: UInt32.self) } }
        func number() -> Double { Double(Float(bitPattern: word())) }
        let heads = (0 ..< Int(word())).map { _ in (x: number(), z: number(), vertices: Int(word()), shadow: Int(word()), solid: Int(word())) }
        guard heads.count == 2, data.count == at + heads.reduce(0, { $0 + $1.vertices * SceneryRenderer.vertexSize + ($1.shadow + $1.solid) * 4 }) else { return nil }
        for (head, name) in zip(heads, ["Bridge", "Town"]) {
            let vertexBytes = head.vertices * SceneryRenderer.vertexSize, indexBytes = (head.shadow + head.solid) * 4, start = at
            var low = SIMD3<Double>(repeating: .infinity), high = -low
            let buffers: (MTLBuffer?, MTLBuffer?) = data.withUnsafeBytes { raw in
                for i in 0 ..< head.vertices {
                    let v = start + i * SceneryRenderer.vertexSize
                    let p = SIMD3((0 ..< 3).map { Double(raw.loadUnaligned(fromByteOffset: v + $0 * 4, as: Float.self)) })
                    low = simd_min(low, p); high = simd_max(high, p)
                }
                return (device.makeBuffer(bytes: raw.baseAddress! + start, length: vertexBytes),
                        device.makeBuffer(bytes: raw.baseAddress! + start + vertexBytes, length: indexBytes))
            }
            at += vertexBytes + indexBytes
            guard let v = buffers.0, let i = buffers.1, let t = picture(folder.appendingPathComponent(name + ".jpg")) else { return nil }
            models.append(Model(x: head.x, z: head.z, vertices: v, indices: i, shadowCount: head.shadow, solidCount: head.solid, low: low, high: high, picture: t))
        }

        for shape in Countryside.shapes() {
            let indices = shape.flat + shape.solid
            guard let v = device.makeBuffer(bytes: shape.vertices, length: shape.vertices.count * SceneryRenderer.vertexSize),
                  let i = device.makeBuffer(bytes: indices, length: indices.count * 4) else { return nil }
            var low = SIMD3<Double>(repeating: .infinity), high = -low
            for p in shape.vertices.map({ SIMD3(Double($0.x), Double($0.y), Double($0.z)) }) { low = simd_min(low, p); high = simd_max(high, p) }
            // Their colours are all their own, so the picture goes unused
            for p in shape.places {
                models.append(Model(x: p.x, z: p.y, vertices: v, indices: i, shadowCount: shape.flat.count, solidCount: shape.solid.count,
                                    low: low, high: high, picture: models[0].picture, farthest: shape.farthest))
            }
        }
    }

    /// Where the models are: in the app's resources or, run on its own, beside the program.
    private static func folder() -> URL? {
        let name = "Aviator_AviatorApp.bundle"
        let program = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath().deletingLastPathComponent()
        for place in [Bundle.main.resourceURL, Bundle.main.executableURL?.deletingLastPathComponent(), program] {
            if let p = place, let f = Bundle(url: p.appendingPathComponent(name))?.resourceURL?.appendingPathComponent("Resources"),
               FileManager.default.fileExists(atPath: f.appendingPathComponent("Scenery.mesh").path) { return f }
        }
        NSLog("Aviator: the scenery (%@) is missing", name)
        return nil
    }

    /// One of the stored pictures of light, with its smaller copies for the distance.
    private func picture(_ url: URL) -> MTLTexture? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              let ctx = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        ctx.setBlendMode(.copy)
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm_srgb, width: image.width, height: image.height, mipmapped: true)
        d.mipmapLevelCount = 6
        d.usage = .shaderRead
        guard let bytes = ctx.data, let t = device.makeTexture(descriptor: d) else { return nil }
        t.replace(region: MTLRegionMake2D(0, 0, image.width, image.height), mipmapLevel: 0, withBytes: bytes, bytesPerRow: image.width * 4)
        guard let commands = queue.makeCommandBuffer(), let blit = commands.makeBlitCommandEncoder() else { return nil }
        blit.generateMipmaps(for: t)
        blit.endEncoding()
        commands.commit()
        return t
    }

    // MARK: Drawing

    private func targets(_ w: Int, _ h: Int) -> (colour: MTLTexture, depth: MTLTexture, picture: MTLTexture)? {
        if let t = target, t.picture.width == w, t.picture.height == h { return t }
        func texture(_ format: MTLPixelFormat, _ samples: Int, _ mode: MTLStorageMode) -> MTLTexture? {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: w, height: h, mipmapped: false)
            if samples > 1 { d.textureType = .type2DMultisample; d.sampleCount = samples }
            d.usage = .renderTarget
            d.storageMode = mode
            return device.makeTexture(descriptor: d)
        }
        let passing: MTLStorageMode = device.supportsFamily(.apple1) ? .memoryless : .private
        guard let c = texture(.rgba8Unorm, SceneryRenderer.samples, passing), let z = texture(.depth32Float, SceneryRenderer.samples, passing),
              let p = texture(.rgba8Unorm, 1, .private) else { return nil }
        target = (c, z, p)
        return target
    }

    /// The bridge, town, hills and trees as the pilot sees them, this many points across and down, on
    /// nothing; or nil when none of them is in view.
    func image(_ f: FlightModel, phosphor: Phosphor, width w: Int, height h: Int) -> CGImage? {
        // The view's own right, up and ahead, turned for the window looked through.
        let m = f.matrices.m1, turn = Double(Projection.viewTurn(f)) * 2 * .pi / 65536
        let bodyX = SIMD3(m[0], m[1], m[2]), up = SIMD3(m[3], m[4], m[5]), bodyZ = SIMD3(m[6], m[7], m[8])
        let right = bodyX * cos(turn) + bodyZ * sin(turn), ahead = bodyZ * cos(turn) - bodyX * sin(turn)
        // The canopy is 1024 by 480 with its middle at (512, 288), as Projection has it.
        let sx = 1638.4 / 512, sy = 1536.0 / 240, oy = 1 - 288.0 / 240, near = 15.0

        var seen: [(Model, SIMD3<Double>, Double)] = []
        for model in models {
            let eye = SIMD3(Double(f.xPlane) - model.x, Double(f.yPlane), Double(f.zPlane) - model.z)
            let distance = simd_length(SIMD2(eye.x, eye.z))
            guard distance < model.farthest else { continue }
            var outside = [true, true, true, true, true]
            for i in 0 ..< 8 {
                let p = SIMD3(i & 1 == 0 ? model.low.x : model.high.x, i & 2 == 0 ? model.low.y : model.high.y, i & 4 == 0 ? model.low.z : model.high.z) - eye
                let x = simd_dot(p, right) * sx, z = simd_dot(p, ahead), y = simd_dot(p, up) * sy + z * oy
                for (k, out) in [x < -z, x > z, y < -z, y > z, z < near].enumerated() where !out { outside[k] = false }
            }
            if !outside.contains(true) { seen.append((model, eye, distance)) }
        }
        guard !seen.isEmpty, w > 0, h > 0 else { return nil }
        let key = [Double(f.xPlane), Double(f.yPlane), Double(f.zPlane), Double(f.viewDirection), phosphor == .classic ? 0 : phosphor == .green ? 1 : 2] + m
        if let l = last, l.key == key, l.width == w, l.height == h { return l.image }
        guard let t = targets(w, h), let commands = queue.makeCommandBuffer() else { return nil }

        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = t.colour
        pass.colorAttachments[0].resolveTexture = t.picture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        pass.colorAttachments[0].storeAction = .multisampleResolve
        pass.depthAttachment.texture = t.depth
        pass.depthAttachment.loadAction = .clear
        pass.depthAttachment.storeAction = .dontCare
        pass.depthAttachment.clearDepth = 0
        guard let e = commands.makeRenderCommandEncoder(descriptor: pass) else { return nil }
        e.setRenderPipelineState(pipeline)
        for (model, eye, _) in seen.sorted(by: { $0.2 > $1.2 }) {
            func row(_ v: SIMD3<Double>, _ d: Double = 0) -> SIMD4<Float> { SIMD4(Float(v.x), Float(v.y), Float(v.z), Float(d - simd_dot(v, eye))) }
            var frame = Frame()
            frame.view = simd_float4x4(rows: [row(right * sx), row(up * sy + ahead * oy), SIMD4(0, 0, 0, Float(near)), row(ahead)])
            frame.eye = SIMD4(Float(eye.x), Float(eye.y), Float(eye.z), 1)
            frame.haze = SIMD4(42000, Float(model.farthest), Float(key[4]), 0)
            e.setVertexBuffer(model.vertices, offset: 0, index: 0)
            e.setVertexBytes(&frame, length: MemoryLayout<Frame>.stride, index: 1)
            e.setFragmentBytes(&frame, length: MemoryLayout<Frame>.stride, index: 1)
            e.setFragmentTexture(model.picture, index: 0)
            e.setDepthStencilState(shadowDepth)
            e.drawIndexedPrimitives(type: .triangle, indexCount: model.shadowCount, indexType: .uint32, indexBuffer: model.indices, indexBufferOffset: 0)
            e.setDepthStencilState(solidDepth)
            e.drawIndexedPrimitives(type: .triangle, indexCount: model.solidCount, indexType: .uint32, indexBuffer: model.indices, indexBufferOffset: model.shadowCount * 4)
        }
        e.endEncoding()

        let stride = w * 4
        guard let buffer = pictureBuffer(stride * h), let copy = commands.makeBlitCommandEncoder() else { return nil }
        copy.copy(from: t.picture, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(), sourceSize: MTLSize(width: w, height: h, depth: 1),
                  to: buffer, destinationOffset: 0, destinationBytesPerRow: stride, destinationBytesPerImage: stride * h)
        copy.endEncoding()
        commands.commit()
        commands.waitUntilCompleted()
        guard commands.status == .completed, let image = picture(buffer, w, h) else { return nil }
        last = (key, w, h, image)
        return image
    }

    // MARK: Pictures

    private func pictureBuffer(_ length: Int) -> MTLBuffer? {
        spareLock.lock()
        defer { spareLock.unlock() }
        spare.removeAll { $0.length != length }
        return spare.popLast() ?? device.makeBuffer(length: length, options: .storageModeShared)
    }

    /// The buffer as a picture, without copying it. It is used again once the picture is let go.
    private func picture(_ buffer: MTLBuffer, _ w: Int, _ h: Int) -> CGImage? {
        final class Hold {
            let owner: SceneryRenderer, buffer: MTLBuffer
            init(_ o: SceneryRenderer, _ b: MTLBuffer) { owner = o; buffer = b }
        }
        let hold = Unmanaged.passRetained(Hold(self, buffer))
        guard let provider = CGDataProvider(dataInfo: hold.toOpaque(), data: buffer.contents(), size: w * h * 4, releaseData: { info, _, _ in
            let h = Unmanaged<Hold>.fromOpaque(info!).takeRetainedValue()
            h.owner.spareLock.lock()
            if h.owner.spare.count < 3 { h.owner.spare.append(h.buffer) }
            h.owner.spareLock.unlock()
        }) else { hold.release(); return nil }
        return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue), provider: provider, decode: nil,
                       shouldInterpolate: true, intent: .defaultIntent)
    }
}

/// Compiled when the Hi-Res view is first shown.
private let sceneryShaders = """
#include <metal_stdlib>
using namespace metal;

struct Frame { float4x4 view; float4 eye, haze; };
struct SceneryVertex { packed_float3 position; packed_ushort2 place; packed_uchar4 colour; };
struct Out { float4 position [[position]]; float3 p, colour; float2 place; float cover; uint kind [[flat]]; };

static float3 linear(float3 c) { return select(pow((c + 0.055) / 1.055, 2.4), c / 12.92, c <= 0.04045); }
static float3 coded(float3 c) { return select(1.055 * pow(c, 1 / 2.4) - 0.055, c * 12.92, c <= 0.0031308); }

vertex Out sceneryVertex(uint i [[vertex_id]], device const SceneryVertex *v [[buffer(0)]], constant Frame &f [[buffer(1)]]) {
    Out o;
    o.p = float3(v[i].position);
    o.position = f.view * float4(o.p, 1);
    o.place = float2(ushort2(v[i].place)) / 65535;
    uchar4 c = uchar4(v[i].colour);
    o.colour = linear(float3(c.rgb) / 255);
    o.kind = c.a;
    o.cover = c.a > 0 && c.a < 128 ? c.a / 127.0 : 1;  // hills fade into the grass at their feet
    return o;
}

fragment float4 sceneryFragment(Out in [[stage_in]], constant Frame &f [[buffer(1)]], texture2d<float> light [[texture(0)]]) {
    constexpr sampler smooth(filter::linear, mip_filter::linear, max_anisotropy(8));
    float3 stored = light.sample(smooth, in.place).rgb;
    float away = distance(f.eye.xyz, in.p);
    float there = 1 - smoothstep(f.haze.y * 0.8, f.haze.y, away);
    if (in.kind == 128) return float4(0, 0, 0, (1 - coded(stored).g) * 0.85 * there * exp(-away / f.haze.x));
    float clear = exp(-max(0.0, away - 1500) / f.haze.x);
    float3 c = in.kind == 0 ? stored : in.colour;
    c = coded(mix(float3(0.29, 0.45, 0.31), c, clear));
    if (f.haze.z > 0) {
        float grey = dot(c, float3(0.299, 0.587, 0.114));
        c = f.haze.z == 1 ? grey * float3(0.18, 1.0, 0.28) : grey * float3(1.0, 0.72, 0.16);
    }
    there *= in.cover;
    return float4(c * there, there);
}
"""
