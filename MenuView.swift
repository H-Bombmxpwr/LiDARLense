import SwiftUI

struct MenuView: View {
    @State private var isLoading = false
    
    var body: some View {
        NavigationView {
            VStack {
                Spacer()
                VStack {
                    Text("LiDAR Lense")
                        .font(.largeTitle)
                        .foregroundColor(.white)
                    Text("by Hunter")
                        .font(.title2)
                        .foregroundColor(.white)
                }
                Spacer()
                if isLoading {
                    ProgressView("Loading...")
                        .progressViewStyle(CircularProgressViewStyle())
                        .padding()
                } else {
                    NavigationLink(destination: ContentView()) {
                        Text("Start")
                            .font(.title)
                            .padding()
                            .background(Color.blue)
                            .foregroundColor(.white)
                            .cornerRadius(10)
                    }
                    .isDetailLink(false)
                    .disabled(isLoading)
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
