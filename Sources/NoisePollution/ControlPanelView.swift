import SwiftUI

/// Contents of the menu bar popover.
struct ControlPanelView: View {
    @Bindable var controller: NoiseController

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Divider().padding(.vertical, 10)
            noisePicker
            Divider().padding(.vertical, 10)
            volumeSection
            Divider().padding(.vertical, 10)
            footer
        }
        .padding(14)
        .frame(width: 268)
        .onAppear { controller.refreshLaunchAtLogin() }
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text("Noise Pollution")
                    .font(.headline)
                Text(controller.isPlaying ? "Playing \(controller.kind.displayName)" : "Stopped")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .contentTransition(.numericText())
            }
            Spacer()
            Button {
                controller.toggle()
            } label: {
                Image(systemName: controller.isPlaying ? "stop.fill" : "play.fill")
                    .font(.system(size: 13, weight: .bold))
                    .frame(width: 30, height: 26)
            }
            .buttonStyle(.borderedProminent)
            .tint(controller.isPlaying ? .secondary : .accentColor)
            .help(controller.isPlaying ? "Stop" : "Play")
            .keyboardShortcut(.space, modifiers: [])
        }
    }

    // MARK: - Noise type

    private var noisePicker: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(NoiseKind.allCases) { kind in
                noiseRow(kind)
            }
            Text(controller.kind.blurb)
                .font(.caption)
                .foregroundStyle(.tertiary)
                .padding(.top, 5)
                .padding(.leading, 2)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func noiseRow(_ kind: NoiseKind) -> some View {
        let isSelected = controller.kind == kind
        return Button {
            controller.kind = kind
        } label: {
            HStack(spacing: 8) {
                Image(systemName: isSelected ? "largecircle.fill.circle" : "circle")
                    .font(.system(size: 12))
                    .foregroundStyle(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                Text(kind.displayName)
                    .font(.system(size: 13))
                Spacer()
                Image(systemName: kind.symbolName)
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
            }
            .padding(.vertical, 4)
            .padding(.horizontal, 6)
            .background(
                RoundedRectangle(cornerRadius: 5)
                    .fill(isSelected ? Color.primary.opacity(0.07) : .clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Volume

    private var volumeSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Volume")
                    .font(.system(size: 12, weight: .medium))
                Spacer()
                Text("\(controller.volumePercent)%")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .contentTransition(.numericText())
            }
            HStack(spacing: 7) {
                Image(systemName: "speaker.fill")
                    .font(.system(size: 9))
                    .foregroundStyle(.secondary)
                Slider(value: $controller.volume, in: 0...1)
                Image(systemName: "speaker.wave.3.fill")
                    .font(.system(size: 9))
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Footer

    private var footer: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle(isOn: Binding(
                get: { controller.launchAtLogin },
                set: { controller.setLaunchAtLogin($0) }
            )) {
                Text("Launch at Login").font(.system(size: 12))
            }
            .toggleStyle(.switch)
            .controlSize(.mini)

            if let message = controller.loginItemMessage {
                Button {
                    LaunchAtLogin.openLoginItemsSettings()
                } label: {
                    Text(message)
                        .font(.caption2)
                        .foregroundStyle(.orange)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .buttonStyle(.plain)
            }

            Divider()

            Button {
                NSApplication.shared.terminate(nil)
            } label: {
                HStack {
                    Text("Quit Noise Pollution").font(.system(size: 12))
                    Spacer()
                    Text("⌘Q").font(.system(size: 11)).foregroundStyle(.tertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .keyboardShortcut("q", modifiers: .command)
        }
    }
}
