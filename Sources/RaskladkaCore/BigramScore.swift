import Foundation

/// How much a string looks like a word of a language, from letter-pair counts
/// (`Bigrams.counts`, generated): the mean log probability of each letter after
/// the one before. Wrong-layout gibberish ("Кфылдфвлф", "лгистдщ") is full of
/// pairs a language hardly uses, so it scores well below the real reading.
public enum Bigrams {
    static let alphabet: [Layout: Set<Character>] = [
        .en: Set("abcdefghijklmnopqrstuvwxyz"),
        .ru: Set("абвгдеёжзийклмнопрстуфхцчшщъыьэюя"),
    ]

    private static let after: [Layout: [Character: Int]] = {
        var out: [Layout: [Character: Int]] = [:]
        for (l, pairs) in counts {
            var t: [Character: Int] = [:]
            for (k, v) in pairs { t[k.first!, default: 0] += v }
            out[l] = t
        }
        return out
    }()

    /// `ended`: the word is finished, so how it ends counts too.
    public static func score(_ s: String, in l: Layout, ended: Bool) -> Double {
        guard let abc = alphabet[l], let pairs = counts[l], let tot = after[l] else { return 0 }
        let letters = Array(s.lowercased().filter { abc.contains($0) })
        guard !letters.isEmpty else { return 0 }
        let seq: [Character] = ["^"] + letters + (ended ? ["$"] : [])
        let v = Double(abc.count + 1)
        var sum = 0.0
        for i in 0..<(seq.count - 1) {
            let c = Double(pairs[String([seq[i], seq[i + 1]])] ?? 0)
            sum += log((c + 0.5) / (Double(tot[seq[i]] ?? 0) + 0.5 * v))
        }
        return sum / Double(seq.count - 1)
    }
}
