import XCTest
@testable import Triage

@MainActor
final class AttachmentLinkTests: XCTestCase {
    private let uuid = "ea95bce2-fa40-4303-b837-c723ca822d59"

    private func jwt(exp: Double) -> String {
        let payload = Data(#"{"iss":"github.com","exp":\#(Int(exp)),"nbf":\#(Int(exp) - 300)}"#.utf8).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
        return "eyJ0eXAiOiJKV1QiLCJhbGciOiJIUzI1NiJ9.\(payload).-Kc9bZ2Zcuof1zUNyst2GFrdPomCWhadwgHMrNmtplc"
    }

    private func signed(exp: Double) -> String {
        "https://private-user-images.githubusercontent.com/52011673/725371695-\(uuid).png?jwt=\(jwt(exp: exp))"
    }

    private func notification(private isPrivate: Bool) -> GHNotification {
        GHNotification(
            id: "1", unread: false, reason: "subscribed", updatedAt: Date(), lastReadAt: nil,
            subject: .init(title: "New User Logged Menu", url: "https://api.github.com/repos/getgrav/grav-plugin-login/issues/358", latestCommentUrl: nil, type: "Issue"),
            repository: .init(fullName: "getgrav/grav-plugin-login", name: "grav-plugin-login", private: isPrivate,
                              htmlUrl: "https://github.com/getgrav/grav-plugin-login", owner: .init(login: "getgrav", avatarUrl: "")))
    }

    private func detail(_ link: String) -> ThreadDetail {
        var s = GQLSubject(__typename: "Issue")
        s.id = "I_1"
        s.bodyHTML = #"<p><a href="\#(link)"><img width="233" alt="image" src="\#(link)"></a></p>"#
        return .conversation(s)
    }

    func testPublicRepoUsesStableAttachmentLinks() {
        let n = notification(private: false)
        let d = detail(signed(exp: Date().timeIntervalSince1970 - 3600))
        let html = ConversationHTML.render(d, notification: n, viewer: nil, lastRead: nil)
        XCTAssertFalse(html.contains("private-user-images"))
        XCTAssertTrue(html.contains(#"src="https://github.com/user-attachments/assets/\#(uuid)""#))
        XCTAssertTrue(html.contains(#"href="https://github.com/user-attachments/assets/\#(uuid)""#))
        XCTAssertNil(ConversationHTML.attachmentsExpire(d, notification: n))
    }

    func testPrivateRepoKeepsSignedLinksAndReportsExpiry() {
        let n = notification(private: true)
        let exp = (Date().timeIntervalSince1970 + 120).rounded(.down)
        let d = detail(signed(exp: exp))
        let html = ConversationHTML.render(d, notification: n, viewer: nil, lastRead: nil)
        XCTAssertTrue(html.contains("private-user-images"))
        XCTAssertEqual(ConversationHTML.attachmentsExpire(d, notification: n)?.timeIntervalSince1970, exp)
    }

    func testNoAttachmentsNoExpiry() {
        var s = GQLSubject(__typename: "Issue")
        s.bodyHTML = "<p>Plain text</p>"
        XCTAssertNil(ConversationHTML.attachmentsExpire(.conversation(s), notification: notification(private: true)))
    }

    func testUnrelatedJWTInTextIsIgnored() {
        var s = GQLSubject(__typename: "Issue")
        s.bodyHTML = #"<p>Login fails with <code>https://example.com/auth?jwt=\#(jwt(exp: 1000))</code></p>"#
        XCTAssertNil(ConversationHTML.attachmentsExpire(.conversation(s), notification: notification(private: true)))
    }
}
