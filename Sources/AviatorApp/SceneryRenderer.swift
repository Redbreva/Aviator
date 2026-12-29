import AviatorCore
import CoreGraphics
import Foundation
import ImageIO
import Metal
import simd

/// Draws the Hi-Res view's suspension bridge, Acornsville, hills and lone trees with Metal, and the Spitfire for the chase view, and hands
/// them back as a picture to lay over the countryside. The hills and trees come from Countryside; the bridge and the town were modelled in
/// Blender, where their light and shadows were worked out once and stored with them (Blender/export_scenery.py), so all that is left to do
/// here is to put them where the cockpit or the chase camera sees them. The Spitfire turns, so its light is worked out as it is drawn.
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

    /// The Spitfire (Blender/export_spitfire.py), in parts that move or come and go by themselves.
    private struct Spitfire {
        enum Part: Int, CaseIterable { case outline, airframe, leftWheel, rightWheel, blades, disc, glass }
        let vertices: MTLBuffer, indices: MTLBuffer, picture: MTLTexture
        /// Where each part's indices start, and how many there are
        let parts: [(start: Int, count: Int)]
    }
    private var spitfire: Spitfire?
    private static let sun = simd_normalize(SIMD3(0.62, 0.66, -0.52)), metre = 4 / 0.3048

    /// One for the cockpit and one for the chase view, which are of different sizes.
    private struct Stage {
        var target: (colour: MTLTexture, depth: MTLTexture, picture: MTLTexture)?
        var last: (key: [Double], width: Int, height: Int, image: CGImage?)?
    }
    private var stages = [Stage(), Stage()]
    private var spare: [MTLBuffer] = []
    private let spareLock = NSLock()

    private static let samples = 4
    private static let vertexSize = 20
    private static let farthest = 46000.0

    /// What the shaders are told for each model. The layout matches Frame in the shaders.
    private struct Frame {
        var view = simd_float4x4()
        var eye = SIMD4<Float>()
        /// How far off the haze starts to hide it, where it has gone, and which monitor is shown
        var haze = SIMD4<Float>()
        /// For the Spitfire, which way the sun and the sky are; and how solid all of it is
        var sun = SIMD4<Float>(), sky = SIMD4<Float>(0, 1, 0, 1)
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
        spitfire = aircraft(folder)
    }

    private func aircraft(_ folder: URL) -> Spitfire? {
        guard let data = try? Data(contentsOf: folder.appendingPathComponent("Spitfire.mesh")), data.count > 12, data.prefix(4) == Data("AVP1".utf8),
              let picture = picture(folder.appendingPathComponent("Spitfire.jpg")) else { return nil }
        func word(_ i: Int) -> Int { Int(data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 4 + i * 4, as: UInt32.self) }) }
        guard word(1) == Spitfire.Part.allCases.count else { return nil }
        let counts = (0 ..< word(1)).map { word(2 + $0) }, start = 12 + counts.count * 4, points = word(0) * SceneryRenderer.vertexSize
        guard data.count == start + points + counts.reduce(0, +) * 4 else { return nil }
        let buffers: (MTLBuffer?, MTLBuffer?) = data.withUnsafeBytes { raw in
            (device.makeBuffer(bytes: raw.baseAddress! + start, length: points), device.makeBuffer(bytes: raw.baseAddress! + start + points, length: data.count - start - points))
        }
        guard let v = buffers.0, let i = buffers.1 else { return nil }
        var parts: [(start: Int, count: Int)] = [], at = 0
        for n in counts { parts.append((at, n)); at += n }
        return Spitfire(vertices: v, indices: i, picture: picture, parts: parts)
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

    private func targets(_ stage: Int, _ w: Int, _ h: Int) -> (colour: MTLTexture, depth: MTLTexture, picture: MTLTexture)? {
        if let t = stages[stage].target, t.picture.width == w, t.picture.height == h { return t }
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
        stages[stage].target = (c, z, p)
        return (c, z, p)
    }

    /// The bridge, town, hills and trees as the pilot sees them, this many points across and down, on
    /// nothing; or nil when none of them is in view. With an aircraft it is the chase camera's view, and the aircraft is in it.
    func image(_ f: FlightModel, lens: Lens, aircraft: ChaseCamera.Aircraft? = nil, phosphor: Phosphor, width w: Int, height h: Int) -> CGImage? {
        // The view's own right, up and ahead, turned for the window looked through.
        let m = f.matrices.m1, turn = Double(Projection.viewTurn(f)) * 2 * .pi / 65536
        let bodyX = SIMD3(m[0], m[1], m[2]), up = SIMD3(m[3], m[4], m[5]), bodyZ = SIMD3(m[6], m[7], m[8])
        let right = bodyX * cos(turn) + bodyZ * sin(turn), ahead = bodyZ * cos(turn) - bodyX * sin(turn)
        // Straight ahead is not always the middle of the picture, from top to bottom.
        let sx = lens.fovX / (lens.width / 2), sy = lens.fovY / (lens.height / 2), oy = 1 - lens.cy / (lens.height / 2), near = 15.0
        let stage = aircraft == nil ? 0 : 1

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
        guard !seen.isEmpty || aircraft != nil, w > 0, h > 0 else { return nil }
        var key = [Double(f.xPlane), Double(f.yPlane), Double(f.zPlane), Double(f.viewDirection), phosphor == .classic ? 0 : phosphor == .green ? 1 : 2] + m
        if let a = aircraft {
            for v in [a.origin, a.axes.right, a.axes.up, a.axes.ahead] { key += [v.x, v.y, v.z] }
            key += [a.wheels, a.engineOn ? 1 : 0]
        }
        if let l = stages[stage].last, l.key == key, l.width == w, l.height == h { return l.image }
        guard let t = targets(stage, w, h), let commands = queue.makeCommandBuffer() else { return nil }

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

        /// A part of the Spitfire, which stands in the world by these axes from this place.
        func draw(_ part: Spitfire.Part, _ a: ChaseCamera.Axes, _ at: SIMD3<Double>, solid: Double = 1, shadow: Bool = false) {
            guard let s = spitfire, s.parts[part.rawValue].count > 0 else { return }
            let eye = SIMD3(Double(f.xPlane), Double(f.yPlane), Double(f.zPlane)), sun = Self.sun
            /// How far along v each point is from the eye. A shadow's points have first gone down the sun's light to the ground.
            func row(_ v: SIMD3<Double>, _ d: Double = 0) -> SIMD4<Float> {
                let u = shadow ? SIMD3(v.x, v.y - simd_dot(v, sun) / sun.y, v.z) : v
                return SIMD4(Float(simd_dot(u, a.right)), Float(simd_dot(u, a.up)), Float(simd_dot(u, a.ahead)), Float(simd_dot(u, at) - simd_dot(v, eye) + d))
            }
            func turned(_ v: SIMD3<Double>, _ w: Double) -> SIMD4<Float> {
                SIMD4(Float(simd_dot(v, a.right)), Float(simd_dot(v, a.up)), Float(simd_dot(v, a.ahead)), Float(w))
            }
            var frame = Frame()
            frame.view = simd_float4x4(rows: [row(right * sx), row(up * sy + ahead * oy), SIMD4(0, 0, 0, Float(near)), row(ahead)])
            frame.eye = turned(eye - at, 1)
            frame.haze = SIMD4(42000, Float(SceneryRenderer.farthest), Float(key[4]), 0)
            frame.sun = turned(sun, 0)
            frame.sky = turned(SIMD3(0, 1, 0), solid)
            e.setVertexBuffer(s.vertices, offset: 0, index: 0)
            e.setVertexBytes(&frame, length: MemoryLayout<Frame>.stride, index: 1)
            e.setFragmentBytes(&frame, length: MemoryLayout<Frame>.stride, index: 1)
            e.setFragmentTexture(s.picture, index: 0)
            e.setDepthStencilState(shadow ? shadowDepth : solidDepth)
            e.drawIndexedPrimitives(type: .triangle, indexCount: s.parts[part.rawValue].count, indexType: .uint32, indexBuffer: s.indices,
                                    indexBufferOffset: s.parts[part.rawValue].start * 4)
        }
        if let a = aircraft { draw(.outline, a.axes, a.origin, solid: max(0, 1 - a.origin.y / 1600), shadow: true) }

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

        if let a = aircraft {
            draw(.airframe, a.axes, a.origin)
            if a.wheels > 0 {
                // Each leg swings outwards on its hinge until it lies in the wing
                for (part, side) in [(Spitfire.Part.leftWheel, -1.0), (.rightWheel, 1)] {
                    let t = side * (1 - a.wheels) * 1.45
                    let leg = ChaseCamera.Axes(right: a.axes.right * cos(t) + a.axes.up * sin(t), up: a.axes.up * cos(t) - a.axes.right * sin(t), ahead: a.axes.ahead)
                    draw(part, leg, a.origin + (a.axes.right * side * 0.62 - a.axes.up * 0.50 + a.axes.ahead * 1.10) * Self.metre)
                }
            }
            draw(a.engineOn ? .disc : .blades, a.axes, a.origin)
            draw(.glass, a.axes, a.origin)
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
        stages[stage].last = (key, w, h, image)
        return image
    }

    // MARK: Pictures

    private func pictureBuffer(_ length: Int) -> MTLBuffer? {
        spareLock.lock()
        defer { spareLock.unlock() }
        if let i = spare.lastIndex(where: { $0.length == length }) { return spare.remove(at: i) }
        return device.makeBuffer(length: length, options: .storageModeShared)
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
            // Enough for both views; those of a size no longer used go first
            h.owner.spare.append(h.buffer)
            if h.owner.spare.count > 5 { h.owner.spare.removeFirst() }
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

struct Frame { float4x4 view; float4 eye, haze, sun, sky; };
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
    o.colour = c.a == 129 ? (float3(c.rgb) - 128) / 127 : linear(float3(c.rgb) / 255);  // which way it faces, on the Spitfire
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
    if (in.kind == 129) {  // the Spitfire turns in the light, so its light is worked out here
        float3 n = normalize(in.colour), halfway = normalize(f.sun.xyz + normalize(f.eye.xyz - in.p));
        float lit = 0.62 + 0.30 * dot(n, f.sky.xyz) + 1.10 * max(0.0, dot(n, f.sun.xyz));
        c = stored * lit + 0.10 * pow(max(0.0, dot(n, halfway)), 24);
    }
    c = coded(mix(float3(0.29, 0.45, 0.31), c, clear));
    if (f.haze.z > 0) {
        float grey = dot(c, float3(0.299, 0.587, 0.114));
        c = f.haze.z == 1 ? grey * float3(0.18, 1.0, 0.28) : grey * float3(1.0, 0.72, 0.16);
    }
    there *= in.cover * f.sky.w;
    return float4(c * there, there);
}
"""
