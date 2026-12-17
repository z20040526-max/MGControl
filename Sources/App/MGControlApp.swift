import SwiftUI

@main
struct MGControlApp: App {
    @StateObject private var session = AppSession()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(session)
                .preferredColorScheme(.dark)
        }
    }
}

struct RootView: View {
    @EnvironmentObject var session: AppSession

    var body: some View {
        Group {
            if session.bearer == nil {
                LoginView()
            } else if let vehicle = session.currentVehicle {
                ControlView(vehicle: vehicle)
            } else {
                VehicleListView()
            }
        }
        .task { await session.bootstrap() }
    }
}
