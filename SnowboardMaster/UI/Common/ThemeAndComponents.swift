import SafariServices
import SwiftUI
import UIKit

struct AlpinePalette {
    let isLight: Bool
    let background: Color
    let surface: Color
    let surfaceElevated: Color
    let primary: Color
    let onPrimary: Color
    let accent: Color
    let onAccent: Color
    let textPrimary: Color
    let textSecondary: Color
    let textMuted: Color
    let border: Color
    let destructive: Color
    let onDestructive: Color

    let pisteGreen: Color
    let pisteBlue: Color
    let pisteRed: Color
    let pisteBlack: Color
    let freeridePurple: Color
    let liftAmber: Color

    static let alpineDark = AlpinePalette(
        isLight: false,
        background: Color(hex: 0x090E1A),
        surface: Color(hex: 0x131B2E),
        surfaceElevated: Color(hex: 0x1C2742),
        primary: Color(hex: 0xF97316),
        onPrimary: Color(hex: 0x090E1A),
        accent: Color(hex: 0x10B981),
        onAccent: Color(hex: 0x052E16),
        textPrimary: Color(hex: 0xF8FAFC),
        textSecondary: Color(hex: 0xCBD5E1),
        textMuted: Color(hex: 0x94A3B8),
        border: Color(hex: 0x273552),
        destructive: Color(hex: 0xEF4444),
        onDestructive: Color.white,
        pisteGreen: Color(hex: 0x22C55E),
        pisteBlue: Color(hex: 0x3B82F6),
        pisteRed: Color(hex: 0xEF4444),
        pisteBlack: Color(hex: 0xE2E8F0),
        freeridePurple: Color(hex: 0xA855F7),
        liftAmber: Color(hex: 0xF59E0B)
    )

    static let sunGlareLight = AlpinePalette(
        isLight: true,
        background: Color(hex: 0xF1F5F9),
        surface: Color(hex: 0xFFFFFF),
        surfaceElevated: Color(hex: 0xE2E8F0),
        primary: Color(hex: 0xC2410C),
        onPrimary: Color.white,
        accent: Color(hex: 0x047857),
        onAccent: Color.white,
        textPrimary: Color(hex: 0x0F172A),
        textSecondary: Color(hex: 0x334155),
        textMuted: Color(hex: 0x475569),
        border: Color(hex: 0xCBD5E1),
        destructive: Color(hex: 0xB91C1C),
        onDestructive: Color.white,
        pisteGreen: Color(hex: 0x15803D),
        pisteBlue: Color(hex: 0x1D4ED8),
        pisteRed: Color(hex: 0xB91C1C),
        pisteBlack: Color(hex: 0x0F172A),
        freeridePurple: Color(hex: 0x7E22CE),
        liftAmber: Color(hex: 0xB45309)
    )

    func color(for difficulty: PisteDifficulty) -> Color {
        switch difficulty {
        case .NOVICE: return pisteGreen
        case .EASY: return pisteBlue
        case .INTERMEDIATE: return pisteRed
        case .ADVANCED: return pisteBlack
        case .FREERIDE: return freeridePurple
        case .UNKNOWN: return primary
        }
    }
}

extension Color {
    init(hex: UInt32, alpha: Double = 1.0) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: alpha)
    }
}

struct AlpineCard<Content: View>: View {
    let palette: AlpinePalette
    var borderColor: Color? = nil
    var containerColor: Color? = nil
    var padding: CGFloat = 16
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            content()
        }
        .padding(padding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(containerColor ?? palette.surface)
        .overlay(
            RoundedRectangle(cornerRadius: 18)
                .stroke(borderColor ?? palette.border, lineWidth: 1)
        )
        .cornerRadius(18)
    }
}

struct TelemetryStatTile: View {
    let palette: AlpinePalette
    let label: String
    let value: String
    var unitOrSub: String? = nil
    var systemImage: String? = nil
    var accentColor: Color? = nil

