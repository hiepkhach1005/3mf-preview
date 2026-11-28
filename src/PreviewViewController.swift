import Cocoa
import Quartz
import SceneKit

/// SCNView where the scroll wheel / two-finger scroll zooms toward the orbit target
/// (SceneKit's default maps scrolling to panning).
final class ZoomSCNView: SCNView {
    override func scrollWheel(with event: NSEvent) {
        guard let cam = pointOfView else { return super.scrollWheel(with: event) }
        var dy = event.scrollingDeltaY
        if !event.hasPreciseScrollingDeltas { dy *= 8 } // mouse wheel notches
        if dy == 0 { return }
        let target = simd_float3(defaultCameraController.target)
        let pos = cam.simdWorldPosition
        let offset = pos - target
        let dist = simd_length(offset)
        guard dist > 0 else { return }
        let zf = Float(cam.camera?.zFar ?? 1000)
        let newDist = min(max(dist * powf(0.99, Float(dy)), zf * 0.0005), zf * 0.5)
        cam.simdWorldPosition = target + offset / dist * newDist
    }
}

/// Space-bar preview: interactive 3D view of the model with a plate picker.
final class PreviewViewController: NSViewController, QLPreviewingController {
    private let scnView = ZoomSCNView()
    private var picker: NSSegmentedControl?
    private var doc: ThreeMFDocument?
    private var sceneCache: [Int: SCNScene] = [:]
    private let spinner = NSProgressIndicator()
    private let work = DispatchQueue(label: "threemf.preview", qos: .userInitiated)

