import SwiftUI

struct ContentView: View {
    @State private var showObjectDetection = false
    @State private var useFeet = false
    @State private var showMenu = false
    @State private var showCameraMenu = false
    @State private var flashOn = false

    var body: some View {
        ZStack {
            CameraView(showObjectDetection: $showObjectDetection, useFeet: $useFeet, flashOn: $flashOn)
                .edgesIgnoringSafeArea(.all)
            
            VStack {
                Spacer()
                HStack {
                    Button(action: {
                        withAnimation {
                            showMenu.toggle()
                            if showCameraMenu {
                                showCameraMenu = false
                            }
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

                    Button(action: {
                        withAnimation {
                            showCameraMenu.toggle()
                            if showMenu {
                                showMenu = false
                            }
                        }
                    }) {
                        Image(systemName: "camera")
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
                        Toggle("Show Object Detection", isOn: $showObjectDetection)
                            .toggleStyle(SwitchToggleStyle(tint: .blue))
                            .padding()
                            .background(Color.black.opacity(0.7))
                            .cornerRadius(10)
                            .foregroundColor(.white)
                        
                        Toggle("Use Feet", isOn: $useFeet)
                            .toggleStyle(SwitchToggleStyle(tint: .blue))
                            .padding()
                            .background(Color.black.opacity(0.7))
                            .cornerRadius(10)
                            .foregroundColor(.white)
                    }
                    .padding()
                    .background(Color.white.opacity(0.9))
                    .cornerRadius(15)
                    .padding(.bottom, 60)
                    .transition(.move(edge: .bottom))
                    .animation(.easeInOut, value: showMenu)
                }

                if showCameraMenu {
                    VStack(spacing: 16) {
                        Toggle("Flash", isOn: $flashOn)
                            .toggleStyle(SwitchToggleStyle(tint: .blue))
                            .padding()
                            .background(Color.black.opacity(0.7))
                            .cornerRadius(10)
                            .foregroundColor(.white)
                    }
                    .padding()
                    .background(Color.white.opacity(0.9))
                    .cornerRadius(15)
                    .padding(.bottom, 60)
                    .transition(.move(edge: .bottom))
                    .animation(.easeInOut, value: showCameraMenu)
                }
            }
        }
        .navigationBarTitle("LiDAR Lense", displayMode: .inline)
        .navigationBarBackButtonHidden(false)
    }
}

#Preview {
    ContentView()
}
