import FlowattCore
import FlowattPlatform
import Foundation

@main struct FlowattProbe {
  static func main() async {
    let sampler = SamplingService()
    do {
      _ = try await sampler.networkSample(interface: "")
      try await Task.sleep(for: .seconds(1))
      let network = try await sampler.networkSample(interface: "")
      print(
        "Network: ↓ \(DisplayFormat.rate(network.download))  ↑ \(DisplayFormat.rate(network.upload))"
      )
      print("Interfaces: \(network.interfaces.map(\.name).joined(separator: ", "))")
    } catch { print("Network: \(error.localizedDescription)") }
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    let power = await sampler.powerSample(details: true)
    if let data = try? encoder.encode(power), let json = String(data: data, encoding: .utf8) {
      print(json)
    }
    let smc = SMCClient()
    for key in ["PSTR", "PDTR", "FNum", "F0md", "F0Md", "F0Ac", "F0Mn", "F0Mx", "F0Tg", "Ftst"] {
      do {
        let reading = try smc.read(key)
        print("\(key) [\(reading.type)] = \(reading.value.map { String($0) } ?? "unknown type")")
      } catch { print("\(key): \(error.localizedDescription)") }
    }
    print("Read-only probe. No hardware writes performed.")
  }
}
