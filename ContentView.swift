import SwiftUI

struct ContentView: View {
    @State private var showLiDAROverlay = false
    @State private var showObjectDetection = false
    @State private var showMenu = false

    var body: some View {
        ZStack {
            CameraView(showLiDAROverlay: $showLiDAROverlay, showObjectDetection: $showObjectDetection)
                .edgesIgnoringSafeArea(.all)
            
            VStack {
                Spacer()
                HStack {
                    Button(action: {
                        withAnimation {
                            showMenu.toggle()
                        }
                    }) {
                        Image(systemName: "line.horizontal.3")
                            .resizable()
                            .frame(width: 30, height: 30)
                            .padding()
                            .background(Color.black.opacity(0.7))
                            .foregroundColor(.white)
                            .clipShape(Circle())
                    }
                    .padding()
                    Spacer()
                }
                
                if showMenu {
                    VStack(spacing: 16) {
                        Toggle("Show LiDAR Overlay", isOn: $showLiDAROverlay)
                            .toggleStyle(SwitchToggleStyle(tint: .blue))
                            .padding()
                            .background(Color.black.opacity(0.7))
                            .cornerRadius(10)
                            .foregroundColor(.white)
                        
                        Toggle("Show Object Detection", isOn: $showObjectDetection)
                            .toggleStyle(SwitchToggleStyle(tint: .blue))
                            .padding()
                            .background(Color.black.opacity(0.7))
                            .cornerRadius(10)
                            .foregroundColor(.white)
                    }
                    .padding()
                    .background(Color.white.opacity(0.9))
                    .cornerRadius(15)
                    .padding(.bottom, 60)  // Adjust this value if needed
                    .transition(.move(edge: .bottom))
                    .animation(.easeInOut, value: showMenu)  // Use animation(_:value:) for iOS 15+
                }
            }
        }
    }
}

#Preview {
    ContentView()
}
