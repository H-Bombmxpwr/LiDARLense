import SwiftUI

struct MenuView: View {
    var body: some View {
        NavigationView {
            VStack {
                Spacer()
                Text("LiDAR Lense")
                    .font(.largeTitle)
                    .foregroundColor(.white)
                Spacer()
                NavigationLink(destination: ContentView().edgesIgnoringSafeArea(.all)) {
                    Text("Start")
                        .font(.title)
                        .padding()
                        .background(Color.blue)
                        .foregroundColor(.white)
                        .cornerRadius(10)
                }
                Spacer()
            }
            .background(Color.black)
            .edgesIgnoringSafeArea(.all)
        }
    }
}

#Preview {
    MenuView()
}
