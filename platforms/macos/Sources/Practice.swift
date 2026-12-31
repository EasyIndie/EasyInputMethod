import Foundation

/// 离线练习（ADR-313）：只从 `full` 条目出题，本地判分，进度写本地有界 TSV。
///
/// 题型：字根 / 一级简码 / 二级简码 / 三级简码 / 完整码 / 词组 / 识别码，按入门到熟练的顺序排（ADR-332/334/361）。
/// 字根题取自键位字根表（`KeyRootLayout`），其余复用 `LearningHints`（ADR-311）；
/// 三级简码用随包的 D17-ter 权威表（ADR-345），只对表里明确收录的字出题，不把"前 3 码"当简码。
enum PracticeKind: String, CaseIterable {
    case roots = "roots"
    case code1 = "code1"
    case code2 = "code2"
    case code3 = "code3"
    case code = "code"
    case phrase = "phrase"
    case recognition = "recognition"

    var title: String {
        switch self {
        case .roots: return "字根"
        case .code1: return "一级简码"
        case .code2: return "二级简码"
        case .code3: return "三级简码"
        case .code: return "完整码"
        case .phrase: return "词组"
        case .recognition: return "识别码"
        }
    }

    /// 需要用户敲字母的题型。
    var isTyping: Bool { self != .recognition }

    /// 该题型要求的答案（字母）；识别码题型没有字母答案。
    func answer(for question: PracticeQuestion) -> String? {
        switch self {
        case .roots: return question.code
        case .code1: return question.short1
        case .code2: return question.short2
        case .code3: return question.short3
        case .code, .phrase: return question.code
        case .recognition: return nil
        }
    }

    /// 提示语。
    func prompt(for question: PracticeQuestion) -> String {
        switch self {
        case .roots: return "这个字根在哪个键上？（1 位）"
        case .code1: return "打出它的一级简码（1 位）"
        case .code2: return "打出它的二级简码（2 位）"
        case .code3: return "打出它的三级简码（3 位）"
        case .code: return "打出它的完整五笔码（\(question.code.count) 位）"
        case .phrase: return "打出这个词的词组码（4 位）"
        case .recognition: return "按上面的字根与键位，判断末笔与结构"
        }
    }
}

struct PracticeQuestion {
    let kind: PracticeKind
    let char: String

    /// 固定答案：字根题是键位、词组题是 4 位词码。`nil` = 答案与讲解都从学习区资源按需取。
    private let fixedCode: String?
    private let fixedRoots: [(glyph: String, key: String)]
    private let fixedRecognition: (letter: String, stroke: String, structure: String)?

    /// 懒题（报告 328 / ADR-386）：题库只常驻「题型 + 字」，答案/字根/简码/识别码用到才解析。
    /// 以前 5,021 道题每题都把码、字根数组、识别码、三条简码各存一份，宿主因此多占约 11 MiB。
    init(kind: PracticeKind, char: String) {
        self.kind = kind
        self.char = char
        self.fixedCode = nil
        self.fixedRoots = []
        self.fixedRecognition = nil
    }

    /// 固定答案的题（字根 / 词组）：这些题的答案不在学习区资源里。
    init(kind: PracticeKind, char: String, code: String,
         roots: [(glyph: String, key: String)],
         recognition: (letter: String, stroke: String, structure: String)?) {
        self.kind = kind
        self.char = char
        self.fixedCode = code
        self.fixedRoots = roots
        self.fixedRecognition = recognition
    }

    private var hint: LearningHint? { fixedCode == nil ? LearningHints.hint(for: char) : nil }
    var code: String { fixedCode ?? hint?.code ?? "" }
    var roots: [(glyph: String, key: String)] { fixedCode == nil ? (hint?.roots ?? []) : fixedRoots }
    var recognition: (letter: String, stroke: String, structure: String)? {
        fixedCode == nil ? hint?.recognition : fixedRecognition
    }
    var short1: String? { hint?.short1 }
    var short2: String? { hint?.short2 }
    /// 三级简码（D17-ter）：来自运行时资源同一行（ADR-377），不再另读一张表。
    var short3: String? { hint?.short3 }
}

enum Practice {
    static let strokes = ["横", "竖", "撇", "捺", "折"]
    static let structures = ["左右", "上下", "杂合"]

    struct KindStats {
        let practiced: Int
        let attempts: Int
        let correct: Int
    }

    /// 掌握一个题型需要的不同字数：最多 30；题库不足 30 时按题库数（一级简码只有 25 字）。
    static func requiredPractice(bankSize: Int) -> Int {
        min(30, max(1, bankSize))
    }

    /// 「掌握」口径（ADR-344/350）：练过的不同字数达到要求，且正确率 ≥90%。
    static func isMastered(_ stats: KindStats, bankSize: Int) -> Bool {
        guard stats.attempts > 0 else { return false }
        return stats.practiced >= requiredPractice(bankSize: bankSize)
            && stats.correct * 10 >= stats.attempts * 9
    }

    /// 分阶段解锁（ADR-350）：按题型顺序逐级解锁；已有练习记录的题型不会回锁。
    /// `staged == false` 时全部解锁（旧行为）。
    static func unlockedKinds(stats: [PracticeKind: KindStats], bankSizes: [PracticeKind: Int],
                              staged: Bool) -> Set<PracticeKind> {
        let kinds = PracticeKind.allCases
        guard staged else { return Set(kinds) }
        var unlocked: Set<PracticeKind> = []
        var previousMastered = true
        for kind in kinds {
            let current = stats[kind] ?? KindStats(practiced: 0, attempts: 0, correct: 0)
            if previousMastered || current.attempts > 0 { unlocked.insert(kind) }
            previousMastered = isMastered(current, bankSize: bankSizes[kind] ?? 30)
        }
        return unlocked
    }

    /// 进阶提示（ADR-344）：某题型达到「掌握」时，建议进入下一题型。
    /// 不强制；返回下一题型的标题；未达标或已是最后一档返回 `nil`。
    static func nextHint(kind: PracticeKind, practiced: Int, attempts: Int, correct: Int,
                         bankSize: Int = 30) -> String? {
        let stats = KindStats(practiced: practiced, attempts: attempts, correct: correct)
        guard isMastered(stats, bankSize: bankSize) else { return nil }
        let kinds = PracticeKind.allCases
        guard let index = kinds.firstIndex(of: kind), index + 1 < kinds.count else { return nil }
        return kinds[index + 1].title
    }

    /// 识别码反查表（末笔 × 结构）。
    static func recognitionLetter(stroke: String, structure: String) -> String? {
        let rows = ["横": "GFD", "竖": "HJK", "撇": "TRE", "捺": "YUI", "折": "NBV"]
        guard let row = rows[stroke], let index = structures.firstIndex(of: structure),
              row.count == structures.count else { return nil }
        return String(Array(row)[index])
    }

    /// 出题范围：有全码、且拆解不是 `unknown`（可判分、也讲得出为什么）。
    ///
    /// 覆盖口径（报告 304 F5/F8）：
    /// - 简码题只要求对应简码槽存在 → 简码表里的字都能练，不因拆解 `partial` 被丢掉；
    /// - `完整码`题允许无字根（键名字/成字字根），它们的规则是「连打四次」「报户口 + 笔画」；
    /// - `识别码`题要求有识别码；`字根`题走键位图题库，不依赖运行时资源。
    static func bank(kind: PracticeKind, limit: Int = 8000) -> [PracticeQuestion] {
        if kind == .roots { return rootBank(layout: KeyRootLayout.load()) }
        if kind == .phrase { return phraseBank }
        var out: [PracticeQuestion] = []
        out.reserveCapacity(min(limit, LearningHints.indexedCount))
        for char in LearningHints.practiceCharacters.prefix(limit) {
            guard let slots = LearningHints.slots(for: char) else { continue }
            switch kind {
            case .recognition: guard slots.hasRecognition else { continue }
            case .code1: guard slots.short1 else { continue }
            case .code2: guard slots.short2 else { continue }
            case .code3: guard slots.short3 else { continue }
            case .code, .roots, .phrase: break
            }
            out.append(PracticeQuestion(kind: kind, char: char))
        }
        return out
    }

    /// 字根题库：每个键的键名字根与其余字根各出一题，答案是所在键（ADR-332）。
    ///
    /// 按键盘行序、口诀顺序排列，结果确定；Z 是万能键，没有字根，不出题。
    static func rootBank(layout: KeyRootLayout) -> [PracticeQuestion] {
        var out: [PracticeQuestion] = []
        var seen = Set<String>()
        for letter in layout.rows.joined() where letter != "Z" {
            guard let entry = layout.entries[letter] else { continue }
            let key = String(letter)
            for glyph in [entry.keyName] + entry.roots where !glyph.isEmpty && seen.insert(glyph).inserted {
                out.append(PracticeQuestion(kind: .roots, char: glyph, code: key.lowercased(),
                                            roots: [(glyph: glyph, key: key)], recognition: nil))
            }
        }
        return out
    }

    /// 词组题库上限：只取最常用的一批，练的是取码规则而不是背词表。
    static let phraseLimit = 800

    /// 词组题库（ADR-334）：随包码表里最常用的 2–4 字词，答案是 4 位词组码。首次用到时读一次。
    static let phraseBank: [PracticeQuestion] = {
        let name = "wubi86-core.tsv"
        let bundle = Bundle.main
        let candidates = [bundle.resourceURL?.appendingPathComponent(name),
                          bundle.bundleURL.appendingPathComponent("Resources/\(name)"),
                          bundle.bundleURL.deletingLastPathComponent().appendingPathComponent("Resources/\(name)")]
        guard let url = candidates.compactMap({ $0 }).first(where: { FileManager.default.fileExists(atPath: $0.path) }),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        return phraseBank(tsv: text, limit: phraseLimit)
    }()

    /// 从码表文本挑词组题：2–4 个字、4 位码，按权重降序（同权重按码、词排，结果确定）。
    ///
    /// 报告 328：以前把整张表（5.2 万行）一次性 `split` 成数组再排序，峰值与残留让宿主多占约 5 MiB；
    /// 现在逐行扫描 + 只保留权重最高的 `limit` 行（有界小顶堆），并只把入选行转成 String。
    static func phraseBank(tsv: String, limit: Int) -> [PracticeQuestion] {
        struct Row { let code: String; let text: String; let weight: Int }
        // 「更差」= 权重更低；同权重时码更大；再同则词更大。堆顶永远是最差的那行。
        func worse(_ a: Row, _ b: Row) -> Bool {
            if a.weight != b.weight { return a.weight < b.weight }
            if a.code != b.code { return a.code > b.code }
            return a.text > b.text
        }
        guard limit > 0 else { return [] }
        var heap: [Row] = []
        heap.reserveCapacity(limit + 1)
        var index = tsv.startIndex
        while index < tsv.endIndex {
            let end = tsv[index...].firstIndex(of: "\n") ?? tsv.endIndex
            let line = tsv[index..<end]
            index = end < tsv.endIndex ? tsv.index(after: end) : tsv.endIndex
            guard !line.hasPrefix("#") else { continue }
            let fields = line.split(separator: "\t")
            guard fields.count >= 3, fields[0].count == 4, (2...4).contains(fields[1].count),
                  let weight = Int(fields[2]) else { continue }
            let candidate = Row(code: String(fields[0]), text: String(fields[1]), weight: weight)
            if heap.count < limit {
                heap.append(candidate)
                var child = heap.count - 1
                while child > 0 {
                    let parent = (child - 1) / 2
                    guard worse(heap[child], heap[parent]) else { break }
                    heap.swapAt(child, parent)
                    child = parent
                }
            } else if worse(heap[0], candidate) {
                heap[0] = candidate
                var parent = 0
                while true {
                    let left = parent * 2 + 1, right = left + 1
                    var worst = parent
                    if left < heap.count, worse(heap[left], heap[worst]) { worst = left }
                    if right < heap.count, worse(heap[right], heap[worst]) { worst = right }
                    if worst == parent { break }
                    heap.swapAt(parent, worst)
                    parent = worst
                }
            }
        }
        heap.sort { worse($1, $0) }   // 权重降序、码升序、词升序
        var seen = Set<String>()
        var out: [PracticeQuestion] = []
        for row in heap where seen.insert(row.text).inserted {
            out.append(PracticeQuestion(kind: .phrase, char: row.text, code: row.code,
                                        roots: phraseParts(word: row.text, code: row.code), recognition: nil))
        }
        return out
    }

