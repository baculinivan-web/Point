import Foundation

extension Bundle {
    static let browserUIResources: Bundle = {
        if let resourcesURL = Bundle.main.resourceURL,
           let bundle = Bundle(
               url: resourcesURL.appending(path: "Browser_BrowserUI.bundle")
           ) {
            return bundle
        }
        return Bundle.module
    }()
}
