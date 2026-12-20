import SwiftUI

struct SetupView: View {
    @Environment(\.openURL) private var openURL
    @State private var normal = ""
    @State private var email = ""
    @State private var address = ""
    @State private var literal = ""
    @State private var notes = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Normal", text: $normal)
                        .accessibilityIdentifier("field.normal")
                    TextField("Email", text: $email)
                        .keyboardType(.emailAddress)
                        .textContentType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .accessibilityIdentifier("field.email")
                    TextField("Web address", text: $address)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .accessibilityIdentifier("field.url")
                    TextField("Autocorrect off", text: $literal)
                        .autocorrectionDisabled()
                        .accessibilityIdentifier("field.literal")
                    TextField("Several lines", text: $notes, axis: .vertical)
                        .lineLimit(3...6)
                        .accessibilityIdentifier("field.notes")
                } header: {
                    Text("Try it")
                } footer: {
                    Text("Blunt asks for Full Access only so keys can tap back with haptics. It has no network code, and what you type stays on this phone.")
                }
                Section("Switch it on") {
                    Text("1. Open Settings, then General, Keyboard, Keyboards.")
                    Text("2. Tap Add New Keyboard and choose Blunt.")
                    Text("3. For haptics, tap Blunt and switch on Allow Full Access.")
                    Text("4. Come back here and tap a field above.")
                    Text("5. Hold the globe key and choose Blunt.")
                    Button("Open Settings") {
                        openURL(URL(string: UIApplication.openSettingsURLString)!)
                    }
                }
            }
            .navigationTitle("Blunt")
        }
    }
}