    /// 词组取码规则：两字词各取前两码；三字词前两字各取首码、末字取前两码；四字词各取首码。
    /// 返回「每个字 → 它贡献的码」，供答后讲解；长度对不上规则时返回空（不乱讲）。
    static func phraseParts(word: String, code: String) -> [(glyph: String, key: String)] {
        let chars = word.map(String.init), letters = Array(code.uppercased())
        let spans: [Int]
        switch chars.count {
        case 2: spans = [2, 2]
        case 3: spans = [1, 1, 2]
        case 4: spans = [1, 1, 1, 1]
        default: return []
        }
        guard letters.count == 4 else { return [] }
        var index = 0
        return zip(chars, spans).map { glyph, span in
            defer { index += span }
            return (glyph: glyph, key: String(letters[index..<(index + span)]))
        }
    }

    /// 判分：敲码类题型（大小写与空白不敏感）。
    static func judgeCode(_ answer: String, question: PracticeQuestion) -> Bool {
        guard let expected = question.kind.answer(for: question) else { return false }
        return answer.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            == expected.lowercased()
    }

    /// 判分：识别码（末笔 + 结构 → 字母）。
    static func judgeRecognition(stroke: String, structure: String, question: PracticeQuestion) -> Bool {
        guard let expected = question.recognition?.letter,
              let letter = recognitionLetter(stroke: stroke, structure: structure) else { return false }
        return letter == expected
    }
}

// MARK: - 拆根与错因反馈（T-LOOP-15 / ADR-485）

struct SplitRootInstance: Equatable {
    let glyph: String
    let key: String
}

struct SplitQuestion: Equatable {
    let target: String
    let roots: [SplitRootInstance]
    let tiles: [String]
    let distractor: String

    /// 拆根题只面向 `full` 且有至少两个有序根实例的合体字；干扰项取同区不同形、不在答案中的首个可显示根。
    static func make(for char: String, layout: KeyRootLayout) -> SplitQuestion? {
        guard let hint = LearningHints.hint(for: char), hint.quality == "full",
              hint.roots.count >= 2 else { return nil }
        let roots = hint.roots.map { SplitRootInstance(glyph: $0.glyph, key: $0.key.uppercased()) }
        guard let distractor = distractor(for: roots, layout: layout) else { return nil }
        return SplitQuestion(target: char, roots: roots,
                             tiles: roots.map(\.glyph) + [distractor], distractor: distractor)
    }

    static func distractor(for roots: [SplitRootInstance], layout: KeyRootLayout) -> String? {
        guard let first = roots.first, let entry = layout.entries.first(where: { $0.value.keyName == first.glyph || $0.value.roots.contains(first.glyph) })?.value else {
            return nil
        }
        let answerGlyphs = Set(roots.map(\.glyph))
        let candidates = layout.entries.values
            .filter { $0.zone == entry.zone }
            .sorted { $0.position < $1.position }
        for candidate in candidates {
            for glyph in [candidate.keyName] + candidate.roots where !glyph.isEmpty {
                if glyph != first.glyph && !answerGlyphs.contains(glyph) {
                    return glyph
                }
            }
        }
        return nil
    }

    /// 同形多键时绝不按字形猜键：优先取该字逐字记录的有序根实例键。
    static func rootKey(for glyph: String, hintRoots: [SplitRootInstance],
                        layout: KeyRootLayout) -> String? {
        let recorded = hintRoots.filter { $0.glyph == glyph }.map(\.key)
        if let key = recorded.first { return key }
        let keys = layout.entries.compactMap { letter, entry -> String? in
            (entry.keyName == glyph || entry.roots.contains(glyph)) ? String(letter).uppercased() : nil
        }
        return keys.count == 1 ? keys[0] : nil
    }

    var hiddenAccessibilityLabel: String {
        "拆根题：\(target)。按书写顺序选择字根。"
    }

    var answerAccessibilityLabel: String {
        let chain = roots.map { "\($0.glyph)，键 \($0.key)" }.joined(separator: "；")
        return "答案：\(chain)"
    }

    var tileAccessibilityLabels: [String] {
        tiles.enumerated().map { index, glyph in
            "字根 \(glyph)，第 \(index + 1) 项"
        }
    }
}

struct SplitFeedback: Equatable {
    let correct: Bool
    let firstDifference: Int?
    let clue: String
    let verification: String
    let legalAlternatives: [String]
}

enum SplitTraining {
    static let missingMessage = "暂时没有核验过的拆法"
    static let partialMessage = "资料不全：这个字只练已知码，不猜根序"

    static func availabilityMessage(for char: String) -> String {
        guard let hint = LearningHints.hint(for: char) else { return missingMessage }
        if hint.isPartial || hint.isUnknown { return partialMessage }
        if hint.quality != "full" || hint.roots.count < 2 { return missingMessage }
        return "可按书写顺序拆根"
    }

    static func feedback(for question: SplitQuestion, selected: [String]) -> SplitFeedback {
        let expected = question.roots.map(\.glyph)
        var firstDiff: Int?
        for index in 0..<max(expected.count, selected.count) {
            let lhs = index < expected.count ? expected[index] : ""
            let rhs = index < selected.count ? selected[index] : ""
            if lhs != rhs { firstDiff = index; break }
        }
        guard let firstDiff else {
            return SplitFeedback(correct: true, firstDifference: nil,
                                 clue: "根序正确。",
                                 verification: verification(for: question, selected: selected),
                                 legalAlternatives: [])
        }
        let expectedGlyph = firstDiff < expected.count ? expected[firstDiff] : ""
        let chosenGlyph = firstDiff < selected.count ? selected[firstDiff] : ""
        let clue: String
        if let note = RootNotes.note(for: expectedGlyph) {
            clue = "第 \(firstDiff + 1) 个根还不对：注意「\(expectedGlyph)」是\(note)的形状。"
        } else if chosenGlyph.isEmpty {
            clue = "第 \(firstDiff + 1) 个根还没选。"
        } else {
            clue = "第 \(firstDiff + 1) 个根与正确根序不同。"
        }
        return SplitFeedback(correct: false, firstDifference: firstDiff, clue: clue,
                             verification: verification(for: question, selected: selected),
                             legalAlternatives: [])
    }

    private static func verification(for question: SplitQuestion, selected: [String]) -> String {
        let chain = question.roots.map { "\($0.glyph):\($0.key)" }.joined(separator: " ")
        let hint = LearningHints.hint(for: question.target)
        var parts = ["根序 \(chain)"]
        if let code = hint?.code, !code.isEmpty { parts.append("完整码 \(code.uppercased())") }
        if let rec = hint?.recognition {
            parts.append("识别码 \(rec.letter)（\(rec.stroke)·\(rec.structure)）")
        }
        if let hint, let shorts = hint.shortSummary { parts.append(shorts) }
        if selected != question.roots.map(\.glyph) {
            parts.append("你选的是 " + (selected.isEmpty ? "空" : selected.joined(separator: " ")))
        }
        return parts.joined(separator: "；")
    }
}

enum CodeFeedbackStatus: Equatable {
    case correct
    case legalShort(String)
    case wrong
}

struct CodeFeedback: Equatable {
    let status: CodeFeedbackStatus
    let firstDifference: Int?
    let clue: String
    let verification: String
    let legalAlternatives: [String]
}

enum PracticeDiagnosis {
    static func recognitionMeaning(for letter: String) -> (stroke: String, structure: String)? {
        let rows = ["横": "GFD", "竖": "HJK", "撇": "TRE", "捺": "YUI", "折": "NBV"]
        let upper = letter.uppercased()
        for (stroke, row) in rows {
            guard let index = row.firstIndex(of: Character(upper)) else { continue }
            let offset = row.distance(from: row.startIndex, to: index)
            guard offset < Practice.structures.count else { continue }
            return (stroke, Practice.structures[offset])
        }
        return nil
    }

    /// 完整码/简码反馈：先给差异线索，再给根序、识别码与合法简码核验答案；未知原因不猜。
    static func codeFeedback(char: String, input: String) -> CodeFeedback? {
        guard let hint = LearningHints.hint(for: char), let full = hint.code, !full.isEmpty else { return nil }
        let expected = full.uppercased()
        let entered = input.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let shorts = [hint.short1, hint.short2, hint.short3].compactMap { $0?.uppercased() }
            .filter { $0 != expected }
        let alternatives = ([expected] + shorts).reduce(into: [String]()) { result, code in
            if !result.contains(code) { result.append(code) }
        }
        var verificationParts = [String]()
        if let roots = Optional(hint.roots), !roots.isEmpty {
            verificationParts.append("根序 " + roots.map { "\($0.glyph):\($0.key.uppercased())" }.joined(separator: " "))
        }
        verificationParts.append("完整码 \(expected)")
        if let rec = hint.recognition {
            verificationParts.append("识别码 \(rec.letter)（\(rec.stroke)·\(rec.structure)）")
        }
        if !shorts.isEmpty { verificationParts.append("合法简码 " + shorts.joined(separator: " / ")) }
        let verification = verificationParts.joined(separator: "；")

        if entered == expected {
            return CodeFeedback(status: .correct, firstDifference: nil, clue: "完整码正确。",
                                verification: verification, legalAlternatives: alternatives)
        }
        if let short = shorts.first(where: { $0 == entered }) {
            let kind = short == hint.short1 ? "一级" : (short == hint.short2 ? "二级" : "三级")
            return CodeFeedback(status: .legalShort(short), firstDifference: nil,
                                clue: "\(short) 是合法\(kind)简码；本题要求完整码，再补 \(expected.count - short.count) 位。",
                                verification: verification, legalAlternatives: alternatives)
        }
        var firstDiff: Int?
        for index in 0..<max(expected.count, entered.count) {
            let lhs = index < expected.count ? String(expected[expected.index(expected.startIndex, offsetBy: index)]) : ""
            let rhs = index < entered.count ? String(entered[entered.index(entered.startIndex, offsetBy: index)]) : ""
            if lhs != rhs { firstDiff = index; break }
        }
        let diff = firstDiff ?? min(expected.count, entered.count)
        let expectedChar = diff < expected.count ? String(expected[expected.index(expected.startIndex, offsetBy: diff)]) : ""
        let enteredChar = diff < entered.count ? String(entered[entered.index(entered.startIndex, offsetBy: diff)]) : ""
        var clue: String
        let isLast = diff == expected.count - 1 && expected.count >= 3
            && hint.recognition != nil && diff < entered.count
        if isLast, let expectedMeaning = recognitionMeaning(for: expectedChar),
           let enteredMeaning = recognitionMeaning(for: enteredChar) {
            if expectedMeaning.stroke == enteredMeaning.stroke
                && expectedMeaning.structure != enteredMeaning.structure {
                clue = "第 \(diff + 1) 位不同：末笔\(expectedMeaning.stroke)对了，再看结构是\(hint.recognition?.structure ?? expectedMeaning.structure)还是另一种。"
            } else if expectedMeaning.structure == enteredMeaning.structure
                        && expectedMeaning.stroke != enteredMeaning.stroke {
                clue = "第 \(diff + 1) 位不同：结构对了，再看末笔。"
            } else {
                clue = "第 \(diff + 1) 位不同：末笔和结构都不同，先看末笔。"
            }
        } else if enteredChar.isEmpty {
            clue = "还差第 \(diff + 1) 位。"
        } else if isLast {
            clue = "第 \(diff + 1) 位不同：先看末笔与结构。"
        } else {
            clue = "第 \(diff + 1) 位不同：检查这一位的字根键。"
        }
        return CodeFeedback(status: .wrong, firstDifference: diff, clue: clue,
                            verification: verification, legalAlternatives: alternatives)
    }