    override func loadView() {
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 900, height: 680))
        root.wantsLayer = true
        root.appearance = NSAppearance(named: .aqua)
        scnView.translatesAutoresizingMaskIntoConstraints = false
        scnView.allowsCameraControl = true
        scnView.autoenablesDefaultLighting = false
        scnView.antialiasingMode = .multisampling4X
        scnView.backgroundColor = NSColor(calibratedRed: 0.86, green: 0.87, blue: 0.89, alpha: 1)
        root.addSubview(scnView)
        spinner.style = .spinning
        spinner.isDisplayedWhenStopped = false
        spinner.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(spinner)
        NSLayoutConstraint.activate([
            scnView.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            scnView.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            scnView.topAnchor.constraint(equalTo: root.topAnchor),
            scnView.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            spinner.centerXAnchor.constraint(equalTo: root.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: root.centerYAnchor),
        ])
        preferredContentSize = root.frame.size
        view = root
    }

    func preparePreviewOfFile(at url: URL, completionHandler handler: @escaping (Error?) -> Void) {
        spinner.startAnimation(nil)
        work.async { [weak self] in
            guard let self else { return }
            guard let doc = ThreeMFDocument(url: url) else {
                let img = ZipThumb.thumbnail(at: url).flatMap(NSImage.init(data:))
                DispatchQueue.main.async {
                    self.spinner.stopAnimation(nil)
                    if let img { self.showImage(img); handler(nil) }
                    else { handler(NSError(domain: "3MFPreview", code: 1)) }
                }
                return
            }
            self.doc = doc
            let scene = self.buildScene(doc.plates[0])
            self.sceneCache[0] = scene
            DispatchQueue.main.async {
                self.spinner.stopAnimation(nil)
                self.scnView.scene = scene
                self.scnView.pointOfView = scene.rootNode.childNode(withName: "camera", recursively: false)
                if doc.plates.count > 1 { self.addPicker(doc.plates.map(\.name)) }
                handler(nil)
            }
        }
    }

    private func showImage(_ img: NSImage) {
        scnView.isHidden = true
        let iv = NSImageView(image: img)
        iv.imageScaling = .scaleProportionallyUpOrDown
        iv.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(iv)
        NSLayoutConstraint.activate([
            iv.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            iv.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            iv.topAnchor.constraint(equalTo: view.topAnchor),
            iv.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
    }

    private func addPicker(_ names: [String]) {
        let seg = NSSegmentedControl(labels: names, trackingMode: .selectOne, target: self, action: #selector(plateChanged(_:)))
        seg.selectedSegment = 0
        seg.segmentStyle = .rounded
        seg.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(seg)
        NSLayoutConstraint.activate([
            seg.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            seg.topAnchor.constraint(equalTo: view.topAnchor, constant: 12),
            seg.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 12),
        ])
        picker = seg
    }

    @objc private func plateChanged(_ sender: NSSegmentedControl) {
        let idx = sender.selectedSegment
        guard let doc, idx >= 0, idx < doc.plates.count else { return }
        if let s = sceneCache[idx] { show(s); return }
        spinner.startAnimation(nil)
        sender.isEnabled = false
        work.async { [weak self] in
            guard let self else { return }
            let scene = self.buildScene(doc.plates[idx])
            DispatchQueue.main.async {
                self.sceneCache[idx] = scene
                self.spinner.stopAnimation(nil)
                sender.isEnabled = true
                if sender.selectedSegment == idx { self.show(scene) }
            }
        }
    }

    private func show(_ scene: SCNScene) {
        scnView.scene = scene
        scnView.pointOfView = scene.rootNode.childNode(withName: "camera", recursively: false)
    }

    // MARK: Scene

    private func buildScene(_ plate: Plate) -> SCNScene {
        let (meshes, lo, hi) = doc!.flatten(plate: plate)
        let scene = SCNScene()
        let size = hi - lo
        let center = (lo + hi) / 2
        let radius = max(length(size) / 2, 1)

        // 3MF is Z-up in millimetres; SceneKit is Y-up. Center the model on the plate.
        let content = SCNNode()
        content.eulerAngles.x = -.pi / 2
        content.position = SCNVector3(-CGFloat(center.x), -CGFloat(lo.z), CGFloat(center.y))
        for m in meshes where !m.positions.isEmpty {
            content.addChildNode(SCNNode(geometry: Self.geometry(m)))
        }
        scene.rootNode.addChildNode(content)

        // Build plate
        let pw = CGFloat(max(size.x, size.y, 20)) * 1.25
        let bed = SCNBox(width: pw, height: CGFloat(radius) * 0.02, length: pw, chamferRadius: pw * 0.03)
        let bm = SCNMaterial()
        bm.diffuse.contents = NSColor(calibratedWhite: 0.62, alpha: 1)
        bm.roughness.contents = 0.9
        bed.materials = [bm]
        let bedNode = SCNNode(geometry: bed)
        bedNode.position.y = -bed.height / 2 - 0.01
        scene.rootNode.addChildNode(bedNode)

        // Lights
        let amb = SCNNode(); amb.light = SCNLight(); amb.light!.type = .ambient
        amb.light!.intensity = 450
        scene.rootNode.addChildNode(amb)
        for (dir, inten) in [(SIMD3<Float>(-0.6, -1, -0.5), 800.0), (SIMD3<Float>(0.7, -0.4, 0.8), 350.0)] {
            let l = SCNNode(); l.light = SCNLight(); l.light!.type = .directional
            l.light!.intensity = CGFloat(inten)
            l.simdLook(at: dir, up: SIMD3(0, 1, 0), localFront: SIMD3(0, 0, -1))
            scene.rootNode.addChildNode(l)
        }

        // Camera
        let cam = SCNNode()
        cam.name = "camera"
        cam.camera = SCNCamera()
        cam.camera!.zNear = Double(radius) * 0.01
        cam.camera!.zFar = Double(radius) * 40
        cam.camera!.fieldOfView = 35
        let target = SCNVector3(0, CGFloat(size.z) / 2, 0)
        let d = CGFloat(radius) * 3.2
        cam.position = SCNVector3(d * 0.55, CGFloat(size.z) / 2 + d * 0.45, d * 0.7)
        cam.look(at: target)
        // Headlight that follows the camera so the visible side is always lit.
        let head = SCNLight(); head.type = .directional; head.intensity = 450
        cam.light = head
        scene.rootNode.addChildNode(cam)
        DispatchQueue.main.async { self.scnView.defaultCameraController.target = target }
        return scene
    }

    private static func geometry(_ m: FlatMesh) -> SCNGeometry {
        let n = m.positions.count
        let stride = MemoryLayout<SIMD3<Float>>.stride
        let pd = m.positions.withUnsafeBytes { Data($0) }
        let nd = m.normals.withUnsafeBytes { Data($0) }
        let vs = SCNGeometrySource(data: pd, semantic: .vertex, vectorCount: n, usesFloatComponents: true,
                                   componentsPerVector: 3, bytesPerComponent: 4, dataOffset: 0, dataStride: stride)
        let ns = SCNGeometrySource(data: nd, semantic: .normal, vectorCount: n, usesFloatComponents: true,
                                   componentsPerVector: 3, bytesPerComponent: 4, dataOffset: 0, dataStride: stride)
        var idx = [UInt32](repeating: 0, count: n)
        for i in 0..<n { idx[i] = UInt32(i) }
        let el = SCNGeometryElement(data: idx.withUnsafeBytes { Data($0) }, primitiveType: .triangles,
                                    primitiveCount: n / 3, bytesPerIndex: 4)
        let g = SCNGeometry(sources: [vs, ns], elements: [el])
        let mat = SCNMaterial()
        mat.lightingModel = .blinn
        // Very dark filaments (e.g. black) would render as a flat silhouette: lift them to a readable charcoal.
        var c = m.color
        let lum = 0.2126 * c.x + 0.7152 * c.y + 0.0722 * c.z
        if lum < 0.25 { let k: Float = (0.25 - lum) / 0.25 * 0.22; c = c * (1 - k) + SIMD4(repeating: k) }
        mat.diffuse.contents = NSColor(calibratedRed: CGFloat(c.x), green: CGFloat(c.y), blue: CGFloat(c.z), alpha: 1)
        mat.specular.contents = NSColor(calibratedWhite: 0.35, alpha: 1)
        mat.shininess = 0.3
        mat.isDoubleSided = true
        g.materials = [mat]
        return g
    }
}
