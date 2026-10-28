import SwiftUI
import SceneKit
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

/// "How to do it": a 3D figure doing the rep on a loop, with tempo and cues.
struct FormGuideSheet: View {
    @Environment(\.dismiss) private var dismiss
    let move: FormMove
    var exerciseName: String? = nil

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        SectionLabel(text: "How to do it")
                        Text(exerciseName ?? move.title)
                            .font(.daily(size: 28, weight: .heavy))
                            .foregroundStyle(Palette.ink)
                    }
                    Spacer()
                    Button("Done") { dismiss() }
                        .font(.daily(.headline))
                        .foregroundStyle(Palette.gymText)
                }
                .padding(.top, 12)

                RepFigureView(move: move)
                    .frame(height: 340)
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))

                HStack(spacing: 8) {
                    Image(systemName: "metronome.fill").foregroundStyle(Palette.gym)
                    Text(move.tempoLabel)
                        .font(.daily(.subheadline).weight(.bold))
                        .foregroundStyle(Palette.ink)
                    Spacer()
                    Text("Drag to turn")
                        .font(.daily(.caption))
                        .foregroundStyle(Palette.muted)
                }

                VStack(alignment: .leading, spacing: 10) {
                    SectionLabel(text: "Cues")
                    ForEach(Array(move.cues.enumerated()), id: \.offset) { index, cue in
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Text("\(index + 1)")
                                .font(.daily(.caption).weight(.heavy))
                                .foregroundStyle(Palette.onAccent)
                                .frame(width: 22, height: 22)
                                .background(Palette.gym, in: Circle())
                            Text(cue)
                                .font(.daily(.subheadline))
                                .foregroundStyle(Palette.ink)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .card()

                Text("A guide to the movement, not a substitute for a coach. Stop if something hurts.")
                    .font(.daily(.caption))
                    .foregroundStyle(Palette.muted)
            }
            .padding(16)
        }
        .background(Palette.bg.ignoresSafeArea())
        .presentationDragIndicator(.visible)
    }
}

/// The looping 3D figure. Drag to orbit; with Reduce Motion on it holds the start pose until tapped.
struct RepFigureView: View {
    let move: FormMove
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        RepFigureScene(move: move, dark: scheme == .dark, startPaused: reduceMotion)
            .id("\(move.rawValue)-\(scheme == .dark)")
    }
}

private struct RepFigureScene: View {
    @State private var stage: RepStage
    @State private var playing: Bool

    init(move: FormMove, dark: Bool, startPaused: Bool) {
        _stage = State(initialValue: RepStage(move: move, dark: dark))
        _playing = State(initialValue: !startPaused)
    }

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            SceneView(scene: stage.scene, pointOfView: stage.camera,
                      options: [.allowsCameraControl, .rendersContinuously], delegate: stage)
            Button {
                playing.toggle()
                stage.playing = playing
            } label: {
                Image(systemName: playing ? "pause.fill" : "play.fill")
                    .font(.daily(size: 15, weight: .bold))
                    .foregroundStyle(Palette.ink)
                    .frame(width: 40, height: 40)
                    .background(Palette.card, in: Circle())
            }
            .buttonStyle(.plain)
            .padding(12)
            .accessibilityLabel(playing ? "Pause" : "Play")
        }
        .onAppear { stage.playing = playing }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(stage.move.title) demonstration")
    }
}

/// Builds the scene and moves the figure every frame.
final class RepStage: NSObject, SCNSceneRendererDelegate {
    let move: FormMove
    let scene = SCNScene()
    let camera = SCNNode()
    /// Read on the render thread; a plain flag is fine here.
    var playing = true

    private var bones: [(node: SCNNode, from: KeyPath<FormSkeleton, SIMD2<Double>>, to: KeyPath<FormSkeleton, SIMD2<Double>>, z: Double)] = []
    private let headNode = SCNNode()
    private let propNode = SCNNode()
    private var clockStart: TimeInterval?
    private var pausedAt: Double = 0