    /// 识别码题（末笔/结构）反馈；只给对错对应的一步，不推断用户不会拆字。
    static func recognitionFeedback(stroke: String, structure: String,
                                    expected: (letter: String, stroke: String, structure: String)) -> SplitFeedback {
        let correct = Practice.recognitionLetter(stroke: stroke, structure: structure) == expected.letter
        if correct {
            return SplitFeedback(correct: true, firstDifference: nil, clue: "识别码正确。",
                                 verification: "识别码 \(expected.letter)（\(expected.stroke)·\(expected.structure)）",
                                 legalAlternatives: [])
        }
        let strokeOK = stroke == expected.stroke
        let structureOK = structure == expected.structure
        let clue: String
        if strokeOK && !structureOK {
            clue = "末笔\(stroke)对了，再看结构。"
        } else if !strokeOK && structureOK {
            clue = "结构对了：再看末笔。"
        } else {
            clue = "末笔和结构都不同：先看末笔。"
        }
        return SplitFeedback(correct: false, firstDifference: 0, clue: clue,
                             verification: "识别码 \(expected.letter)（\(expected.stroke)·\(expected.structure)）",
                             legalAlternatives: [])
    }

    /// 词组贡献反馈：差异定位到贡献该位码的那个字。
    static func phraseFeedback(word: String, expectedCode: String, input: String) -> SplitFeedback {
        let expected = expectedCode.uppercased()
        let entered = input.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let parts = Practice.phraseParts(word: word, code: expected)
        let contributions = parts.reduce(into: [(glyph: String, range: Range<Int>)]()) { result, part in
            let offset = result.reduce(0) { $0 + $1.range.count }
            result.append((part.glyph, offset..<(offset + part.key.count)))
        }
        let verification = "词码 \(expected)：" + contributions.map { "\($0.glyph) \(expected.dropFirst($0.range.lowerBound).prefix($0.range.count))" }.joined(separator: " · ") + "；答题 \(entered.isEmpty ? "空" : entered)"
        var firstDiff: Int?
        for index in 0..<max(expected.count, entered.count) {
            let lhs = index < expected.count ? String(expected[expected.index(expected.startIndex, offsetBy: index)]) : ""
            let rhs = index < entered.count ? String(entered[entered.index(entered.startIndex, offsetBy: index)]) : ""
            if lhs != rhs { firstDiff = index; break }
        }
        guard let firstDiff else {
            return SplitFeedback(correct: true, firstDifference: nil, clue: "词码正确。",
                                 verification: verification, legalAlternatives: [])
        }
        let index = min(firstDiff, max(0, expected.count - 1))
        let contributor = contributions.first(where: { $0.range.contains(index) })?.glyph
        let clue: String
        if let contributor {
            clue = "第 \(index + 1) 位词码不同：检查「\(contributor)」贡献的那一段码。"
        } else {
            clue = "第 \(index + 1) 位词码不同。"
        }
        return SplitFeedback(correct: false, firstDifference: firstDiff, clue: clue,
                             verification: verification, legalAlternatives: [])
    }
}

/// 拆根作答会话：选择/撤销/重试/跳过/揭答/回看，重复根按实例与字形顺序判等。
final class SplitPracticeSession {
    struct Snapshot: Equatable {
        let selected: [String]
        let wrong: Bool
        let revealed: Bool
        let skipped: Bool
        let attempts: Int
    }

    let question: SplitQuestion
    private let deferEvaluation: Bool
    private(set) var selectedIndices: [Int] = []
    private(set) var firstAnswer: [String]?
    private(set) var attempts = 0
    private(set) var wrong = false
    private(set) var revealed = false
    private(set) var skipped = false
    private(set) var history: [Snapshot] = []

    init(question: SplitQuestion, deferEvaluation: Bool = false) {
        self.question = question
        self.deferEvaluation = deferEvaluation
    }

    var selectedGlyphs: [String] { selectedIndices.map { question.tiles[$0] } }
    var isFirstAnswerHidden: Bool { !revealed && firstAnswer == nil }
    var isComplete: Bool { selectedIndices.count == question.roots.count }

    var accessibilityLabel: String {
        if revealed || firstAnswer != nil && !wrong {
            return question.hiddenAccessibilityLabel + "。" + question.answerAccessibilityLabel
        }
        return question.hiddenAccessibilityLabel
    }

    @discardableResult
    func select(tileIndex: Int) -> SplitFeedback? {
        guard !skipped, tileIndex >= 0, tileIndex < question.tiles.count,
              !selectedIndices.contains(tileIndex), selectedIndices.count < question.roots.count else { return nil }
        selectedIndices.append(tileIndex)
        guard isComplete else { return nil }
        if deferEvaluation { return nil }
        return evaluate()
    }

    /// Explicit check used when slots do not auto-submit.
    func check() -> SplitFeedback? {
        guard !skipped, !revealed, !wrong, isComplete else { return nil }
        return evaluate()
    }

    private func evaluate() -> SplitFeedback {
        attempts += 1
        let feedback = SplitTraining.feedback(for: question, selected: selectedGlyphs)
        if firstAnswer == nil { firstAnswer = selectedGlyphs }
        wrong = !feedback.correct
        if feedback.correct { revealed = true }
        history.append(Snapshot(selected: selectedGlyphs, wrong: wrong,
                                revealed: revealed, skipped: skipped, attempts: attempts))
        return feedback
    }

    func undo() {
        guard !selectedIndices.isEmpty, !revealed else { return }
        selectedIndices.removeLast()
    }

    func retry() {
        guard wrong, !revealed else { return }
        selectedIndices = []
        wrong = false
        skipped = false
    }

    func reveal() { revealed = true }

    func skip() {
        skipped = true
        history.append(Snapshot(selected: selectedGlyphs, wrong: wrong,
                                revealed: revealed, skipped: true, attempts: attempts))
    }

    /// 回看历史快照（只读，不重写首答）。
    func review(at index: Int) -> Snapshot? {
        guard index >= 0, index < history.count else { return nil }
        return history[index]
    }
}

/// 本地进度（`practice.tsv`）：数据而非配置；有界、原子写、删除即重置。
final class PracticeProgress {
    struct Row { var attempts: Int; var correct: Int; var lastSeen: Int }
    static let maxRows = 3000
    static let maxBytes = 256 * 1024
    private(set) var rows: [String: Row] = [:]
    let url: URL

    init(url: URL) {
        self.url = url
        load()
    }

    /// 进度文件跟随 `LAMPYRIS_SUPPORT_DIR`（ADR-215/340）：私有根验收不得写用户真实目录。
    static func defaultURL(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        applicationSupport: URL? = FileManager.default.urls(
            for: .applicationSupportDirectory, in: .userDomainMask
        ).first
    ) -> URL {
        let base = ImePaths.supportDirectory(environment: environment, applicationSupport: applicationSupport)
            ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("Lampyris", isDirectory: true)
        return base.appendingPathComponent("practice.tsv")
    }

    private func key(_ char: String, _ kind: PracticeKind) -> String { "\(char)\t\(kind.rawValue)" }

    /// 某个字在某题型下的记录；没练过返回 `nil`。出题加权用（ADR-328）。
    func row(char: String, kind: PracticeKind) -> Row? { rows[key(char, kind)] }

    private func load() {
        guard let data = try? Data(contentsOf: url), data.count <= Self.maxBytes,
              let text = String(data: data, encoding: .utf8) else { return }
        let kinds = Set(PracticeKind.allCases.map(\.rawValue))
        for line in text.split(separator: "\n") where !line.hasPrefix("#") {
            let fields = line.split(separator: "\t").map(String.init)
            guard fields.count == 5, fields[0].count == 1, kinds.contains(fields[1]),
                  let attempts = Int(fields[2]), let correct = Int(fields[3]),
                  let last = Int(fields[4]), attempts >= 0, attempts <= 1_000_000,
                  correct >= 0, correct <= attempts, last >= 0 else { continue }
            rows["\(fields[0])\t\(fields[1])"] = Row(attempts: attempts, correct: correct, lastSeen: last)
        }
        while rows.count > Self.maxRows {
            guard let drop = rows.min(by: { ($0.value.attempts, $0.value.lastSeen) < ($1.value.attempts, $1.value.lastSeen) }) else { break }
            rows[drop.key] = nil
        }
    }

    func record(char: String, kind: PracticeKind, correct: Bool, now: Int = Int(Date().timeIntervalSince1970)) {
        var row = rows[key(char, kind)] ?? Row(attempts: 0, correct: 0, lastSeen: now)
        row.attempts += 1
        if correct { row.correct += 1 }
        row.lastSeen = now
        rows[key(char, kind)] = row
        if rows.count > Self.maxRows {
            let drop = rows.sorted { $0.value.attempts < $1.value.attempts }.prefix(rows.count - Self.maxRows)
            for item in drop { rows[item.key] = nil }
        }
        save()
    }

    /// 原子写：先写临时文件再替换；失败保留旧文件，超限按行淘汰而不截半行。
    func save() {
        let header = "# 萤火虫练习进度 v1：字\t题型\t次数\t正确\t最近时间（离线，可删除重置）"
        var kept = rows
        func payload(_ values: [String: Row]) -> String {
            var lines = [header]
            for (key, row) in values.sorted(by: { $0.key < $1.key }) {
                lines.append("\(key)\t\(row.attempts)\t\(row.correct)\t\(row.lastSeen)")
            }
            return lines.joined(separator: "\n") + "\n"
        }
        var text = payload(kept)
        while kept.count > 1, text.utf8.count > Self.maxBytes {
            guard let drop = kept.min(by: { ($0.value.attempts, $0.value.lastSeen) < ($1.value.attempts, $1.value.lastSeen) }) else { break }
            kept[drop.key] = nil
            text = payload(kept)
        }
        if text.utf8.count > Self.maxBytes {
            kept = [:]
            text = header + "\n"
        }
        let directory = url.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let temporary = directory.appendingPathComponent(".practice.tsv.\(UUID().uuidString)")
        do {
            try text.write(to: temporary, atomically: false, encoding: .utf8)
            _ = try FileManager.default.replaceItemAt(url, withItemAt: temporary)
            rows = kept
        } catch {
            try? FileManager.default.removeItem(at: temporary)
        }
    }

    /// 某个题型的统计：已练字数、总次数、正确次数。
    func stats(kind: PracticeKind) -> (practiced: Int, attempts: Int, correct: Int) {
        var practiced = 0, attempts = 0, correct = 0
        for (key, row) in rows {
            let fields = key.split(separator: "\t")
            guard fields.count == 2, fields[1] == Substring(kind.rawValue) else { continue }
            practiced += 1
            attempts += row.attempts
            correct += row.correct
        }
        return (practiced, attempts, correct)
    }

    /// 删除全部进度（重置）。
    func reset() {
        rows = [:]
        try? FileManager.default.removeItem(at: url)
    }

    var summary: String {
        let attempts = rows.values.reduce(0) { $0 + $1.attempts }
        let correct = rows.values.reduce(0) { $0 + $1.correct }
        guard attempts > 0 else { return "还没有练习记录" }
        return "已练 \(rows.count) 字 · \(attempts) 次 · 正确率 \(correct * 100 / attempts)%"
    }
}


/// 薄弱字清单（ADR-335）：混输下靠拼音兜底打出来的单字，说明它的五笔码还没记住。
///
/// **默认不记**（`practice.collect_weak_chars` 关）；只存本机一个有界 TSV，删除即清空；
/// 只用来让「完整码」练习多出这些字，**不参与候选排序、不上报**。
final class WeakChars {
    static let shared = WeakChars(url: defaultURL())
    static let maxRows = 500
    private(set) var rows: [String: (count: Int, lastSeen: Int)] = [:]
    let url: URL

    static let maxBytes = 64 * 1024

