import Foundation

public struct PairingResult: Sendable {
    public var credential: HostCredential
    public var status: HostStatus
    /// The access link's token was swapped for one generated here (the link is retired on first sign-in).
    public var exchanged: Bool
}

public enum PairingError: Error, CustomStringConvertible {
    case refused(String)
    public var description: String {
        switch self {
        case .refused(let why): return "The host refused this pairing code (\(why)). It may have expired or been used already; print a new one with `orca pair` on the host."
        }
    }
}

public enum Pairing {
    /// Pairs this client with a host from an `orca pair` access link and stores the credential in the Keychain.
    ///
    /// 1. Parse the offer (runtime scope only; phone links are refused).
    /// 2. Connect with the link's token (E2EE v2, the host key pinned from the link) and read `status.get`.
    /// 3. If the host advertises `pairing.ticket-exchange.v1`, swap the token for 24 random bytes generated
    ///    here (`pairing.exchangeTicket`), save it, then sign in once with it so the host retires the link.
    /// 4. Save `{endpoint, host key, token, runtimeId}` under `name`.
    public static func pair(code: String, name: String, store: CredentialStore = CredentialStore(),
                            options: OrcaLinkConnection.Options = .init()) async throws -> PairingResult {
        let offer = try PairingOffer.parse(code)
        if offer.scope == "mobile" { throw PairingCodeError.mobileOnly }
        var credential = HostCredential(name: name, offer: offer)
        let first: OrcaLinkConnection
        do {
            first = try await OrcaLinkConnection.connect(credential, options: options)
        } catch OrcaLinkError.e2ee(.authRejected(let code)) {
            throw PairingError.refused(code ?? "unauthorized")
        }
        var status = first.hostStatus!
        var exchanged = false
        if status.supports(HostCapability.ticketExchange) {
            let token = Bytes.hex(Bytes.randomBytes(24))
            do {
                _ = try await first.call(LinkMethod.exchangeTicket, params: ["deviceToken": token], timeout: 10)
                credential.deviceToken = token
                exchanged = true
            } catch {
                // An older or refusing host: the link's own token keeps working.
            }
        }
        first.close()
        credential.runtimeId = status.runtimeId
        credential.aes256Gcm = status.supports(HostCapability.aes256Gcm)
        credential.pairedAt = Date()
        try store.save(credential)
        if exchanged {
            // Sign in once with the new token so the host retires the link now.
            let second = try await OrcaLinkConnection.connect(credential, options: options)
            status = second.hostStatus ?? status
            second.close()
        }
        return PairingResult(credential: credential, status: status, exchanged: exchanged)
    }

    /// Loads a stored host and connects, refreshing the stored cipher hint when the host's advertisement changed.
    public static func connect(_ name: String, store: CredentialStore = CredentialStore(),
                               options: OrcaLinkConnection.Options = .init()) async throws -> OrcaLinkConnection {
        var credential = try store.load(name)
        let conn = try await OrcaLinkConnection.connect(credential, options: options)
        let aes = conn.supports(HostCapability.aes256Gcm)
        let runtimeId = conn.hostStatus?.runtimeId
        if credential.aes256Gcm != aes || (runtimeId != nil && credential.runtimeId != runtimeId) {
            credential.aes256Gcm = aes
            if let runtimeId { credential.runtimeId = runtimeId }
            try? store.save(credential)
        }
        return conn
    }
}
