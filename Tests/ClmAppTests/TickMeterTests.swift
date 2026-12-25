import SwiftUI
import Testing

@testable import ClmApp

/// A row of ticks says how full something is: rounding must never hide a part, or call a disk full that has room.
@Test func ticksNeverHideAPartOrFillTooSoon() {
    func filled(_ values: [Double], of count: Int) -> [Int] {
        let tones: [Color] = [.red, .blue]
        let ticks = TickMeter.tones(Array(zip(values, tones)).map { (value: $0, tone: $1) }, count: count)
        #expect(ticks.count == count)
        return tones.prefix(values.count).map { tone in ticks.filter { $0 == tone }.count }
    }
    #expect(filled([0.5], of: 30) == [15])
    #expect(filled([0], of: 30) == [0], "empty is empty")
    #expect(filled([0.001], of: 30) == [1], "a little still shows")
    #expect(filled([0.999], of: 30) == [29], "nearly full keeps its last tick")
    #expect(filled([1], of: 30) == [30])
    #expect(filled([1.4], of: 30) == [30], "a share over the whole stays inside")
    #expect(filled([0.8, 0.001], of: 30) == [24, 1], "the second part shows beside the first")
    #expect(filled([0.97, 0.02], of: 30) == [28, 1], "a large part leaves the small one after it a tick")
    #expect(filled([0.99, 0.01], of: 30) == [29, 1], "full, both show")
}

/// A core's bar is as tall as its load, however wide the card: a quiet core never looks busy.
@Test(arguments: [200.0, 450.0])
func aCoreBarIsAsTallAsItsLoad(width: Double) {
    let size = CGSize(width: width, height: Look.statusCardChartHeight)
    let columns = CoreBars.columns([0, 0.05, 0.25, 0.5, 0.75, 1, 1.2, 0.3], in: size)
    let shares = columns.map { $0.bar.height / size.height }
    #expect(shares[0] == 0)
    #expect(shares[1] > 0 && shares[1] < 0.15, "5% draws at \(shares[1])")
    #expect(shares[2] == 0.25 && shares[3] == 0.5 && shares[4] == 0.75 && shares[5] == 1 && shares[6] == 1)
    #expect(columns[0].track.minX == 0 && abs(columns[7].track.maxX - width) < 0.01, "edge to edge")
}