    init(url: URL) {
        self.url = url
        guard let data = try? Data(contentsOf: url), data.count <= Self.maxBytes,
              let text = String(data: data, encoding: .utf8) else { return }
        for line in text.split(separator: "\n") where !line.hasPrefix("#") {
            let fields = line.split(separator: "\t").map(String.init)
            guard fields.count == 3, fields[0].count == 1,
                  let count = Int(fields[1]), let last = Int(fields[2]),
                  count > 0, count <= 1_000_000, last >= 0 else { continue }
            rows[fields[0]] = (min(count, Self.maxRowsValue), last)
        }
        trim()
    }

    private static let maxRowsValue = 1_000_000

    private func trim() {
        while rows.count > Self.maxRows {
            guard let drop = rows.min(by: { ($0.value.count, $0.value.lastSeen) < ($1.value.count, $1.value.lastSeen) }) else { break }
            rows[drop.key] = nil
        }
    }

    /// 薄弱字文件同样跟随 `LAMPYRIS_SUPPORT_DIR`（ADR-215/340）。
    static func defaultURL(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        applicationSupport: URL? = FileManager.default.urls(
            for: .applicationSupportDirectory, in: .userDomainMask
        ).first
    ) -> URL {
        let base = ImePaths.supportDirectory(environment: environment, applicationSupport: applicationSupport)
            ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("Lampyris", isDirectory: true)
        return base.appendingPathComponent("weak-chars.tsv")
    }

    func contains(_ char: String) -> Bool { rows[char] != nil }

    /// 记一次；只收单个汉字。超过上限时丢掉次数最少、最久没出现的。
    func record(_ char: String, now: Int = Int(Date().timeIntervalSince1970)) {
        guard char.count == 1, char.unicodeScalars.allSatisfy({ $0.value >= 0x3400 }) else { return }
        rows[char] = ((rows[char]?.count ?? 0) + 1, now)
        if rows.count > Self.maxRows {
            let drop = rows.sorted { ($0.value.count, $0.value.lastSeen) < ($1.value.count, $1.value.lastSeen) }
                .prefix(rows.count - Self.maxRows)
            for item in drop { rows[item.key] = nil }
        }
        save()
    }

    /// 原子写：先写临时文件再替换；超限按行淘汰，不截半行。
    private func save() {
        let header = "# 萤火虫薄弱字清单 v1：字\t拼音兜底次数\t最近时间（离线，可删除清空）"
        var kept = rows
        func payload(_ values: [String: (count: Int, lastSeen: Int)]) -> String {
            var lines = [header]
            for (char, row) in values.sorted(by: { $0.key < $1.key }) {
                lines.append("\(char)\t\(row.count)\t\(row.lastSeen)")
            }
            return lines.joined(separator: "\n") + "\n"
        }
        var text = payload(kept)
        while kept.count > 1, text.utf8.count > Self.maxBytes {
            guard let drop = kept.min(by: { ($0.value.count, $0.value.lastSeen) < ($1.value.count, $1.value.lastSeen) }) else { break }
            kept[drop.key] = nil
            text = payload(kept)
        }
        if text.utf8.count > Self.maxBytes { kept = [:]; text = header + "\n" }
        let directory = url.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let temporary = directory.appendingPathComponent(".weak-chars.tsv.\(UUID().uuidString)")
        do {
            try text.write(to: temporary, atomically: false, encoding: .utf8)
            _ = try FileManager.default.replaceItemAt(url, withItemAt: temporary)
            rows = kept
        } catch {
            try? FileManager.default.removeItem(at: temporary)
        }
    }

    /// 清空并删除文件。
    func reset() {
        rows = [:]
        try? FileManager.default.removeItem(at: url)
    }
}

/// 一局练习的纯逻辑（无 AppKit），便于自动化测试跑通流程。
final class PracticeSession {
    struct Result {
        let correct: Bool
        let explanation: String
    }

    /// 已作答的一条快照（ADR-362）：回看只读这份快照，不再读写 `practice.tsv`。
    struct Entry {
        let question: PracticeQuestion
        /// 用户提交的答案：敲码题为字母串，识别码题为「末笔+结构」。
        let answer: String
        let result: Result
    }

    private(set) var kind: PracticeKind
    private(set) var question: PracticeQuestion?
    private let progress: PracticeProgress
    private(set) var bank: [PracticeQuestion] = []
    /// 本次练习窗口内已作答的题（按作答顺序）；`back()` / `next()` 在其中移动。
    private(set) var history: [Entry] = []
    /// 正在回看 `history` 的下标；`nil` = 停在最新题。
    private(set) var reviewIndex: Int?
    /// 当前显示的题已作答时的记录（刚答完或回看）；`nil` = 还没作答。
    private(set) var currentEntry: Entry?

    /// 是否处于回看状态（当前题不是「最新未作答题」）。
    var isReviewing: Bool { reviewIndex != nil }

    /// 能否回上一题：回看中看前面还有没有；停在最新题时看历史里有没有上一条。
    var canGoBack: Bool {
        if let reviewIndex { return reviewIndex > 0 }
        guard !history.isEmpty else { return false }
        return currentEntry == nil ? true : history.count > 1
    }

    /// 薄弱字清单：「完整码」题型里这些字额外加权（ADR-335）；`nil` = 不用。
    private var weak: WeakChars?
    /// 薄弱字的额外权重：相当于「错过一次」。
    static let weakBonus = 8

    init(kind: PracticeKind, progress: PracticeProgress, weak: WeakChars? = nil) {
        self.kind = kind
        self.progress = progress
        self.weak = weak
        reload()
    }

    func switchKind(_ kind: PracticeKind) {
        self.kind = kind
        reload()
    }

    /// 配置开关变化时更新薄弱字来源；关闭后既有列表不参与任何题型加权。
    func setWeak(_ weak: WeakChars?) {
        self.weak = weak
    }

    func reload() {
        bank = Practice.bank(kind: kind)
        question = nil
        history.removeAll()
        reviewIndex = nil
        currentEntry = nil
        next()
    }

    /// 出题权重（ADR-328）：错过的字多出、没练过的字优先于已掌握的字。
    ///
    /// 「欠账」= 错 1 次记 2、对 1 次还 1，封顶 4；即错一次要连对两次才回到基准。
    /// 只读 `practice.tsv` 已有的三列，不新增落盘内容，也不参与候选排序。
    static func weight(for row: PracticeProgress.Row?) -> Int {
        guard let row, row.attempts > 0 else { return 2 }
        let wrong = max(0, row.attempts - row.correct)
        let debt = min(4, max(0, wrong * 2 - row.correct))
        return 1 + debt * 4
    }

    /// 下一题：回看中先往后翻历史，翻到最后一条后再抽新题（ADR-362）。
    /// `pick` 仅供测试注入（参数为总权重，返回 `0..<总权重`）。
    @discardableResult
    func next(pick: (Int) -> Int = { Int.random(in: 0..<$0) }) -> PracticeQuestion? {
        if let index = reviewIndex {
            if index + 1 < history.count {
                show(history[index + 1], review: index + 1)
                return question
            }
            reviewIndex = nil
        }
        currentEntry = nil
        question = pickNext(pick: pick)
        return question
    }

    /// 回上一题：停在最新题时回最近一条作答；回看中再往前退一条。到头返回 `false`。
    @discardableResult
    func back() -> Bool {
        if let index = reviewIndex {
            guard index > 0 else { return false }
            show(history[index - 1], review: index - 1)
            return true
        }
        guard !history.isEmpty else { return false }
        let target = currentEntry == nil ? history.count - 1 : history.count - 2
        guard target >= 0 else { return false }
        show(history[target], review: target)
        return true
    }

    private func show(_ entry: Entry, review index: Int) {
        reviewIndex = index
        currentEntry = entry
        question = entry.question
    }

    /// 按权重抽下一题；题库多于一题时不连出同一个字。
    private func pickNext(pick: (Int) -> Int) -> PracticeQuestion? {
        let previous = question?.char
        let pool = bank.count > 1 ? bank.filter { $0.char != previous } : bank
        let weights = pool.map { question -> Int in
            let bonus = kind == .code && weak?.contains(question.char) == true ? Self.weakBonus : 0
            return Self.weight(for: progress.row(char: question.char, kind: kind)) + bonus
        }
        let total = weights.reduce(0, +)
        guard total > 0 else {
            question = nil
            return nil
        }
        var remaining = min(max(0, pick(total)), total - 1)
        question = pool.last
        for (candidate, weight) in zip(pool, weights) {
            if remaining < weight {
                question = candidate
                break
            }
            remaining -= weight
        }
        return question
    }

    /// 提交打字答案；`nil` 表示没有题目或这一题已经答过（ADR-362：答题只记一次）。
    func submitCode(_ answer: String) -> Result? {
        guard let question, reviewIndex == nil, currentEntry == nil else { return nil }
        let correct = Practice.judgeCode(answer, question: question)
        progress.record(char: question.char, kind: kind, correct: correct)
        // 码值统一在答案区展示，这里只回对错，避免同一信息出现两次。
        let result = Result(correct: correct, explanation: "")
        record(Entry(question: question, answer: answer, result: result))
        return result
    }

    /// 提交识别码选择；证据说明用**正确**的末笔与结构，而不是用户选的。
    func submitRecognition(stroke: String, structure: String) -> Result? {
        guard let question, question.recognition != nil, reviewIndex == nil, currentEntry == nil else {
            return nil
        }
        let correct = Practice.judgeRecognition(stroke: stroke, structure: structure, question: question)
        progress.record(char: question.char, kind: kind, correct: correct)
        let result = Result(correct: correct, explanation: "")
        record(Entry(question: question, answer: "\(stroke)+\(structure)", result: result))
        return result
    }

    /// 答错后重试（ADR-366）：只清"当前题已作答"指针，历史里这次错答保留、进度不回收，
    /// 用户可以重新作答；答对后 `retry()` 不再生效。
    @discardableResult
    func retry() -> Bool {
        guard reviewIndex == nil, let entry = currentEntry, !entry.result.correct else { return false }
        currentEntry = nil
        return true
    }

    private func record(_ entry: Entry) {
        currentEntry = entry
        history.append(entry)
    }

    var summary: String { progress.summary }
}

/// M2 首课「明天」（ADR-478）：步骤引用登记在 `data/lessons/first-lesson-v1.tsv`，
/// 答案全部从随包 B0、键位布局与核心词表现场解析；不写 `practice.tsv`、不改专项解锁或正确率。
final class FirstLessonSession {
    enum StepKind: String {
        case demo, quiz, choice, trial
    }

    /// Stable teaching role: flow progress and quiz results are kept separate.
    enum TeachingRole: String {
        case demo, guided, reinforcement, quiz, trial
    }

    struct Step {
        let id: String
        let kind: StepKind
        let target: String
        let capability: String
        let prompt: String
        let answer: String
        let fullCode: String?
        let shortCode: String?
        let roots: [(glyph: String, key: String)]

        var role: TeachingRole {
            switch (id, kind) {
            case ("practice_ming_1", .quiz): return .guided
            case ("key_month", .choice): return .reinforcement
            default:
                switch kind {
                case .demo: return .demo
                case .trial: return .trial
                case .choice: return .reinforcement
                case .quiz:
                    if !answer.isEmpty, prompt.lowercased().contains(answer.lowercased()) {
                        return .guided
                    }
                    return .quiz
                }
            }
        }
    }

    enum ItemResult: String {
        case solo, help, wrong, skip
    }

    struct ItemOutcome {
        let stepID: String
        let target: String
        let capability: String
        let role: TeachingRole
        let result: ItemResult
        let firstAttempt: String?
        let answer: String
    }

    struct TrialOutcome {
        let stepID: String
        let target: String
        let input: String
        let matches: Bool
        let firstMismatch: Int?
        let skipped: Bool
        let usedHelp: Bool
    }

    struct StepCompletion {
        let stepID: String
        let target: String
        let capability: String
        let role: TeachingRole
        let skipped: Bool
    }

    struct Settlement {
        let outcomes: [ItemOutcome]
        let trials: [TrialOutcome]
        let startedAt: Int
        let finishedAt: Int

        var soloCount: Int { outcomes.filter { $0.result == .solo }.count }
        var helpCount: Int { outcomes.filter { $0.result == .help }.count }
        var wrongCount: Int { outcomes.filter { $0.result == .wrong }.count }
        var skipCount: Int { outcomes.filter { $0.result == .skip }.count }

