/// Code 128 set C for numeric IDs. Core Image handles other student code formats.
nonisolated struct StudentBarcodePattern {
    let bars: [Range<Int>]
    let width: Int
    let checksum: Int

    init?(_ code: String) {
        let bytes = Array(code.utf8)
        guard !bytes.isEmpty, bytes.count <= 24, bytes.count.isMultiple(of: 2),
              bytes.allSatisfy({ (48...57).contains($0) }) else { return nil }
        var symbols = [105]
        var sum = 105
        for i in stride(from: 0, to: bytes.count, by: 2) {
            let pair = Int(bytes[i] - 48) * 10 + Int(bytes[i + 1] - 48)
            sum += symbols.count * pair
            symbols.append(pair)
        }
        checksum = sum % 103
        symbols.append(contentsOf: [checksum, 106])
        var x = 12
        var result: [Range<Int>] = []
        for value in symbols {
            for (index, ascii) in Self.patterns[value].utf8.enumerated() {
                let next = x + Int(ascii - 48)
                if index.isMultiple(of: 2) { result.append(x..<next) }
                x = next
            }
        }
        width = x + 12
        bars = result
    }

    // ISO/IEC 15417 symbol widths, alternating bars and spaces from the left.
    private static let patterns = """
    212222 222122 222221 121223 121322 131222 122213 122312 132212 221213
    221312 231212 112232 122132 122231 113222 123122 123221 223211 221132
    221231 213212 223112 312131 311222 321122 321221 312212 322112 322211
    212123 212321 232121 111323 131123 131321 112313 132113 132311 211313
    231113 231311 112133 112331 132131 113123 113321 133121 313121 211331
    231131 213113 213311 213131 311123 311321 331121 312113 312311 332111
    314111 221411 431111 111224 111422 121124 121421 141122 141221 112214
    112412 122114 122411 142112 142211 241211 221114 413111 241112 134111
    111242 121142 121241 114212 124112 124211 411212 421112 421211 212141
    214121 412121 111143 111341 131141 114113 114311 411113 411311 113141
    114131 311141 411131 211412 211214 211232 2331112
    """.split(whereSeparator: \.isWhitespace)
}