    var body: some View {
        AlpineCard(palette: palette, padding: 14) {
            HStack(spacing: 6) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(accentColor ?? palette.textMuted)
                }
                Text(label.uppercased())
                    .font(.system(size: 11, weight: .semibold))
                    .tracking(0.6)
                    .foregroundColor(palette.textMuted)
                    .lineLimit(1)
            }
            Spacer().frame(height: 6)
            Text(value)
                .font(.system(size: 21, weight: .bold).monospacedDigit())
                .foregroundColor(palette.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)

            if let unitOrSub, !unitOrSub.isEmpty {
                Spacer().frame(height: 2)
                Text(unitOrSub)
                    .font(.system(size: 12, weight: .medium).monospacedDigit())
                    .foregroundColor(palette.textMuted)
                    .lineLimit(1)
            }
        }
    }
}

struct AlpineFilterChip: View {
    let palette: AlpinePalette
    let selected: Bool
    let label: String
    var subtitle: String? = nil
    var showCheck: Bool = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if selected && showCheck {
                    Image(systemName: "checkmark")
                        .font(.system(size: 12, weight: .bold))
                }
                if let subtitle, !subtitle.isEmpty {
                    VStack(spacing: 1) {
                        Text(label)
                            .font(.system(size: 13, weight: selected ? .bold : .medium))
                            .lineLimit(1)
                        Text(subtitle)
                            .font(.system(size: 10, weight: .medium).monospacedDigit())
                            .opacity(0.88)
                            .lineLimit(1)
                    }
                } else {
                    Text(label)
                        .font(.system(size: 14, weight: selected ? .bold : .medium))
                        .lineLimit(1)
                }
            }
            .foregroundColor(selected ? palette.onPrimary : palette.textSecondary)
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
            .background(selected ? palette.primary : palette.surfaceElevated.opacity(0.55))
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(selected ? palette.primary : palette.border, lineWidth: selected ? 1.5 : 1)
            )
            .cornerRadius(12)
        }
        .buttonStyle(.plain)
    }
}

struct DifficultyBadge: View {
    let palette: AlpinePalette
    let label: String
    let color: Color

    var body: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(color)
                .frame(width: 6, height: 6)
            Text(label.uppercased())
                .font(.system(size: 11, weight: .semibold))
                .tracking(0.5)
                .foregroundColor(palette.textPrimary)
                .lineLimit(1)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(color.opacity(0.16))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(color.opacity(0.72), lineWidth: 1)
        )
        .cornerRadius(8)
    }
}

struct SlopesCircularAction: View {
    let palette: AlpinePalette
    let systemImage: String
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                ZStack {
                    Circle()
                        .fill(palette.primary)
                        .frame(width: 56, height: 56)
                    Image(systemName: systemImage)
                        .font(.system(size: 22, weight: .bold))
                        .foregroundColor(palette.onPrimary)
                }
                Text(label)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(palette.primary)
            }
        }
        .buttonStyle(.plain)
    }
}

struct SlopesRecordPill: View {
    let palette: AlpinePalette
    let label: String
    let value: String
    let systemImage: String
    let tint: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(palette.textMuted)

                Spacer(minLength: 2)

                VStack(alignment: .trailing, spacing: 2) {
                    Text(label)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(palette.textMuted)
                        .lineLimit(1)
                    Text(value)
                        .font(.system(size: 16, weight: .bold).monospacedDigit())
                        .foregroundColor(palette.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }

                ZStack {
                    Circle()
                        .fill(tint.opacity(0.16))
                        .frame(width: 32, height: 32)
                    Image(systemName: systemImage)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(tint)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 60)
            .background(palette.surface)
            .overlay(RoundedRectangle(cornerRadius: 20).stroke(palette.border, lineWidth: 1))
            .cornerRadius(20)
        }
        .buttonStyle(.plain)
    }
}

struct ActivityShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

struct InAppSafariSheet: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> SFSafariViewController {
        SFSafariViewController(url: url)
    }

    func updateUIViewController(_ uiViewController: SFSafariViewController, context: Context) {}
}