        var summary: String {
            if outcomes.isEmpty, !trials.isEmpty {
                let matched = trials.filter { $0.matches && !$0.skipped }.count
                return "试打一致 \(matched)/\(trials.count) · 独立答对 0/0 · 有提示 0 · 重试/错题 0 · 跳过 0"
            }
            return "独立答对 \(soloCount)/\(outcomes.count) · 有提示 \(helpCount) · 重试/错题 \(wrongCount) · 跳过 \(skipCount)"
        }
    }

    enum Event {
        case demonstrated(stepID: String, target: String,
                          roots: [(glyph: String, key: String)],
                          shortCode: String?, fullCode: String?)
        case firstAttempt(stepID: String, input: String, correct: Bool)
        case hinted(stepID: String, level: Int, message: String)
        case revealed(stepID: String, answer: String)
        case retried(stepID: String, input: String, correct: Bool)
        case reviewed(stepID: String, result: ItemResult?)
        case skipped(stepID: String)
        case trial(stepID: String, target: String, input: String,
                   matches: Bool, firstMismatch: Int?)
        case finished(Settlement)
    }

    private let steps: [Step]
    private let receiver: (Event) -> Void
    private let now: () -> Int
    private var started = false
    private var startedAt = 0
    private var index = 0
    private var reviewIndex: Int?
    private var finishedSettlement: Settlement?
    private var quizOutcomes: [String: ItemOutcome] = [:]
    private var quizOutcomeOrder: [String] = []
    private var completions: [String: StepCompletion] = [:]
    private var completionOrder: [String] = []
    private var trials: [TrialOutcome] = []
    private var firstAttempt: String?
    private var retrying = false
    private var wrongFirst = false
    private var hintLevel = 0
    private var revealed = false
    private var trialMismatch = false

    /// `steps` nil 时读取随包首课编排；`now` 可注入内存测试时钟。
    init?(steps: [Step]? = nil, receiver: @escaping (Event) -> Void,
          now: @escaping () -> Int = { Int(Date().timeIntervalSince1970) }) {
        if let steps {
            guard !steps.isEmpty else { return nil }
            self.steps = steps
        } else {
            guard let loaded = FirstLessonScript.load(), !loaded.isEmpty else { return nil }
            self.steps = loaded
        }
        self.receiver = receiver
        self.now = now
    }

    /// 目前可作答的步骤（演示步由 `start()` 自动展示后跳过；回看时为 nil）。
    var currentStep: Step? {
        guard started, finishedSettlement == nil, reviewIndex == nil, index < steps.count else { return nil }
        return steps[index]
    }

    var isReviewing: Bool { reviewIndex != nil }
    var isFinished: Bool { finishedSettlement != nil }
    var outcomesInOrder: [ItemOutcome] { quizOutcomeOrder.compactMap { quizOutcomes[$0] } }
    var trialsInOrder: [TrialOutcome] { trials }
    var completedCount: Int { completionOrder.count }

    func completion(for stepID: String) -> StepCompletion? { completions[stepID] }

    func outcome(for stepID: String) -> ItemOutcome? {
        guard let step = steps.first(where: { $0.id == stepID }) else { return nil }
        return quizOutcomes[quizKey(target: step.target, capability: step.capability)]
    }

    /// 开始课程：记录起始时钟，展示开头示范步（若存在）。
    func start() {
        guard !started else { return }
        started = true
        startedAt = now()
        advancePastDemos()
    }

    private func advancePastDemos() {
        while index < steps.count, steps[index].kind == .demo {
            let step = steps[index]
            receiver(.demonstrated(stepID: step.id, target: step.target,
                                   roots: step.roots, shortCode: step.shortCode,
                                   fullCode: step.fullCode))
            index += 1
        }
    }

    /// 请求提示（不结算、不改首答）；回看或结束后忽略。
    @discardableResult
    func requestHint() -> String? {
        guard let step = currentStep, step.kind != .demo else { return nil }
        hintLevel = max(1, hintLevel + 1)
        let message = hintMessage(for: step, input: firstAttempt ?? "")
        receiver(.hinted(stepID: step.id, level: hintLevel, message: message))
        return message
    }

    /// ⌘↩ 揭答：只标记本次使用了帮助，仍需用户提交；回看或结束后忽略。
    @discardableResult
    func reveal() -> String? {
        guard let step = currentStep, step.kind != .demo else { return nil }
        revealed = true
        receiver(.revealed(stepID: step.id, answer: step.answer))
        return step.answer
    }

    /// 提交当前步骤答案或试打文本。回看/结束/演示态返回 false。
    @discardableResult
    func submit(_ input: String) -> Bool {
        guard let step = currentStep, step.kind != .demo else { return false }
        if step.kind == .trial || step.role == .trial {
            let judged = PassageBank.judge(target: step.target, typed: input)
            let matches = judged.isExact && judged.total > 0
            receiver(.trial(stepID: step.id, target: step.target, input: input,
                            matches: matches, firstMismatch: matches ? nil : judged.firstMismatch))
            if matches {
                trials.append(TrialOutcome(stepID: step.id, target: step.target, input: input,
                                           matches: true, firstMismatch: nil, skipped: false,
                                           usedHelp: hintLevel > 0 || revealed))
                complete(step, skipped: false)
            } else {
                if firstAttempt == nil { firstAttempt = input }
                trialMismatch = true
                wrongFirst = true
            }
            return true
        }
        let normalized = input.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let correct = normalized == step.answer.lowercased()
        if !retrying {
            firstAttempt = input
            if step.role == .quiz {
                if correct {
                    settleQuiz(step, result: (hintLevel > 0 || revealed) ? .help : .solo,
                               firstAttempt: input)
                } else {
                    settleQuiz(step, result: .wrong, firstAttempt: input)
                }
            }
            receiver(.firstAttempt(stepID: step.id, input: input, correct: correct))
            if correct {
                complete(step, skipped: false)
            } else {
                wrongFirst = true
                retrying = true
                hintLevel = max(1, hintLevel)
                receiver(.hinted(stepID: step.id, level: hintLevel,
                                 message: hintMessage(for: step, input: input)))
            }
        } else {
            receiver(.retried(stepID: step.id, input: input, correct: correct))
            if correct {
                complete(step, skipped: false)
            } else {
                hintLevel += 1
                receiver(.hinted(stepID: step.id, level: hintLevel,
                                 message: hintMessage(for: step, input: input)))
            }
        }
        return true
    }

    /// 跳过当前项（未答测验记 skip；已有首错保留 wrong；不写专项进度）。
    @discardableResult
    func skip() -> Bool {
        guard let step = currentStep, step.kind != .demo else { return false }
        if step.kind == .trial || step.role == .trial {
            trials.append(TrialOutcome(stepID: step.id, target: step.target, input: "",
                                       matches: false, firstMismatch: nil, skipped: true,
                                       usedHelp: hintLevel > 0 || revealed))
        } else if step.role == .quiz {
            settleQuiz(step, result: .skip, firstAttempt: nil)
        }
        complete(step, skipped: true)
        receiver(.skipped(stepID: step.id))
        return true
    }

    /// 回看上一条已结算项（只读）。
    @discardableResult
    func back() -> Bool {
        guard started else { return false }
        var candidate = reviewIndex ?? index - 1
        if finishedSettlement != nil { candidate = index - 1 }
        while candidate >= 0 {
            let id = steps[candidate].id
            if let completion = completions[id] {
                reviewIndex = candidate
                let result = outcome(for: id)?.result ?? (completion.skipped ? .skip : nil)
                receiver(.reviewed(stepID: id, result: result))
                return true
            }
            candidate -= 1
        }
        return false
    }

    /// 结束回看回到当前进度。
    @discardableResult
    func resume() -> Bool {
        guard reviewIndex != nil else { return false }
        reviewIndex = nil
        return true
    }

    /// 结束课程并结算一次；再次调用返回同一结算且不重复发事件。
    @discardableResult
    func finish() -> Settlement {
        if let finishedSettlement { return finishedSettlement }
        if !started {
            started = true
            startedAt = now()
        }
        reviewIndex = nil
        let settlement = Settlement(outcomes: outcomesInOrder, trials: trials,
                                    startedAt: startedAt, finishedAt: now())
        finishedSettlement = settlement
        receiver(.finished(settlement))
        return settlement
    }

    private func quizKey(target: String, capability: String) -> String {
        "\(target)\t\(capability)"
    }

    /// Only a quiz step can settle once per target and capability in the same group.
    private func settleQuiz(_ step: Step, result: ItemResult, firstAttempt explicitAttempt: String?) {
        guard step.role == .quiz else { return }
        let key = quizKey(target: step.target, capability: step.capability)
        guard quizOutcomes[key] == nil else { return }
        let outcome = ItemOutcome(stepID: step.id, target: step.target,
                                  capability: step.capability, role: step.role,
                                  result: result,
                                  firstAttempt: explicitAttempt ?? firstAttempt,
                                  answer: step.answer)
        quizOutcomes[key] = outcome
        quizOutcomeOrder.append(key)
    }

    private func complete(_ step: Step, skipped: Bool) {
        let completion = StepCompletion(stepID: step.id, target: step.target,
                                        capability: step.capability, role: step.role,
                                        skipped: skipped)
        completions[step.id] = completion
        completionOrder.append(step.id)
        index += 1
        self.firstAttempt = nil
        retrying = false
        wrongFirst = false
        hintLevel = 0
        revealed = false
        trialMismatch = false
        advancePastDemos()
    }

    private func hintMessage(for step: Step, input: String) -> String {
        let expected = step.answer.lowercased()
        let given = input.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let common = zip(expected, given).prefix { $0 == $1 }.count
        if step.target == "明", expected == "je", common == 1 {
            return "第一位对了。右边是月，找月所在的键。"
        }
        if common > 0, common < expected.count {
            return "前 \(common) 位对了，再检查第 \(common + 1) 位。"
        }
        return "先看字根在哪个键，再按书写顺序敲；不会可按揭答。"
    }

    private static func firstMismatch(expected: String, actual: String) -> Int? {
        let left = Array(expected), right = Array(actual)
        for index in 0..<max(left.count, right.count) {
            if index >= left.count || index >= right.count || left[index] != right[index] {
                return index
            }
        }
        return nil
    }
}

/// 首课编排读取：只引用登记文件里的 明/日/月/天/明天，答案查现有表。
enum FirstLessonScript {
    static let allowedRefs: Set<String> = ["明", "日", "月", "天", "明天"]

