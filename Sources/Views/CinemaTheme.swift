import SwiftUI

enum CinemaTheme {
    static let bgTop = Color(red: 0.024, green: 0.039, blue: 0.082)       // #060A15
    static let bgMid = Color(red: 0.043, green: 0.075, blue: 0.145)       // #0B1325
    static let cardBg = Color(red: 0.075, green: 0.118, blue: 0.204)      // #131E34
    static let border = Color(red: 0.149, green: 0.235, blue: 0.388)      // #263C63
    static let accentCyan = Color(red: 0.220, green: 0.741, blue: 0.973)  // #38BDF8
    static let accentGold = Color(red: 0.980, green: 0.800, blue: 0.082)  // #FACC15
    static let textPrimary = Color(red: 0.973, green: 0.980, blue: 0.988) // #F8FAFC
    static let textSub = Color(red: 0.580, green: 0.639, blue: 0.722)     // #94A3B8

    static var backgroundGradient: LinearGradient {
        LinearGradient(colors: [bgTop, bgMid, bgTop], startPoint: .top, endPoint: .bottom)
    }

    static var activePillGradient: LinearGradient {
        LinearGradient(colors: [Color(red: 0.008, green: 0.518, blue: 0.780), Color(red: 0.145, green: 0.388, blue: 0.922)], startPoint: .leading, endPoint: .trailing)
    }
}

struct StarSplashView: View {
    @State private var pulse = false
    @State private var ringRotate = false

    var body: some View {
        ZStack {
            CinemaTheme.backgroundGradient.ignoresSafeArea()
            VStack(spacing: 20) {
                ZStack {
                    Circle()
                        .stroke(
                            AngularGradient(colors: [CinemaTheme.accentGold, CinemaTheme.accentCyan, CinemaTheme.accentGold.opacity(0.2)], center: .center),
                            lineWidth: 4
                        )
                        .frame(width: 132, height: 132)
                        .rotationEffect(.degrees(ringRotate ? 360 : 0))
                        .animation(.linear(duration: 4.5).repeatForever(autoreverses: false), value: ringRotate)

                    Image(systemName: "sparkles")
                        .font(.system(size: 56, weight: .bold))
                        .foregroundColor(CinemaTheme.accentGold)
                        .scaleEffect(pulse ? 1.08 : 0.94)
                        .shadow(color: CinemaTheme.accentGold.opacity(0.7), radius: 18)
                        .animation(.easeInOut(duration: 1.0).repeatForever(autoreverses: true), value: pulse)
                }

                HStack(spacing: 8) {
                    Text("星幕影院")
                        .font(.system(size: 34, weight: .heavy, design: .rounded))
                        .foregroundColor(.white)
                    Text("iPad PRO")
                        .font(.system(size: 13, weight: .black))
                        .foregroundColor(Color(red: 0.99, green: 0.90, blue: 0.54))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(CinemaTheme.accentGold.opacity(0.2))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(CinemaTheme.accentGold, lineWidth: 1))
                        .cornerRadius(8)
                }

                Text("三端互联 · 原生硬件巨幕引擎")
                    .font(.subheadline)
                    .foregroundColor(CinemaTheme.accentCyan)
            }
        }
        .onAppear {
            pulse = true
            ringRotate = true
        }
    }
}

struct PosterCardView: View {
    let vod: VodItem

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .topLeading) {
                if let url = URL(string: vod.poster), !vod.poster.isEmpty {
                    AsyncImage(url: url) { phase in
                        switch phase {
                        case .success(let image):
                            image.resizable().scaledToFill()
                        case .failure:
                            placeholderView
                        case .empty:
                            placeholderView
                        @unknown default:
                            placeholderView
                        }
                    }
                } else {
                    placeholderView
                }

                HStack {
                    if !vod.sourceName.isEmpty {
                        Text(vod.sourceName)
                            .font(.system(size: 10, weight: .bold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.orange.opacity(0.88))
                            .cornerRadius(5)
                            .lineLimit(1)
                    }
                    Spacer()
                    if !vod.remarks.isEmpty {
                        Text(vod.remarks)
                            .font(.system(size: 10, weight: .bold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.blue.opacity(0.88))
                            .cornerRadius(5)
                            .lineLimit(1)
                    }
                }
                .padding(6)
            }
            .frame(height: 215)
            .clipped()

            Text(vod.title)
                .font(.system(size: 13.5, weight: .bold))
                .foregroundColor(CinemaTheme.textPrimary)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.horizontal, 8)
                .padding(.vertical, 8)
        }
        .background(CinemaTheme.cardBg)
        .cornerRadius(12)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(CinemaTheme.border, lineWidth: 1))
    }

    private var placeholderView: some View {
        ZStack {
            CinemaTheme.bgMid
            VStack(spacing: 6) {
                Image(systemName: vod.isLive ? "tv.fill" : "film.fill")
                    .font(.system(size: 30))
                    .foregroundColor(CinemaTheme.accentCyan.opacity(0.6))
                Text(vod.title)
                    .font(.caption2)
                    .foregroundColor(CinemaTheme.textSub)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 6)
            }
        }
    }
}
