//
//  WatchApp.swift
//  Flappy Bird (watchOS)
//

import SpriteKit
import SwiftUI
import WatchKit

@main
struct WatchApp: App {
    init() {
        Theme.loadChosen()
    }

    var body: some Scene {
        WindowGroup {
            WatchGameView()
        }
    }
}

struct WatchGameView: View {

    @Environment(\.scenePhase) private var scenePhase
    @State private var scene = Self.makeScene()
    @State private var isTouching = false

    var body: some View {
        GeometryReader { geometry in
            SpriteView(scene: scene, preferredFramesPerSecond: 60)
                .gesture(
                    // Fires on touch down. A tap gesture would wait for the
                    // finger to lift, which feels laggy.
                    DragGesture(minimumDistance: 0)
                        .onChanged { touch in
                            guard !isTouching else { return }
                            isTouching = true

                            scene.handleTap(
                                atFraction: CGPoint(
                                    x: touch.location.x / geometry.size.width,
                                    y: touch.location.y / geometry.size.height
                                )
                            )
                        }
                        .onEnded { _ in isTouching = false }
                )
        }
        // Makes a new view for a new scene.
        .id(ObjectIdentifier(scene))
        .onAppear {
            GameScene.replaceScene = { scene = Self.makeScene() }
        }
        .ignoresSafeArea()
        // Hides the clock. This has to be on from launch: watchOS ignores
        // later changes, so it can't be limited to rounds.
        ._statusBarHidden(true)
        .onChange(of: scenePhase) { phase in
            if phase != .active {
                isTouching = false
                scene.pauseGame()
            }
        }
    }

    private static func makeScene() -> GameScene {
        let screen = WKInterfaceDevice.current().screenBounds.size
        let height: CGFloat = 768

        let scene = GameScene(
            size: CGSize(
                width: (height * screen.width / screen.height).rounded(),
                height: height
            )
        )
        scene.scaleMode = .aspectFill

        GameScene.hitButton = false
        scene.setUp()
        scene.zoomIn()
        return scene
    }
}