    static func load() -> [FirstLessonSession.Step]? {
        guard let url = scriptURL(),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        var steps: [FirstLessonSession.Step] = []
        for raw in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty || line.hasPrefix("#") { continue }
            let fields = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            guard fields.count == 5,
                  let kind = FirstLessonSession.StepKind(rawValue: fields[1]) else { return nil }
            let id = fields[0], ref = fields[2], capability = fields[3], prompt = fields[4]
            guard allowedRefs.contains(ref),
                  let step = makeStep(id: id, kind: kind, ref: ref,
                                      capability: capability, prompt: prompt) else { return nil }
            steps.append(step)
        }
        return steps
    }

    static func makeStep(id: String, kind: FirstLessonSession.StepKind, ref: String,
                         capability: String, prompt: String) -> FirstLessonSession.Step? {
        if kind == .trial || capability == "trial" {
            let resolved: String?
            if ref.count == 1 {
                resolved = LearningHints.hint(for: ref)?.short2 ?? LearningHints.hint(for: ref)?.code
            } else {
                resolved = coreWordCode(ref) ?? (PassageBank.sentences.contains(ref) ? ref : nil)
            }
            guard let resolved, !resolved.isEmpty else { return nil }
            return FirstLessonSession.Step(id: id, kind: kind, target: ref, capability: capability,
                                           prompt: prompt, answer: resolved.lowercased(),
                                           fullCode: ref.count == 1 ? LearningHints.hint(for: ref)?.code : resolved.uppercased(),
                                           shortCode: ref.count == 1 ? LearningHints.hint(for: ref)?.short2 : nil,
                                           roots: ref.count == 1 ? (LearningHints.hint(for: ref)?.roots ?? []) : [])
        }
        if capability == "phrase" {
            guard (2...4).contains(ref.count), let code = coreWordCode(ref), !code.isEmpty else { return nil }
            return FirstLessonSession.Step(id: id, kind: kind, target: ref, capability: capability,
                                           prompt: prompt, answer: code.lowercased(),
                                           fullCode: code.uppercased(), shortCode: nil, roots: [])
        }
        if capability == "split" {
            guard let hint = LearningHints.hint(for: ref), hint.quality == "full",
                  let question = SplitQuestion.make(for: ref, layout: KeyRootLayout.load()) else { return nil }
            let answer = question.roots.map(\.glyph).joined()
            return FirstLessonSession.Step(id: id, kind: kind, target: ref, capability: capability,
                                           prompt: prompt, answer: answer,
                                           fullCode: hint.code, shortCode: hint.short2, roots: hint.roots)
        }
        if capability == "root_key", ref.count == 1 {
            let layout = KeyRootLayout.load()
            let hint = LearningHints.hint(for: ref)
            var key: String?
            if let recorded = hint?.roots.first(where: { $0.glyph == ref })?.key, !recorded.isEmpty {
                key = recorded.uppercased()
            } else {
                let matched = layout.entries.compactMap { letter, entry -> String? in
                    (entry.keyName == ref || entry.roots.contains(ref)) ? String(letter).uppercased() : nil
                }
                if matched.count == 1 { key = matched[0] }
                else if matched.isEmpty, let first = hint?.code?.first { key = String(first).uppercased() }
            }
            guard let key else { return nil }
            return FirstLessonSession.Step(id: id, kind: kind, target: ref, capability: capability,
                                           prompt: prompt, answer: key.lowercased(),
                                           fullCode: hint?.code, shortCode: hint?.short2,
                                           roots: hint?.roots ?? [])
        }
        guard ref.count == 1, let hint = LearningHints.hint(for: ref) else { return nil }
        let answer: String
        switch capability {
        case "short1", "code1":
            guard let short1 = hint.short1 else { return nil }
            answer = short1
        case "short2", "code2":
            guard let short2 = hint.short2 else { return nil }
            answer = short2
        case "short3", "code3":
            guard let short3 = hint.short3 else { return nil }
            answer = short3
        case "code":
            guard let code = hint.code, !code.isEmpty else { return nil }
            answer = code
        case "roots":
            guard let short2 = hint.short2 else { return nil }
            answer = short2
        case "recognition":
            guard let letter = hint.recognition?.letter, !letter.isEmpty else { return nil }
            answer = letter
        default:
            return nil
        }
        return FirstLessonSession.Step(id: id, kind: kind, target: ref, capability: capability,
                                       prompt: prompt, answer: answer.lowercased(),
                                       fullCode: hint.code, shortCode: hint.short2 ?? hint.short1 ?? hint.short3,
                                       roots: hint.roots)
    }

    private static func scriptURL() -> URL? {
        let name = "first-lesson-v1", ext = "tsv"
        let bundle = Bundle.main
        let candidates = [bundle.url(forResource: name, withExtension: ext),
                          bundle.bundleURL.appendingPathComponent("Resources/\(name).\(ext)"),
                          bundle.bundleURL.deletingLastPathComponent()
                              .appendingPathComponent("Resources/\(name).\(ext)")]
        return candidates.compactMap { $0 }
            .first { FileManager.default.fileExists(atPath: $0.path) }
    }

    /// 从核心五笔表读取指定词的码；不依赖专项练习的前 800 词。
    static func coreWordCode(_ word: String) -> String? {
        let name = "wubi86-core.tsv"
        let bundle = Bundle.main
        let candidates = [bundle.resourceURL?.appendingPathComponent(name),
                          bundle.bundleURL.appendingPathComponent("Resources/\(name)"),
                          bundle.bundleURL.deletingLastPathComponent()
                              .appendingPathComponent("Resources/\(name)")]
        guard let url = candidates.compactMap({ $0 })
            .first(where: { FileManager.default.fileExists(atPath: $0.path) }),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        for raw in text.split(separator: "\n") where !raw.hasPrefix("#") {
            let fields = raw.split(separator: "\t")
            guard fields.count >= 3, fields[1] == word, fields[0].count == 4 else { continue }
            return String(fields[0]).lowercased()
        }
        return nil
    }
}

/// M2 L1–L5 课程编排（T-LOOP-16 / ADR-486）：按需读 `course-v1.tsv`，只构建当前组的步骤。
struct LessonCourse {
    struct Row: Equatable {
        let unit: String
        let group: String
        let step: String
        let kind: String
        let ref: String
        let capability: String
        let prompt: String
    }

    struct Group: Equatable {
        let unit: String
        let id: String
        let rows: [Row]
    }

    let rows: [Row]
    let groups: [Group]
    let gaps: [String]

    static let units = ["L1", "L2", "L3", "L4", "L5", "L6", "L7"]

    static func load() -> LessonCourse? {
        let name = "course-v1", ext = "tsv"
        let bundle = Bundle.main
        let candidates = [bundle.url(forResource: name, withExtension: ext),
                          bundle.bundleURL.appendingPathComponent("Resources/\(name).\(ext)"),
                          bundle.bundleURL.deletingLastPathComponent()
                              .appendingPathComponent("Resources/\(name).\(ext)")]
        guard let url = candidates.compactMap({ $0 })
            .first(where: { FileManager.default.fileExists(atPath: $0.path) }),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        return parse(tsv: text)
    }

    static func parse(tsv: String) -> LessonCourse? {
        var rows: [Row] = []
        var gaps: [String] = []
        var groupOrder: [String] = []
        var groupIDs = Set<String>()
        var units = Set<String>()
        for raw in tsv.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = String(raw)
            if line.trimmingCharacters(in: .whitespaces).isEmpty { continue }
            if line.hasPrefix("#") {
                if line.hasPrefix("# gap ") { gaps.append(line) }
                continue
            }
            let fields = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            guard fields.count == 7 else { return nil }
            let row = Row(unit: fields[0], group: fields[1], step: fields[2], kind: fields[3],
                          ref: fields[4], capability: fields[5], prompt: fields[6])
            units.insert(row.unit)
            let key = "\(row.unit)\t\(row.group)"
            if !groupOrder.contains(key) {
                guard groupIDs.insert(row.group).inserted else { return nil }
                groupOrder.append(key)
            }
            rows.append(row)
        }
        guard !rows.isEmpty, units.contains("placement"),
              Self.units.allSatisfy({ units.contains($0) }) else { return nil }
        var groups: [Group] = []
        for key in groupOrder {
            let parts = key.split(separator: "\t").map(String.init)
            let members = rows.filter { $0.unit == parts[0] && $0.group == parts[1] }
            guard !members.isEmpty, members.count <= PracticeReviewPlanner.maxGroup else { return nil }
            guard Set(members.map(\.step)).count == members.count else { return nil }
            let targets = Set(members.map(\.ref))
            guard targets.count <= PracticeReviewPlanner.maxGroup else { return nil }
            groups.append(Group(unit: parts[0], id: parts[1], rows: members))
        }
        return LessonCourse(rows: rows, groups: groups, gaps: gaps)
    }

    func groups(for unit: String) -> [Group] {
        groups.filter { $0.unit == unit }
    }

    var teachingGroups: [Group] {
        groups.filter { Self.units.contains($0.unit) }
    }

    func group(id: String) -> Group? {
        groups.first { $0.id == id }
    }

    func nextGroup(after id: String) -> Group? {
        guard let index = groups.firstIndex(where: { $0.id == id }),
              index + 1 < groups.count else { return nil }
        let current = groups[index]
        let next = groups[index + 1]
        guard Self.units.contains(current.unit), next.unit == current.unit else { return nil }
        return next
    }

    func firstGroup(for unit: String) -> Group? { groups(for: unit).first }

    func steps(for group: Group) -> [FirstLessonSession.Step]? {
        var out: [FirstLessonSession.Step] = []
        for row in group.rows {
            guard let kind = FirstLessonSession.StepKind(rawValue: row.kind),
                  let step = FirstLessonScript.makeStep(id: "\(row.group):\(row.step):\(row.ref)",
                                                        kind: kind, ref: row.ref,
                                                        capability: row.capability, prompt: row.prompt)
            else { return nil }
            out.append(step)
        }
        return out
    }

    var coverageSummary: String {
        let l1 = rows.filter { $0.group.hasPrefix("l1-key-") && $0.step == "demo" }.count
        let l2 = rows.filter { $0.group.hasPrefix("l2-short1-") && $0.step == "demo" }.count
        let l4 = Set(rows.filter { $0.group.hasPrefix("l4-rec-") }.map { $0.group }).count
        var keyNames = Set<String>()
        for row in rows where row.group.hasPrefix("l5-keyname-") { keyNames.insert(row.ref) }
        return "L1 键 \(l1)/25 · L2 一级简码 \(l2)/25 · L4 识别码格 \(l4)/15 · L5 键名字 \(keyNames.count)/25"
    }
}

/// §2 五项定位题（只给一次建议，不保存等级；T-LOOP-16）。
enum LessonPlacement {
    struct Question: Equatable {
        let id: String
        let ref: String
        let prompt: String
        let answer: String
        let options: [String]
        let unit: String
    }

    static let order = [("p1", "L1"), ("p2", "L3"), ("p3", "L4"), ("p4", "L6"), ("p5", "L7")]

    static func questions(course: LessonCourse = LessonCourse.load() ?? LessonCourse(rows: [], groups: [], gaps: [])) -> [Question] {
        var out: [Question] = []
        let layout = KeyRootLayout.load()
        for (index, (pid, unit)) in order.enumerated() {
            guard let row = course.rows.first(where: { $0.unit == "placement" && $0.group == "placement-\(pid)" }),
                  let question = makeQuestion(id: pid, ref: row.ref, prompt: row.prompt, unit: unit,
                                              layout: layout) else { continue }
            if index == 0 || out.count == index { out.append(question) }
        }
        return out
    }

    private static func makeQuestion(id: String, ref: String, prompt: String, unit: String,
                                     layout: KeyRootLayout) -> Question? {
        switch id {
        case "p1":
            guard let q = SplitQuestion.make(for: ref, layout: layout) else { return nil }
            let answer = q.roots.map(\.glyph).joined()
            let reversed = q.roots.reversed().map(\.glyph).joined()
            let options = reversed == answer ? [answer] : [answer, reversed]
            return Question(id: id, ref: ref, prompt: prompt, answer: answer, options: options, unit: unit)
        case "p2":
            guard let q = SplitQuestion.make(for: ref, layout: layout) else { return nil }
            let answer = q.roots.map(\.glyph).joined()
            let reversed = q.roots.reversed().map(\.glyph).joined()
            let options = reversed == answer ? [answer] : [answer, reversed]
            return Question(id: id, ref: ref, prompt: prompt, answer: answer, options: options, unit: unit)
        case "p3":
            guard let hint = LearningHints.hint(for: ref), let rec = hint.recognition else { return nil }
            let answer = rec.letter.lowercased()
            let other = answer == "g" ? "f" : "g"
            return Question(id: id, ref: ref, prompt: prompt, answer: answer,
                            options: [answer, other], unit: unit)
        case "p4":
            guard let code = FirstLessonScript.coreWordCode(ref), code.count == 4 else { return nil }
            let other = String(code.prefix(3)) + (code.last == "u" ? "g" : "u")
            return Question(id: id, ref: ref, prompt: prompt, answer: code.lowercased(),
                            options: [code.lowercased(), other], unit: unit)
        case "p5":
            let original = "明天记得早起。"
            let wrong = "明天记得早走。"
            return Question(id: id, ref: ref, prompt: prompt, answer: original,
                            options: [original, wrong], unit: unit)
        default:
            return nil
        }
    }

