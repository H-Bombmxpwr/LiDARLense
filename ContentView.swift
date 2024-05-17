import SwiftUI

struct ContentView: View {
    @State private var showLiDAROverlay = false
    
    var body: some View {
        ZStack {
            CameraView(showLiDAROverlay: $showLiDAROverlay)
                .edgesIgnoringSafeArea(.all)
            VStack {
                Spacer()
                HStack {
                    Text("Show LiDAR Overlay")
                        .padding(.leading)
                    Spacer()
                    Toggle("", isOn: $showLiDAROverlay)
                        .labelsHidden()
                        .padding(.trailing)
                }
                .padding()
                .background(Color.white)
                .cornerRadius(10)
                .padding()
            }
        }
    }
}

#Preview {
    ContentView()
}
