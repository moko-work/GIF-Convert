import SwiftUI

enum AppTab: String, CaseIterable {
    case convert
    case settings

    var label: String {
        switch self {
        case .convert: return "変換"
        case .settings: return "設定"
        }
    }

    var icon: String {
        switch self {
        case .convert: return "arrow.triangle.2.circlepath"
        case .settings: return "gearshape"
        }
    }
}

struct RootView: View {
    @State private var tab: AppTab = .convert

    var body: some View {
        ZStack {
            page(.convert) { ConvertView() }
            page(.settings) { SettingsView() }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            tabBar
        }
    }

    private func page<Content: View>(
        _ pageTab: AppTab, @ViewBuilder content: () -> Content
    ) -> some View {
        content()
            .opacity(tab == pageTab ? 1 : 0)
            .allowsHitTesting(tab == pageTab)
            .accessibilityHidden(tab != pageTab)
            .zIndex(tab == pageTab ? 1 : 0)
    }

    private var tabBar: some View {
        HStack(spacing: 0) {
            ForEach(AppTab.allCases, id: \.self) { target in
                tabButton(target)
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 8)
        .padding(.bottom, 4)
        .background {
            Rectangle()
                .fill(.bar)
                .overlay(alignment: .top) {
                    Rectangle().fill(Color.separatorColor).frame(height: 0.5)
                }
                .ignoresSafeArea(edges: .bottom)
        }
    }

    private func tabButton(_ target: AppTab) -> some View {
        Button {
            withAnimation(.easeInOut(duration: 0.15)) {
                tab = target
            }
        } label: {
            VStack(spacing: 3) {
                Image(systemName: target.icon)
                    .font(.system(size: 21))
                Text(target.label)
                    .font(.caption2)
                    .lineLimit(1)
            }
            .foregroundStyle(tab == target ? Color.themeAccent : Color.secondary)
            .frame(maxWidth: .infinity)
            .frame(height: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableButtonStyle())
        .accessibilityLabel(target.label)
        .accessibilityAddTraits(tab == target ? .isSelected : [])
    }
}