    /// 第一项失误按顺序建议 L1/L3/L4/L6/L7；全部答对去 L7；没有作答从 L0 起。
    static func recommend(answers: [String: Bool]) -> String {
        if answers.isEmpty { return "L0" }
        for (pid, unit) in order {
            guard let correct = answers[pid] else { return unit }
            if !correct { return unit }
        }
        return "L7"
    }
}

/// M2 词组、同码、短句与回去写字（T-LOOP-17 / ADR-487）。
struct PhraseVerification {
    let word: String
    let code: String
    let contributions: [(glyph: String, code: String)]
}

struct PhraseTarget: Equatable {
    let text: String
    let code: String
}

enum PracticeMaterial: Equatable {
    case sentence(String)
    case word(String, String)
    case character(String, String)
}

enum PhraseTraining {
    static func verify(word: String) -> PhraseVerification? {
        let chars = word.map(String.init)
        guard (2...4).contains(chars.count),
              let core = FirstLessonScript.coreWordCode(word)?.uppercased(),
              core.count == 4 else { return nil }
        let spans: [Int]
        switch chars.count {
        case 2: spans = [2, 2]
        case 3: spans = [1, 1, 2]
        default: spans = [1, 1, 1, 1]
        }
        var contributions: [(glyph: String, code: String)] = []
        var joined = ""
        for (char, span) in zip(chars, spans) {
            guard let single = LearningHints.hint(for: char)?.code, single.count >= span else { return nil }
            let part = String(single.prefix(span)).uppercased()
            contributions.append((glyph: char, code: part))
            joined += part
        }
        guard joined == core else { return nil }
        return PhraseVerification(word: word, code: core.lowercased(), contributions: contributions)
    }

    static func coreWordCode(_ word: String) -> String? { FirstLessonScript.coreWordCode(word) }

    /// 从核心词表找包含目标的已核验 2–4 字词；不按任意位置截句。
    static func verifiedWord(containing target: String) -> (text: String, code: String)? {
        let name = "wubi86-core.tsv"
        let bundle = Bundle.main
        let candidates = [bundle.resourceURL?.appendingPathComponent(name),
                          bundle.bundleURL.appendingPathComponent("Resources/\(name)"),
                          bundle.bundleURL.deletingLastPathComponent().appendingPathComponent("Resources/\(name)")]
        guard let url = candidates.compactMap({ $0 })
            .first(where: { FileManager.default.fileExists(atPath: $0.path) }),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        var best: (word: String, code: String, weight: Int)?
        for raw in text.split(separator: "\n") where !raw.hasPrefix("#") {
            let fields = raw.split(separator: "\t")
            guard fields.count >= 3, fields[0].count == 4,
                  let weight = Int(fields[2]) else { continue }
            let word = String(fields[1])
            guard (2...4).contains(word.count), word.contains(target) else { continue }
            let code = String(fields[0]).lowercased()
            guard let verified = verify(word: word), verified.code.lowercased() == code else { continue }
            if best == nil || weight > best!.weight || (weight == best!.weight && word < best!.word) {
                best = (word, code, weight)
            }
        }
        return best.map { ($0.word, $0.code) }
    }
}

/// 组词/同码练习：先看候选文字选目标，翻页、取消、改逐字、拼音兜底都有重试路线。
final class PhrasePracticeSession {
    enum Route: String { case whole, perChar, pinyin, cancelled, retry }

    let pageSize: Int
    private let pages: [[PhraseTarget]]
    private(set) var pageIndex = 0
    private(set) var selected: PhraseTarget?
    private(set) var route: Route = .whole
    private(set) var attempts = 0
    private(set) var feedback = ""

    init(candidates: [PhraseTarget], pageSize: Int = 2) {
        self.pageSize = max(1, pageSize)
        var grouped: [[PhraseTarget]] = []
        var index = 0
        while index < candidates.count {
            let end = min(candidates.count, index + self.pageSize)
            grouped.append(Array(candidates[index..<end]))
            index = end
        }
        self.pages = grouped
    }

    var visibleTexts: [String] { pages.indices.contains(pageIndex) ? pages[pageIndex].map(\.text) : [] }
    var pageCount: Int { pages.count }

    @discardableResult
    func select(byVisibleText text: String) -> Bool {
        guard let found = pages.flatMap({ $0 }).first(where: { $0.text == text }) else { return false }
        selected = found
        route = .whole
        attempts = 0
        feedback = "看文字选目标：\(found.text)"
        return true
    }

    @discardableResult
    func selectVisible(at position: Int) -> PhraseTarget? {
        guard pages.indices.contains(pageIndex), pages[pageIndex].indices.contains(position) else { return nil }
        let target = pages[pageIndex][position]
        selected = target
        route = .whole
        attempts = 0
        feedback = "按当前页文字确认：\(target.text)"
        return target
    }

    func nextPage() { guard !pages.isEmpty else { return }; pageIndex = (pageIndex + 1) % pages.count }
    func previousPage() { guard !pages.isEmpty else { return }; pageIndex = (pageIndex + pages.count - 1) % pages.count }

    func cancel() {
        guard selected != nil else { return }
        route = .cancelled
        attempts += 1
        feedback = "已取消本次合成；可重试、翻页或改逐字/拼音。"
    }

    func retry() {
        guard selected != nil else { return }
        route = .whole
        feedback = "重试：先看候选文字，再确认。"
    }

    func switchToPerChar() {
        guard selected != nil else { return }
        route = .perChar
        feedback = "改为逐字输入：不会的字可先兜底。"
    }

    func switchToPinyin() {
        guard selected != nil else { return }
        route = .pinyin
        feedback = "改为拼音兜底：先把话写完。"
    }

    @discardableResult
    func submit(_ input: String) -> Bool {
        guard let selected else { return false }
        attempts += 1
        if input.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == selected.code.lowercased() {
            route = .whole
            feedback = "文字一致：\(selected.text)（只说明文字匹配，不代表掌握五笔）"
            return true
        }
        route = .retry
        feedback = "词码不对：看候选文字，可改逐字或拼音兜底。"
        return false
    }

    @discardableResult
    func submitFallback(text input: String) -> Bool {
        guard let selected, route == .pinyin || route == .perChar || route == .cancelled else { return false }
        attempts += 1
        if input.trimmingCharacters(in: .whitespacesAndNewlines) == selected.text {
            route = .whole
            feedback = "兜底完成：\(selected.text)；可稍后回练。"
            return true
        }
        route = .retry
        feedback = "兜底文字不一致：重新输入或回练。"
        return false
    }
}


enum SentencePractice {
    static func carryBack(sentence: String, mismatchIndex: Int) -> String? {
        let compact = Array(sentence.filter { !$0.isWhitespace })
        guard compact.indices.contains(mismatchIndex) else { return nil }
        let ch = String(compact[mismatchIndex])
        guard let hint = LearningHints.hint(for: ch), !hint.isUnknown, !hint.isPartial else { return nil }
        return ch
    }

    /// D20 句长升序、原序平手；优先换句，缺句回退核心词或裸字；无匹配返回 nil。
    static func chooseMaterial(target: String, after previous: String? = nil,
                               sentences: [String] = PassageBank.sentences) -> PracticeMaterial? {
        let matches = sentences.enumerated().filter { $0.element.contains(target) && $0.element != previous }
            .sorted { lhs, rhs in
                let lc = lhs.element.filter { !$0.isWhitespace }.count
                let rc = rhs.element.filter { !$0.isWhitespace }.count
                return lc != rc ? lc < rc : lhs.offset < rhs.offset
            }
        if let first = matches.first { return .sentence(first.element) }
        if let word = PhraseTraining.verifiedWord(containing: target) { return .word(word.text, word.code) }
        if let hint = LearningHints.hint(for: target), hint.quality == "full",
           let code = hint.code, !code.isEmpty {
            return .character(target, code.lowercased())
        }
        return nil
    }
}

/// 短句/自测组会话：只为文字一致与重试路线，不读外部文稿、不自动发送按键。
final class SentenceTrainingSession {
    let target: String
    private(set) var typed = ""
    private(set) var attempts = 0
    private(set) var committed = false
    private(set) var finished = false
    private(set) var lastResult: PassageBank.Result?

    init(target: String) { self.target = target }

    @discardableResult
    func submit(_ text: String) -> PassageBank.Result {
        if committed, let lastResult { return lastResult }
        let result = PassageBank.judge(target: target, typed: text)
        typed = text
        attempts += 1
        lastResult = result
        if result.isExact { committed = true }
        return result
    }

    /// 已自动上屏：不再敲空格，不重复追加文本。
    @discardableResult
    func autoCommitted(_ text: String) -> Bool {
        if committed { return true }
        let result = PassageBank.judge(target: target, typed: text)
        typed = text
        attempts += 1
        lastResult = result
        if result.isExact {
            committed = true
            return true
        }
        return false
    }

    func retry() {
        guard !committed else { return }
        typed = ""
        lastResult = nil
    }

    func nextTarget() -> String? {
        guard let material = SentencePractice.chooseMaterial(target: "明天", after: target) else { return nil }
        if case .sentence(let next) = material, next != target { return next }
        return nil
    }

    func carryBack() -> String? {
        guard let mismatch = lastResult?.firstMismatch else { return nil }
        return SentencePractice.carryBack(sentence: target, mismatchIndex: mismatch)
    }

    func finish() {
        typed = ""
        committed = false
        lastResult = nil
        finished = true
    }
}

enum ReviewCapability {
    static let all = PracticeReviewStore.capabilities
}

/// M2 练习复习摘要（ADR-481 / M2 §4）：六列有界、可删除、未知版本只读。
/// 只存已核验题面 ID、能力与调度摘要；不收自由文本、错码、应用、用时或偏好。
final class PracticeReviewStore {
    struct Row: Equatable {
        let promptID: String
        let capability: String
        var stage: Int
        var due: Int
        var lastSettled: Int
        var result: String
    }
    enum StoreError: Error { case invalid(String), readOnly(String), io(String) }

    static let maxRows = 3000
    static let maxBytes = 256 * 1024
    static let header = "# practice-review-v1"
    static let capabilities: Set<String> = ["roots", "code1", "code2", "code3", "code",
                                            "phrase", "recognition", "split"]
    static let results: Set<String> = ["wrong", "help", "skip", "solo"]
    private(set) var rows: [String: Row] = [:]
    private(set) var loadWarning: String?
    private(set) var loadError: String?
    private(set) var readOnly = false
    let url: URL

    init(url: URL) {
        self.url = url
        load()
    }

    static func defaultURL(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        applicationSupport: URL? = FileManager.default.urls(
            for: .applicationSupportDirectory, in: .userDomainMask).first
    ) -> URL {
        let base = ImePaths.supportDirectory(environment: environment, applicationSupport: applicationSupport)
            ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("Lampyris", isDirectory: true)
        return base.appendingPathComponent("practice-review.tsv")
    }

    private static func key(_ id: String, _ capability: String) -> String { "\(id)\t\(capability)" }

    private static func valid(_ row: Row) -> Bool {
        !row.promptID.isEmpty && row.promptID.count <= 16
            && !row.promptID.contains(where: { $0 == "\t" || $0 == "\n" || $0 == "\r" })
            && capabilities.contains(row.capability)
            && (0...4).contains(row.stage)
            && row.due >= 0 && row.due <= 10_000_000_000
            && row.lastSettled >= 0 && row.lastSettled <= 10_000_000_000
            && results.contains(row.result)
    }

    private func load() {
        guard let data = try? Data(contentsOf: url) else { return }
        guard data.count <= Self.maxBytes else {
            loadError = "练习复习摘要超过大小上限"
            readOnly = true
            return
        }
        guard let text = String(data: data, encoding: .utf8) else {
            loadError = "练习复习摘要不是 UTF-8"
            readOnly = true
            return
        }
        var lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        guard let first = lines.first.map(String.init), first == Self.header else {
            loadError = "练习复习摘要版本未知或缺少文件头"
            readOnly = true
            return
        }
        lines.removeFirst()
        var skipped = 0
        for line in lines {
            if line.isEmpty { continue }
            let fields = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            guard fields.count == 6,
                  let stage = Int(fields[2]), let due = Int(fields[3]),
                  let settled = Int(fields[4]) else {
                skipped += 1
                continue
            }
            let row = Row(promptID: fields[0], capability: fields[1], stage: stage,
                          due: due, lastSettled: settled, result: fields[5])
            guard Self.valid(row) else { skipped += 1; continue }
            rows[Self.key(row.promptID, row.capability)] = row
        }
        if skipped > 0 { loadWarning = "跳过 \(skipped) 行无效练习记录" }
        while rows.count > Self.maxRows { evictOne(&rows) }
    }

