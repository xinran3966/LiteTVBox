import SwiftUI
import UIKit

@main
struct StarScreenProApp: App {
    @State private var showSplash = true

    init() {
        let appearance = UITabBarAppearance()
        appearance.configureWithOpaqueBackground()
        appearance.backgroundColor = UIColor(red: 0.043, green: 0.075, blue: 0.145, alpha: 1.0)
        UITabBar.appearance().standardAppearance = appearance
        if #available(iOS 15.0, *) {
            UITabBar.appearance().scrollEdgeAppearance = appearance
        }
    }

    var body: some Scene {
        WindowGroup {
            ZStack {
                TabView {
                    VodLibraryView(isLiveMode: false)
                        .tabItem {
                            Label("点播影院", systemImage: "film.fill")
                        }

                    VodLibraryView(isLiveMode: true)
                        .tabItem {
                            Label("电视直播", systemImage: "tv.fill")
                        }

                    HistoryFavoritesView()
                        .tabItem {
                            Label("历史收藏", systemImage: "clock.arrow.circlepath")
                        }

                    RemoteControlTabView()
                        .tabItem {
                            Label("遥控盒子", systemImage: "appletvremote.gen4.fill")
                        }

                    SourceManagerView()
                        .tabItem {
                            Label("片源配置", systemImage: "tray.and.arrow.down.fill")
                        }
                }
                .accentColor(CinemaTheme.accentGold)
                .preferredColorScheme(.dark)

                if showSplash {
                    StarSplashView()
                        .transition(.opacity)
                        .zIndex(99)
                }
            }
            .onAppear {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.35) {
                    withAnimation(.easeOut(duration: 0.35)) {
                        showSplash = false
                    }
                }
            }
        }
    }
}
