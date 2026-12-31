import Foundation
import Testing
@testable import FBChatCore

private func u(_ string: String) -> URL { URL(string: string)! }

@Suite struct LinkPolicyTests {
    @Test func chatsStayInTheWindow() {
        for url in [
            "https://www.facebook.com/messages/",
            "https://www.facebook.com/messages/t/123456/",
            "https://www.facebook.com/messages/e2ee/t/987/",
            "https://www.facebook.com/messenger_media/?thread_id=1",
        ] {
            #expect(LinkPolicy.navigation(u(url), mainFrame: true, signedIn: true) == .allow, "\(url)")
        }
    }

    @Test func feedAfterLoginShowsTheChats() {
        #expect(LinkPolicy.navigation(u("https://www.facebook.com/"), mainFrame: true, signedIn: true) == .showChats)
        #expect(LinkPolicy.navigation(u("https://www.facebook.com/home.php"), mainFrame: true, signedIn: true) == .showChats)
        // Signed out, "/" is the login form: redirecting it would loop.
        #expect(LinkPolicy.navigation(u("https://www.facebook.com/"), mainFrame: true, signedIn: false) == .allow)
    }

    @Test func restOfFacebookOpensInTheBrowser() {
        let profile = u("https://www.facebook.com/zuck")
        #expect(LinkPolicy.navigation(profile, mainFrame: true, signedIn: true) == .openInBrowser(profile))
        let reel = u("https://www.facebook.com/reel/123")
        #expect(LinkPolicy.navigation(reel, mainFrame: true, signedIn: true) == .openInBrowser(reel))
        // Prefix match is per path segment.
        let lookalike = u("https://www.facebook.com/messagesfoo")
        #expect(LinkPolicy.navigation(lookalike, mainFrame: true, signedIn: true) == .openInBrowser(lookalike))
    }

    @Test func accountPagesStayWhileSignedIn() {
        for url in [
            "https://www.facebook.com/login.php?next=x",
            "https://www.facebook.com/checkpoint/1501092823525282/",
            "https://www.facebook.com/two_step_verification/authentication/",
        ] {
            #expect(LinkPolicy.navigation(u(url), mainFrame: true, signedIn: true) == .allow, "\(url)")
        }
        // Signed out, every facebook.com page may be part of logging in.
        #expect(LinkPolicy.navigation(u("https://www.facebook.com/somewhere"), mainFrame: true, signedIn: false) == .allow)
    }

    @Test func trackingRedirectsAreUnwrapped() {
        let shim = u("https://l.facebook.com/l.php?u=https%3A%2F%2Fexample.com%2Fa%3Fb%3D1&h=AT0")
        #expect(LinkPolicy.navigation(shim, mainFrame: true, signedIn: true) == .openInBrowser(u("https://example.com/a?b=1")))
        #expect(LinkPolicy.popup(shim) == .openInBrowser(u("https://example.com/a?b=1")))
        // A non-web target in `u=` is never unwrapped.
        #expect(LinkPolicy.unwrapLinkShim(u("https://l.facebook.com/l.php?u=javascript%3Aalert(1)")) == nil)
        #expect(LinkPolicy.unwrapLinkShim(u("https://www.facebook.com/l.php?u=https%3A%2F%2Fexample.com")) == u("https://example.com"))
    }

    @Test func subframesAndCdn() {
        #expect(LinkPolicy.navigation(u("https://www.google.com/recaptcha/api2/anchor"), mainFrame: false, signedIn: false) == .allow)
        #expect(LinkPolicy.navigation(u("https://scontent.xx.fbcdn.net/v/t1/photo.jpg"), mainFrame: true, signedIn: true) == .download)
        let external = u("https://example.com/")
        #expect(LinkPolicy.navigation(external, mainFrame: true, signedIn: true) == .openInBrowser(external))
    }

    @Test func otherSchemes() {
        #expect(LinkPolicy.navigation(u("about:blank"), mainFrame: true, signedIn: true) == .allow)
        #expect(LinkPolicy.navigation(u("fb://profile/1"), mainFrame: true, signedIn: true) == .cancel)
        #expect(LinkPolicy.navigation(u("javascript:alert(1)"), mainFrame: true, signedIn: true) == .cancel)
        let mail = u("mailto:a@b.c")
        #expect(LinkPolicy.navigation(mail, mainFrame: true, signedIn: true) == .openInBrowser(mail))
    }

    @Test func popups() {
        #expect(LinkPolicy.popup(nil) == .inApp)
        #expect(LinkPolicy.popup(u("about:blank")) == .inApp)
        #expect(LinkPolicy.popup(u("https://www.facebook.com/groupcall/ROOM:123/")) == .inApp)
        let post = u("https://www.facebook.com/photo/?fbid=1")
        #expect(LinkPolicy.popup(post) == .openInBrowser(post))
        #expect(LinkPolicy.popup(u("fb://x")) == .ignore)
        #expect(LinkPolicy.popupNavigation(u("https://www.facebook.com/groupcall/x/"), mainFrame: true) == .inApp)
        #expect(LinkPolicy.popupNavigation(post, mainFrame: true) == .openInBrowser(post))
    }
}

@Suite struct UserAgentTests {
    @Test func usesSafarisVersionWhenItRunsTheSameWebKit() {
        #expect(UserAgent.safariVersion(engineBuild: "21625.2.1", safariBuild: "21625.2.1", safariVersion: "27.2") == "27.2")
    }

    @Test func fallsBackToTheEnginesRelease() {
        // macOS 15.7 with a newer Safari: apps get the system WebKit 621.3.
        #expect(UserAgent.safariVersion(engineBuild: "20621.3.11.11.3", safariBuild: "21625.2.1", safariVersion: "27.2") == "18.6")
        // Between table entries: never claims a newer release.
        #expect(UserAgent.safariVersion(engineBuild: "20624.3.1", safariBuild: nil, safariVersion: nil) == "26.5")
        #expect(UserAgent.safariVersion(engineBuild: "19615.1.1", safariBuild: nil, safariVersion: nil) == nil)
    }

    @Test func rejectsMalformedVersions() {
        #expect(UserAgent.safariVersion(engineBuild: "x", safariBuild: "x", safariVersion: "27.2 Evil/1") == nil)
        #expect(UserAgent.string(safariVersion: "27.2").hasSuffix(" Version/27.2 Safari/605.1.15"))
    }
}
