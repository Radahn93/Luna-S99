import SwiftUI
import Metal
import MetalKit
import QuartzCore
import S99Core

/// Starts ripples without going through SwiftUI state: a click already changes enough views.
@MainActor
final class RippleSource {
    fileprivate weak var view: RippleView?

    func start(_ wave: RippleShader.Uniforms) { view?.start(wave) }
}

/// Transparent sheet over the keyboard on which the liquid glass wave is drawn.
struct RippleSheet: NSViewRepresentable {
    let source: RippleSource
    /// Freezes one moment for stills.
    var frozen: (uniforms: RippleShader.Uniforms, time: Double)?

    func makeNSView(context: Context) -> RippleView {
        let view = RippleView()
        source.view = view
        return view
    }

    func updateNSView(_ view: RippleView, context: Context) {
        source.view = view
        view.frozen = frozen
    }
}

final class RippleView: NSView {
    var frozen: (uniforms: RippleShader.Uniforms, time: Double)? { didSet { needsLayout = true } }
    private let metalLayer = CAMetalLayer()
    private var wave: RippleWave?

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        metalLayer.isOpaque = false
        metalLayer.isHidden = true
        metalLayer.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        layer?.addSublayer(metalLayer)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("not used") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        let scale = window?.backingScaleFactor ?? 2
        let size = CGSize(width: (bounds.width * scale).rounded(), height: (bounds.height * scale).rounded())
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        metalLayer.frame = bounds
        metalLayer.contentsScale = scale
        if size.width >= 1, size.height >= 1 {
            metalLayer.drawableSize = size
            if let frozen { layer?.contents = RippleShader.shared?.still(of: frozen.uniforms, at: frozen.time, size: size) }
        }
        CATransaction.commit()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window != nil else { wave?.stop(); return }
        needsLayout = true
        guard wave == nil else { return }
        // Ready before the first click, without holding up the window for it.
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let shader = RippleShader.shared
            DispatchQueue.main.async {
                guard let self, let shader, self.wave == nil else { return }
                self.wave = RippleWave(layer: self.metalLayer, shader: shader)
            }
        }
    }

    func start(_ uniforms: RippleShader.Uniforms) {
        guard frozen == nil, bounds.width > 1 else { return }
        wave?.start(uniforms)
    }
}

/// Runs one wave after another on its own thread, so that neither the interface waits for the graphics
/// card nor the wave for the interface.
private final class RippleWave: NSObject, CAMetalDisplayLinkDelegate, @unchecked Sendable {
    private let shader: RippleShader
    private let layer: CAMetalLayer
    private let link: CAMetalDisplayLink
    private let lock = NSLock()
    private var aim = RippleShader.Uniforms()
    private var began: CFTimeInterval?

    private static let runLoop: CFRunLoop = {
        final class Box: @unchecked Sendable { var loop: CFRunLoop? }
        let box = Box(), ready = DispatchSemaphore(value: 0)
        let thread = Thread {
            box.loop = CFRunLoopGetCurrent()
            // Keeps the loop alive while no wave is running.
            RunLoop.current.add(NSMachPort(), forMode: .common)
            ready.signal()
            while true { autoreleasepool { _ = RunLoop.current.run(mode: .default, before: .distantFuture) } }
        }
        thread.name = "Ripple"
        thread.qualityOfService = .userInteractive
        thread.start()
        ready.wait()
        return box.loop!
    }()

    init(layer: CAMetalLayer, shader: RippleShader) {
        self.shader = shader
        self.layer = layer
        layer.device = shader.device
        layer.pixelFormat = .bgra8Unorm
        layer.framebufferOnly = true
        link = CAMetalDisplayLink(metalLayer: layer)
        super.init()
        link.delegate = self
        link.isPaused = true
        onThread { $0.link.add(to: .current, forMode: .default) }
    }

    deinit { link.invalidate() }

    func start(_ uniforms: RippleShader.Uniforms) {
        lock.lock()
        aim = uniforms
        began = CACurrentMediaTime()
        lock.unlock()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.isHidden = false
        CATransaction.commit()
        onThread { $0.link.isPaused = false }
    }

    func stop() {
        lock.lock()
        began = nil
        lock.unlock()
        onThread { $0.link.isPaused = true }
    }

    private func onThread(_ work: @escaping (RippleWave) -> Void) {
        CFRunLoopPerformBlock(Self.runLoop, CFRunLoopMode.defaultMode.rawValue) { [weak self] in if let self { work(self) } }
        CFRunLoopWakeUp(Self.runLoop)
    }

    func metalDisplayLink(_ link: CAMetalDisplayLink, needsUpdate update: CAMetalDisplayLink.Update) {
        lock.lock()
        var uniforms = aim
        let time = began.map { max(0, update.targetPresentationTimestamp - $0) } ?? RippleShader.duration
        let isOver = time >= RippleShader.duration
        if isOver { began = nil }
        lock.unlock()
        uniforms.move(to: time)
        // The last frame is empty, so nothing is left on the sheet.
        shader.draw(isOver ? nil : uniforms, on: update.drawable)
        guard isOver else { return }
        link.isPaused = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.lock.lock()
            let isIdle = self.began == nil
            self.lock.unlock()
            guard isIdle else { return }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            self.layer.isHidden = true
            CATransaction.commit()
        }
    }
}

