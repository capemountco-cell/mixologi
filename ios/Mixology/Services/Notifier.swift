import Foundation
import UIKit
import Intents
import UserNotifications

/// Posts team notifications that read like a message from a person. Where iOS allows
/// communication notifications (the app is signed with that capability) the sender's face shows
/// on the lock screen; otherwise it falls back to a normal notification with their name.
@MainActor
enum Notifier {
    static func post(id: String, sender: String, senderPhoto: String?, subtitle: String, body: String,
                     thread: String, userInfo: [String: String] = [:], drinkPhoto: String? = nil) async {
        let content = UNMutableNotificationContent()
        content.title = sender
        content.subtitle = subtitle
        content.body = body
        content.sound = .default
        content.threadIdentifier = thread
        content.userInfo = userInfo
        if let name = drinkPhoto, let img = UIImage(named: name),
           let jpeg = ProfilePhoto.squared(img, side: 600).jpegData(compressionQuality: 0.8) {
            let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(id).jpg")
            if (try? jpeg.write(to: file)) != nil,
               let a = try? UNNotificationAttachment(identifier: "drink", url: file, options: nil) {
                content.attachments = [a]
            }
        }
        var face: Data?
        if let url = senderPhoto { face = await PhotoCache.shared.data(for: url) }
        let final = await asMessage(content, sender: sender, face: face, thread: thread) ?? content
        let req = UNNotificationRequest(identifier: id, content: final, trigger: nil)
        try? await UNUserNotificationCenter.current().add(req)
    }

    /// The same notification as an incoming message from `sender`, or nil where iOS refuses it.
    private static func asMessage(_ content: UNNotificationContent, sender: String, face: Data?, thread: String) async -> UNNotificationContent? {
        let person = INPerson(personHandle: INPersonHandle(value: sender, type: .unknown),
                              nameComponents: nil, displayName: sender,
                              image: face.map { INImage(imageData: $0) },
                              contactIdentifier: nil, customIdentifier: "mixology:" + sender)
        let intent = INSendMessageIntent(recipients: nil, outgoingMessageType: .outgoingMessageText,
                                         content: content.body, speakableGroupName: nil,
                                         conversationIdentifier: thread, serviceName: nil,
                                         sender: person, attachments: nil)
        let interaction = INInteraction(intent: intent, response: nil)
        interaction.direction = .incoming
        try? await interaction.donate()
        return try? content.updating(from: intent)
    }
}
