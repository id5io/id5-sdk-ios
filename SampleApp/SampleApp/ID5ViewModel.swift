import SwiftUI
import ID5SDKCore

public enum IdReadiness {
    case waiting
    case ready(ID5Id)
    case noId(NoIdReason)
    case error(String)
}

public final class ID5ViewModel: ObservableObject, ID5IdListener {
    
    @Published public private(set) var state: IdReadiness = .waiting
    private let provider: any ID5IdProvider
    
    public init(provider: any ID5IdProvider) {
        self.provider = provider
        provider.addListener(self, executeOn: .main)
    }
    
    deinit {
        provider.removeListener(self)
    }
    
    public func onId5IdReady(_ id5id: ID5Id) {
        print("[ID5] onId5IdReady userId=\(id5id.userId) fromCache=\(id5id.isFromCache)")
        self.state = .ready(id5id)
    }

    public func onError(_ error: Error) {
        let nsError = error as NSError
        print("[ID5] onError domain=\(nsError.domain) code=\(nsError.code) desc=\(nsError.localizedDescription) userInfo=\(nsError.userInfo)")
        self.state = .error(String(describing: error))
    }

    public func onNoId(_ reason: NoIdReason) {
        print("[ID5] onNoId reason=\(reason.rawValue)")
        self.state = .noId(reason)
    }
    
    public func refresh() {
        state = .waiting
        provider.refreshNow()
    }
}
