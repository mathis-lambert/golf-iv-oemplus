import GolfCore

extension Connector {
    /// The only place where the kind of connector matters.
    public func link() -> (any CarLink)? {
        switch kind {
        case .kkl: KLineReader(path: address)
        case .carly, .bluetooth: ELM327(BluetoothELM(address: address))
        case .serial: ELM327(SerialELM(path: address))
        case .wifi: NetworkELM(address: address).map { ELM327($0) }
        }
    }
}