    private func evictOne(_ values: inout [String: Row]) {
        let stage4 = values.filter { $0.value.stage == 4 }
        let pool = stage4.isEmpty ? values : stage4
        guard let victim = pool.min(by: {
            if $0.value.lastSettled != $1.value.lastSettled {
                return $0.value.lastSettled < $1.value.lastSettled
            }
            return $0.key < $1.key
        }) else { return }
        values[victim.key] = nil
    }

    private func serialized(_ values: [String: Row]) -> String {
        var lines = [Self.header]
        for row in values.values.sorted(by: {
            ($0.promptID, $0.capability) < ($1.promptID, $1.capability)
        }) {
            lines.append("\(row.promptID)\t\(row.capability)\t\(row.stage)\t\(row.due)\t\(row.lastSettled)\t\(row.result)")
        }
        return lines.joined(separator: "\n") + "\n"
    }

    private func commit(_ values: inout [String: Row]) throws {
        var kept = values
        while kept.count > Self.maxRows { evictOne(&kept) }
        var text = serialized(kept)
        while kept.count > 1, text.utf8.count > Self.maxBytes {
            evictOne(&kept)
            text = serialized(kept)
        }
        if text.utf8.count > Self.maxBytes {
            kept = [:]
            text = Self.header + "\n"
        }
        let directory = url.deletingLastPathComponent()
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        } catch {
            throw StoreError.io("无法创建练习数据目录")
        }
        let temporary = directory.appendingPathComponent(".practice-review.tsv.\(UUID().uuidString)")
        do {
            try text.write(to: temporary, atomically: false, encoding: .utf8)
            if FileManager.default.fileExists(atPath: url.path) {
                _ = try FileManager.default.replaceItemAt(url, withItemAt: temporary)
            } else {
                try FileManager.default.moveItem(at: temporary, to: url)
            }
            values = kept
            rows = kept
        } catch {
            try? FileManager.default.removeItem(at: temporary)
            throw StoreError.io("保存练习复习摘要失败")
        }
    }

    func record(_ row: Row) throws {
        guard Self.valid(row) else { throw StoreError.invalid("练习复习记录字段非法") }
        if readOnly { throw StoreError.readOnly(loadError ?? "当前文件只读") }
        var next = rows
        next[Self.key(row.promptID, row.capability)] = row
        try commit(&next)
    }

    func remove(promptID: String, capability: String) throws {
        guard !promptID.isEmpty else { throw StoreError.invalid("题面 ID 为空") }
        if readOnly { throw StoreError.readOnly(loadError ?? "当前文件只读") }
        var next = rows
        next[Self.key(promptID, capability)] = nil
        try commit(&next)
    }

    func reset() throws {
        if readOnly { throw StoreError.readOnly(loadError ?? "当前文件只读") }
        do {
            if FileManager.default.fileExists(atPath: url.path) {
                try FileManager.default.removeItem(at: url)
            }
            rows = [:]
        } catch {
            throw StoreError.io("删除练习复习摘要失败")
        }
    }

    func row(promptID: String, capability: String) -> Row? {
        rows[Self.key(promptID, capability)]
    }

    var summary: String {
        guard !rows.isEmpty else { return "还没有练习复习记录" }
        let learning = rows.values.filter { $0.stage >= 1 && $0.stage <= 4 }.count
        let due = rows.values.filter { $0.stage < 4 }.count
        return "复习摘要 \(rows.count) 条 · 在学 \(learning) · 待巩固 \(due)"
    }
}

/// 薄弱字采集策略（ADR-484 / T-LOOP-14）：只接受开关开启时，混输中唯一来源为拼音兜底的单个可练汉字。
enum WeakCharPolicy {
    static func shouldRecord(enabled: Bool, text: String, mode: String,
                             offered: [ImeCandidate], hasFullCode: Bool) -> Bool {
        guard enabled, mode == "mixed", hasFullCode else { return false }
        guard text.count == 1, let scalar = text.unicodeScalars.first, scalar.value >= 0x3400 else { return false }
        let matches = offered.filter { $0.text == text }
        return matches.count == 1 && matches[0].source == .pinyin
    }
}

/// M2 复习调度纯函数（ADR-482 / M2 §4）：只算队列与结算，不读文件、不在按键时运行。
enum PracticeReviewPlanner {
    static let day = 86_400
    static let maxGroup = 5

    struct PlanItem: Equatable {
        let promptID: String
        let capability: String
        let reasons: [String]
    }

    private struct Candidate {
        let promptID: String
        let capability: String
        let reason: String
        let sourceRank: Int // 0 specified, 1 due summary, 2 old/recent wrong, 3 weak fallback
        let due: Int
        let weight: Int
        let lastSeen: Int
    }

    private static func interval(forStage stage: Int) -> Int {
        switch stage {
        case 1: return day
        case 2: return 3 * day
        case 3: return 7 * day
        default: return 14 * day
        }
    }

    /// 把首答结果写入摘要：独立正确且到期才晋级；提前答对不延后；错/提示/跳过回阶段 0。
    static func settle(existing: PracticeReviewStore.Row?, promptID: String, capability: String,
                       outcome: String, now: Int) -> PracticeReviewStore.Row {
        let result = PracticeReviewStore.results.contains(outcome) ? outcome : "wrong"
        if result == "solo" {
            if let old = existing {
                // 时钟回拨不连升，保持原到期时间。
                if now < old.lastSettled {
                    return PracticeReviewStore.Row(promptID: promptID, capability: capability,
                                                   stage: old.stage, due: old.due,
                                                   lastSettled: old.lastSettled, result: "solo")
                }
                // 提前答对不延后到期。
                if now < old.due {
                    return PracticeReviewStore.Row(promptID: promptID, capability: capability,
                                                   stage: old.stage, due: old.due,
                                                   lastSettled: now, result: "solo")
                }
                let stage = min(4, old.stage + 1)
                return PracticeReviewStore.Row(promptID: promptID, capability: capability,
                                               stage: stage, due: now + interval(forStage: stage),
                                               lastSettled: now, result: "solo")
            }
            return PracticeReviewStore.Row(promptID: promptID, capability: capability,
                                           stage: 1, due: now + interval(forStage: 1),
                                           lastSettled: now, result: "solo")
        }
        let lastSettled = max(now, existing?.lastSettled ?? now)
        return PracticeReviewStore.Row(promptID: promptID, capability: capability,
                                       stage: 0, due: now, lastSettled: lastSettled, result: result)
    }

    /// 组题：指定字占首席，其后到期摘要、旧错题、开关开启的兜底字；最多 5 个不同目标。
    static func plan(now: Int,
                     weakEnabled: Bool,
                     weakRows: [String: (count: Int, lastSeen: Int)],
                     progressRows: [String: PracticeProgress.Row],
                     reviewRows: [PracticeReviewStore.Row],
                     available: (String, String) -> Bool,
                     specified: [(promptID: String, capability: String)] = []) -> [PlanItem] {
        var candidates: [Candidate] = []
        // 指定字先占一席。
        for item in specified.prefix(1) where available(item.promptID, item.capability) {
            candidates.append(Candidate(promptID: item.promptID, capability: item.capability,
                                        reason: "specified", sourceRank: 0, due: 0,
                                        weight: 0, lastSeen: now))
        }
        // 到期摘要。
        for row in reviewRows where row.due <= now && available(row.promptID, row.capability) {
            candidates.append(Candidate(promptID: row.promptID, capability: row.capability,
                                        reason: "due", sourceRank: 1, due: row.due,
                                        weight: 0, lastSeen: row.lastSettled))
        }
        // 已有错题：优先没有对应摘要，或专项有新尝试晚于摘要的最近结算。
        let summaryLatest: [String: Int] = reviewRows.reduce(into: [:]) { map, row in
            map[row.promptID] = max(map[row.promptID] ?? -1, row.lastSettled)
        }
        let existingSummaryKeys = Set(reviewRows.map { "\($0.promptID)\t\($0.capability)" })
        for (key, row) in progressRows {
            let fields = key.split(separator: "\t").map(String.init)
            guard fields.count == 2, fields[0].count == 1 else { continue }
            let char = fields[0], capability = fields[1]
            guard available(char, capability) else { continue }
            let weight = PracticeSession.weight(for: row)
            let wrong = row.attempts > row.correct
            let hasSummary = existingSummaryKeys.contains(key)
            let newer = row.lastSeen > (summaryLatest[char] ?? -1)
            let include = (weight > 1 && (!hasSummary || newer)) || (wrong && newer)
            guard include else { continue }
            let reason = (hasSummary && newer) ? "recent_wrong" : "old_wrong"
            candidates.append(Candidate(promptID: char, capability: capability,
                                        reason: reason, sourceRank: 2, due: 0,
                                        weight: weight, lastSeen: row.lastSeen))
        }
        // 兜底字：仅开关开启且有核验全码；已有摘要时只在兜底时间严格晚于结算时回队。
        if weakEnabled {
            let reviewByKey = Dictionary(uniqueKeysWithValues: reviewRows.map {
                ("\($0.promptID)\t\($0.capability)", $0)
            })
            for (char, row) in weakRows where char.count == 1 && row.count > 0 {
                guard available(char, "code") else { continue }
                if let summary = reviewByKey["\(char)\tcode"], row.lastSeen <= summary.lastSettled {
                    continue
                }
                candidates.append(Candidate(promptID: char, capability: "code",
                                            reason: "weak", sourceRank: 3, due: 0,
                                            weight: row.count, lastSeen: row.lastSeen))
            }
        }

        // 同字多原因合并：保留来源/到期/权重优先级最高的一条能力，合并原因。
        var chosen: [String: (Candidate, [String])] = [:]
        for candidate in candidates {
            if var entry = chosen[candidate.promptID] {
                if !entry.1.contains(candidate.reason) { entry.1.append(candidate.reason) }
                let better: Bool
                if candidate.sourceRank != entry.0.sourceRank {
                    better = candidate.sourceRank < entry.0.sourceRank
                } else if candidate.sourceRank == 1 && candidate.due != entry.0.due {
                    better = candidate.due < entry.0.due
                } else if candidate.weight != entry.0.weight {
                    better = candidate.weight > entry.0.weight
                } else if candidate.lastSeen != entry.0.lastSeen {
                    better = candidate.lastSeen > entry.0.lastSeen
                } else if candidate.capability != entry.0.capability {
                    better = candidate.capability < entry.0.capability
                } else {
                    better = false
                }
                if better { entry.0 = candidate }
                chosen[candidate.promptID] = entry
            } else {
                chosen[candidate.promptID] = (candidate, [candidate.reason])
            }
        }
        let merged = chosen.map { ($0.value.0, $0.value.1) }
        let sorted = merged.sorted { lhs, rhs in
            let a = lhs.0, b = rhs.0
            if a.sourceRank != b.sourceRank { return a.sourceRank < b.sourceRank }
            switch a.sourceRank {
            case 1:
                if a.due != b.due { return a.due < b.due }
            case 2, 3:
                if a.weight != b.weight { return a.weight > b.weight }
            default:
                break
            }
            if a.lastSeen != b.lastSeen { return a.lastSeen > b.lastSeen }
            if a.promptID != b.promptID { return a.promptID.utf8.lexicographicallyPrecedes(b.promptID.utf8) }
            return a.capability < b.capability
        }
        return sorted.prefix(maxGroup).map {
            PlanItem(promptID: $0.0.promptID, capability: $0.0.capability, reasons: $0.1)
        }
    }
}
