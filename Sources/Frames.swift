import Foundation

struct Sample {
    let down: Bool
    let gyro: SIMD3<Double>
    let accel: SIMD3<Double>
}

struct Frames {
    private var bytes: [UInt8] = []
    mutating func decode(_ chunk: Data) -> [Sample] {
        bytes.append(contentsOf: chunk)
        var samples = [Sample]()
        var i = 0
        while i + 1 < bytes.count {
            guard bytes[i] == 0x22, bytes[i + 1] <= 1 else {
                i += 1
                continue
            }
            guard i + 14 <= bytes.count else { break }
            func word(_ k: Int) -> Double {
                Double(Int16(bitPattern: UInt16(bytes[i + k]) | UInt16(bytes[i + k + 1]) << 8))
            }
            samples.append(
                Sample(
                    down: bytes[i + 1] == 1,
                    gyro: SIMD3(word(2), word(4), word(6)) * 0.070,
                    accel: SIMD3(word(8), word(10), word(12)) / 2048))
            i += 14
        }
        bytes.removeFirst(i)
        return samples
    }
}