final class RippleShader: @unchecked Sendable {
    static let duration = 1.05

    struct Uniforms {
        var board = SIMD2(Float(S99ArtworkGeometry.size.width), Float(S99ArtworkGeometry.size.height))
        var centre = SIMD2<Float>(0, 0)
        var halfSize = SIMD2<Float>(0, 0)
        var time: Float = 0
        var duration = Float(RippleShader.duration)
        var light = SIMD4<Float>(0.80, 0.93, 1.0, 1)
        var shade = SIMD4<Float>(0.01, 0.015, 0.045, 0)
        /// Not read by the shader.
        var leastShade: Float = 0

        init() {}

        /// - Parameter shade: how dark the board is at least, whatever the click does to it
        init(cap: S99KeycapGeometry, shade: Double) {
            leastShade = Float(shade)
            centre = SIMD2(Float(cap.base.midX), Float(cap.base.midY))
            halfSize = SIMD2(Float(cap.base.width / 2), Float(cap.base.height / 2))
        }

        /// Also follows the veil that the stage lays over the board after a click.
        mutating func move(to seconds: Double) {
            time = Float(seconds)
            let settle = max(0, min(1, (seconds - 0.16) / 0.95)), eased = settle * settle * (3 - 2 * settle)
            shade.w = max(leastShade, Float(seconds < 0.09 ? 0.58 * seconds / 0.09 : 0.58 - 0.34 * eased))
        }
    }

    /// Nil where Metal is missing; the key is then lifted without a wave.
    static let shared = RippleShader()

    /// Loads the shader and the artwork before the first click needs them.
    static func prepare() { DispatchQueue.global(qos: .userInitiated).async { _ = shared } }

    let device: MTLDevice
    private let queue: MTLCommandQueue
    private let pipeline: MTLRenderPipelineState
    private let artwork: MTLTexture

    private init?() {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(),
              let url = Bundle.main.url(forResource: "Ripple", withExtension: "metallib") ?? Bundle.module.url(forResource: "Ripple", withExtension: "metallib"),
              let library = try? device.makeLibrary(URL: url), let image = KeyboardArtwork.image,
              let artwork = try? MTKTextureLoader(device: device).newTexture(cgImage: image, options: [
                  .SRGB: false, .generateMipmaps: true, .textureStorageMode: MTLStorageMode.private.rawValue
              ])
        else { return nil }
        let description = MTLRenderPipelineDescriptor()
        description.vertexFunction = library.makeFunction(name: "rippleVertex")
        description.fragmentFunction = library.makeFunction(name: "rippleFragment")
        description.colorAttachments[0].pixelFormat = .bgra8Unorm
        guard let pipeline = try? device.makeRenderPipelineState(descriptor: description) else { return nil }
        self.device = device
        self.queue = queue
        self.pipeline = pipeline
        self.artwork = artwork
    }

    func draw(_ uniforms: Uniforms?, on drawable: CAMetalDrawable) {
        guard let buffer = encode(uniforms, into: drawable.texture) else { return }
        #if DEBUG
        if uniforms != nil {
            drawable.addPresentedHandler { ClickTiming.noteFrame(at: $0.presentedTime) }
            buffer.addCompletedHandler { ClickTiming.noteCost($0.gpuEndTime - $0.gpuStartTime) }
        }
        #endif
        buffer.present(drawable)
        buffer.commit()
    }

    private func encode(_ uniforms: Uniforms?, into target: MTLTexture) -> MTLCommandBuffer? {
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        guard let buffer = queue.makeCommandBuffer(), let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return nil }
        if var uniforms {
            encoder.setRenderPipelineState(pipeline)
            encoder.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 0)
            encoder.setFragmentTexture(artwork, index: 0)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        }
        encoder.endEncoding()
        return buffer
    }

    /// One moment as an ordinary picture.
    func still(of uniforms: Uniforms, at time: Double, size: CGSize) -> CGImage? {
        let width = Int(size.width), height = Int(size.height)
        let description = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
        description.usage = .renderTarget
        description.storageMode = .managed
        var uniforms = uniforms
        uniforms.move(to: time)
        guard let texture = device.makeTexture(descriptor: description), let buffer = encode(uniforms, into: texture), let blit = buffer.makeBlitCommandEncoder() else { return nil }
        blit.synchronize(resource: texture)
        blit.endEncoding()
        buffer.commit()
        buffer.waitUntilCompleted()
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        texture.getBytes(&pixels, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        let info = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue).union(.byteOrder32Little)
        return CGDataProvider(data: Data(pixels) as CFData).flatMap {
            CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                    bitmapInfo: info, provider: $0, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        }
    }
}
