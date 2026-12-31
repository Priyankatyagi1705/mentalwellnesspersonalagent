#if os(iOS)
import SwiftUI
import MessageUI

/// The system's own Messages sheet. The person picks who it goes to and presses send; the app can do neither.
struct MessageComposer: UIViewControllerRepresentable {
    var text: String
    var done: (_ sent: Bool) -> Void

    static var available: Bool { MFMessageComposeViewController.canSendText() }

    func makeCoordinator() -> Coordinator { Coordinator(done: done) }
    func makeUIViewController(context: Context) -> MFMessageComposeViewController {
        let c = MFMessageComposeViewController()
        c.body = text
        c.messageComposeDelegate = context.coordinator
        return c
    }
    func updateUIViewController(_ c: MFMessageComposeViewController, context: Context) {}

    final class Coordinator: NSObject, MFMessageComposeViewControllerDelegate {
        let done: (Bool) -> Void
        init(done: @escaping (Bool) -> Void) { self.done = done }
        func messageComposeViewController(_ c: MFMessageComposeViewController, didFinishWith result: MessageComposeResult) {
            done(result == .sent)
        }
    }
}
#endif

import SwiftUI

/// Presents `store.outgoing` in Messages and reports the result back to the store.
@MainActor struct SendsOwnTexts: ViewModifier {
    @Environment(Store.self) private var store
    func body(content: Content) -> some View {
        #if os(iOS)
        content
            .sheet(isPresented: Binding(get: { store.outgoing != nil && MessageComposer.available },
                                        set: { if !$0, store.outgoing != nil { store.messageComposed(sent: false) } })) {
                MessageComposer(text: store.outgoing?.text ?? "") { store.messageComposed(sent: $0) }.ignoresSafeArea()
            }
            .onChange(of: store.outgoing) { _, draft in if draft != nil, !MessageComposer.available { cannotSend() } }
        #else
        content.onChange(of: store.outgoing) { _, draft in if draft != nil { cannotSend() } }
        #endif
    }
    private func cannotSend() {
        store.messageComposed(sent: false)
        store.problem = "This device can't send texts. You can copy the words and send them yourself."
    }
}
