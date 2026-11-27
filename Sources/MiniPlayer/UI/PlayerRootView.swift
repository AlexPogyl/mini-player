import AppKit
import SwiftUI

struct PlayerRootView: View {
    @Bindable var model: PlayerModel
    @Bindable var settings: Settings
    @Bindable var volume: SystemVolume
    @Bindable var output: AudioOutputManager
    let coordinator: PlayerWindowController

    @State private var dragStartMouse: CGPoint?
    @State private var dragStartOrigin: CGPoint?
    @State private var didDetach = false

    var body: some View {
        content
            .environment(\.playerPalette, PlayerPalette(style: settings.glassStyle))
            .padding(WindowMetrics.shadowMargin)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .simultaneousGesture(dragGesture)
    }

    @ViewBuilder
    private var content: some View {
        switch model.presentation {
        case .tile:
            TileView(
                model: model,
                settings: settings,
                volume: volume,
                output: output,
                onSettings: coordinator.openSettings,
                onClose: coordinator.hideTile
            )
        case .pill:
            PillView(
                model: model,
                settings: settings,
                onClose: coordinator.hidePillToMenuBar,
                onSettings: coordinator.openSettings
            )
        case .statusOnly:
            Color.clear
        }
    }

    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 3, coordinateSpace: .global)
            .onChanged { _ in
                guard model.presentation != .statusOnly, !model.isScrubbing else { return }
                let mouse = NSEvent.mouseLocation

                if dragStartMouse == nil {
                    let overPillControls = model.presentation == .pill && model.isHoveringPillControls
                    let overTileControls = model.presentation == .tile && model.isHoveringTileControls
                    guard !overPillControls, !overTileControls else { return }

                    // Geometric fallback: never start a window drag from the
                    // trailing controls, even if the hover event didn't arrive
                    // yet (e.g. the controls just faded in under the cursor).
                    if model.presentation == .pill {
                        let card = coordinator.panelFrame.insetBy(
                            dx: WindowMetrics.shadowMargin,
                            dy: WindowMetrics.shadowMargin
                        )
                        if mouse.x > card.maxX - 165 { return }
                    }
                    dragStartMouse = mouse
                    dragStartOrigin = coordinator.panelFrame.origin
                    didDetach = model.presentation == .pill
                }
                guard let start = dragStartMouse, var origin = dragStartOrigin else { return }
                let dx = mouse.x - start.x
                let dy = mouse.y - start.y

                if model.presentation == .tile && !didDetach {
                    guard hypot(dx, dy) > 7 else { return }
                    didDetach = true
                    coordinator.detachToPill(around: mouse)
                    dragStartMouse = mouse
                    dragStartOrigin = coordinator.panelFrame.origin
                    return
                }

                if model.presentation == .pill {
                    origin.x += dx
                    origin.y += dy
                    coordinator.movePanel(to: origin)
                }
            }
            .onEnded { _ in
                if model.presentation == .pill {
                    coordinator.commitPillPosition()
                }
                dragStartMouse = nil
                dragStartOrigin = nil
                didDetach = false
            }
    }
}
