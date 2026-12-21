import SwiftUI

@main
struct JianguoApp: App {
    @StateObject private var shelf = ShelfStore()
    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(shelf)
        }
    }
}

struct ContentView: View {
    var body: some View {
        TabView {
            NavigationStack { HomeView() }
                .tabItem { Label("书城", systemImage: "books.vertical") }
            NavigationStack { ShelfView() }
                .tabItem { Label("书架", systemImage: "bookmark") }
            NavigationStack { SearchView() }
                .tabItem { Label("搜索", systemImage: "magnifyingglass") }
        }
    }
}