    init(move: FormMove, dark: Bool) {
        self.move = move
        super.init()
        build(dark: dark)
        pose(move.skeleton(at: 0))
    }

    private func color(_ c: Color, dark: Bool) -> Any {
        #if canImport(UIKit)
        return UIColor(c).resolvedColor(with: UITraitCollection(userInterfaceStyle: dark ? .dark : .light))
        #else
        var out = NSColor(c)
        NSAppearance(named: dark ? .darkAqua : .aqua)?.performAsCurrentDrawingAppearance {
            out = NSColor(c).usingColorSpace(.sRGB) ?? NSColor(c)
        }
        return out
        #endif
    }

    private func material(_ c: Color, dark: Bool) -> SCNMaterial {
        let m = SCNMaterial()
        m.diffuse.contents = color(c, dark: dark)
        m.lightingModel = .physicallyBased
        m.roughness.contents = 0.6
        return m
    }

    private func build(dark: Bool) {
        scene.background.contents = color(Palette.card, dark: dark)
        let body = material(Palette.gym, dark: dark)
        let gear = material(Palette.ink, dark: dark)
        let ground = material(Palette.card2, dark: dark)

        // Floor
        let floor = SCNNode(geometry: SCNBox(width: 4, height: 0.02, length: 2, chamferRadius: 0))
        floor.geometry?.materials = [ground]
        floor.simdPosition = [0, -0.01, 0]
        scene.rootNode.addChildNode(floor)

        // Bones: legs and arms on both sides, torso in the middle.
        func add(_ radius: CGFloat, _ from: KeyPath<FormSkeleton, SIMD2<Double>>, _ to: KeyPath<FormSkeleton, SIMD2<Double>>, z: Double) {
            // Bones keep their length through the rep, so the capsule is sized once.
            let start = FormSkeleton(move.start)
            let length = CGFloat(simd_length(start[keyPath: to] - start[keyPath: from]))
            let node = SCNNode(geometry: SCNCapsule(capRadius: radius, height: max(length + radius * 2, radius * 2.01)))
            node.geometry?.materials = [body]
            scene.rootNode.addChildNode(node)
            bones.append((node, from, to, z))
        }
        for z in [-0.11, 0.11] {
            add(0.055, \.ankle, \.knee, z: z)
            add(0.07, \.knee, \.hip, z: z)
            add(0.035, \.ankle, \.toe, z: z)
        }
        add(0.13, \.hip, \.shoulder, z: 0)
        for z in [-0.2, 0.2] {
            add(0.045, \.shoulder, \.elbow, z: z)
            add(0.038, \.elbow, \.wrist, z: z)
        }
        headNode.geometry = SCNSphere(radius: 0.11)
        headNode.geometry?.materials = [body]
        scene.rootNode.addChildNode(headNode)

        // What's in the hands.
        switch move.prop {
        case .barbell:
            let bar = SCNNode(geometry: SCNCylinder(radius: 0.015, height: 1.5))
            bar.geometry?.materials = [gear]
            bar.eulerAngles.x = .pi / 2
            propNode.addChildNode(bar)
            for z in [-0.6, 0.6] {
                let plate = SCNNode(geometry: SCNCylinder(radius: 0.22, height: 0.05))
                plate.geometry?.materials = [gear]
                plate.eulerAngles.x = .pi / 2
                plate.simdPosition = [0, 0, Float(z)]
                propNode.addChildNode(plate)
            }
        case .dumbbells:
            for z in [-0.2, 0.2] {
                let bell = SCNNode(geometry: SCNCylinder(radius: 0.012, height: 0.2))
                bell.geometry?.materials = [gear]
                bell.eulerAngles.x = .pi / 2
                bell.simdPosition = [0, 0, Float(z)]
                propNode.addChildNode(bell)
                for end in [-0.08, 0.08] {
                    let weight = SCNNode(geometry: SCNCylinder(radius: 0.05, height: 0.04))
                    weight.geometry?.materials = [gear]
                    weight.eulerAngles.x = .pi / 2
                    weight.simdPosition = [0, 0, Float(z + end)]
                    propNode.addChildNode(weight)
                }
            }
        case .none:
            break
        }
        scene.rootNode.addChildNode(propNode)

        if move.hasBench {
            let skeleton = FormSkeleton(move.start)
            let bench = SCNNode(geometry: SCNBox(width: 1.2, height: 0.08, length: 0.32, chamferRadius: 0.02))
            bench.geometry?.materials = [gear]
            let centerX = (skeleton.hip.x + skeleton.head.x) / 2
            bench.simdPosition = [Float(centerX), Float(skeleton.hip.y - 0.17), 0]
            scene.rootNode.addChildNode(bench)
            let leg = SCNNode(geometry: SCNBox(width: 0.06, height: CGFloat(skeleton.hip.y - 0.2), length: 0.06, chamferRadius: 0))
            leg.geometry?.materials = [gear]
            leg.simdPosition = [Float(centerX), Float((skeleton.hip.y - 0.2) / 2), 0]
            scene.rootNode.addChildNode(leg)
        }
        if move.hasPullUpBar {
            let bar = SCNNode(geometry: SCNCylinder(radius: 0.02, height: 1.2))
            bar.geometry?.materials = [gear]
            bar.eulerAngles.x = .pi / 2
            bar.simdPosition = [Float(move.start.at.x), Float(move.start.at.y), 0]
            scene.rootNode.addChildNode(bar)
        }

        // Light and camera: a three-quarter view centered on the figure.
        let key = SCNNode()
        key.light = SCNLight()
        key.light?.type = .directional
        key.light?.intensity = 900
        key.eulerAngles = SCNVector3(-0.9, 0.6, 0)
        scene.rootNode.addChildNode(key)
        let fill = SCNNode()
        fill.light = SCNLight()
        fill.light?.type = .ambient
        fill.light?.intensity = 450
        scene.rootNode.addChildNode(fill)

        let points = FormSkeleton(move.start).all + FormSkeleton(move.end).all
        let xs = points.map(\.x), ys = points.map(\.y)
        let center = SIMD3<Float>(Float((xs.min()! + xs.max()!) / 2), Float((ys.min()! + ys.max()!) / 2), 0)
        let span = Float(max(xs.max()! - xs.min()!, ys.max()! - ys.min()!, 1.2))
        camera.camera = SCNCamera()
        camera.camera?.fieldOfView = 40
        camera.simdPosition = center + SIMD3<Float>(span * 0.9, span * 0.35, span * 1.5)
        camera.simdLook(at: center)
        scene.rootNode.addChildNode(camera)
    }

    private func pose(_ s: FormSkeleton) {
        for bone in bones {
            let a = s[keyPath: bone.from], b = s[keyPath: bone.to]
            let p = SIMD3<Float>(Float(a.x), Float(a.y), Float(bone.z))
            let q = SIMD3<Float>(Float(b.x), Float(b.y), Float(bone.z))
            let length = simd_length(q - p)
            bone.node.simdPosition = (p + q) / 2
            // Capsules run along y; turn y to point from p to q.
            if length > 0 {
                bone.node.simdOrientation = simd_quatf(from: [0, 1, 0], to: simd_normalize(q - p))
            }
        }
        headNode.simdPosition = [Float(s.head.x), Float(s.head.y), 0]
        propNode.simdPosition = [Float(s.wrist.x), Float(s.wrist.y), 0]
    }

    func renderer(_ renderer: SCNSceneRenderer, updateAtTime time: TimeInterval) {
        if clockStart == nil { clockStart = time }
        let elapsed: Double
        if playing {
            elapsed = time - (clockStart ?? time)
            pausedAt = elapsed
        } else {
            clockStart = time - pausedAt
            elapsed = pausedAt
        }
        pose(move.skeleton(at: move.blend(at: elapsed)))
    }
}
