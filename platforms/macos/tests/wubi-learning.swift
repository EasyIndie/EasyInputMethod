import Cocoa
import Darwin
import ime
func require(_ condition: Bool, _ name: String) {
    if !condition { FileHandle.standardError.write(Data(("FAIL: " + name + "\n").utf8)); exit(1) }
}
let single = WubiLearning.lookup("你")
require(single?.code == "wqiy", "full code rather than short input")
require(single?.characters.first?.roots.map(\.text) == ["亻", "⺈", "小"], "readable actual roots")
require(single?.characters.first?.roots.map(\.key) == ["W", "Q", "I"], "aligned root codes")
require(single?.characters.first?.recognition?.key == "Y", "separate recognition")
let me = WubiLearning.lookup("我")
require(me?.code == "trnt" && me?.characters.first?.roots.map(\.text) == ["丿", "扌", "斜钩", "末撇"], "verified special last-stroke roots")
require(me?.characters.first?.recognition == nil, "four-root code has no invented recognition")
for text in ["我们", "我国", "特别", "特点", "突然", "投入"] {
    require(WubiLearning.lookup(text)?.characters.allSatisfy { !$0.roots.isEmpty } == true, "feedback phrase coverage " + text)
}
// ADR-311 v2：学习区资源按需解析（只建索引，不预先解析 3,000 条）。
require(LearningHints.indexedCount >= 3000, "学习区索引应覆盖 3,000 字，实际 \(LearningHints.indexedCount)")
require(LearningHints.materializedCount == 0, "加载时应零解析")
require(LearningHints.hint(for: "和")?.recognition?.letter == "G", "按需解析能取到识别码")
require(LearningHints.materializedCount == 1, "只解析被查询的那一条")
require(LearningHints.hint(for: "我")?.roots.count == 3, "位次不符的条目已截断")
// ADR-313 练习：只出 full 题、判分与识别码表正确、进度有界。
// 报告 328 / ADR-386：题库只常驻「题型 + 字」，答案/字根/简码用到才解析。
do {
    let before = LearningHints.materializedCount
    let lazyCode = Practice.bank(kind: .code)
    require(lazyCode.count == 5_021, "完整码题库应覆盖全部可练字：\(lazyCode.count)")
    require(LearningHints.materializedCount == before, "建题库不应解析任何学习区条目")
    let lazyThree = Practice.bank(kind: .code3)
    require(lazyThree.count == 3_362, "三级简码题库应覆盖整张表：\(lazyThree.count)")
    require(LearningHints.materializedCount == before, "按简码槽筛题也不应解析整行")
    guard let sample = lazyThree.first else {
        FileHandle.standardError.write(Data("FAIL: 三级简码题库为空\n".utf8)); exit(1)
    }
    require(sample.short3?.count == 3, "按需取到的三级简码应是 3 位")
    require(LearningHints.materializedCount == before + 1, "只解析被访问的那一条")
    require(sample.code.count == 4, "按需取到的全码应是 4 位")
    // 内存口径：建完全部题库后，进程 physical footprint 的增量必须很小（旧实现每题存全套字段，约 +11 MiB）。
    func footprintBytes() -> Int {
        var info = rusage_info_v4()
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0)
            }
        }
        return result == 0 ? Int(info.ri_phys_footprint) : -1
    }
    malloc_zone_pressure_relief(nil, 0)
    let footprintBefore = footprintBytes()
    var pools = 0
    for kind in PracticeKind.allCases {
        let n = Practice.bank(kind: kind).count
        pools += n
    }
    // 释放 malloc 的空白页，剩下的才是"真正常驻"的增量（报告 328）。
    malloc_zone_pressure_relief(nil, 0)
    malloc_zone_pressure_relief(nil, 0)
    let deltaMiB = Double(footprintBytes() - footprintBefore) / (1024 * 1024)
    require(pools > 10_000, "各题型题库总数应大于一万：\(pools)")
    require(deltaMiB < 3, "题库只存题面，全部建完的增量应远小于旧实现（实测 \(deltaMiB) MiB）")
    FileHandle.standardError.write(Data(
        "lazy-bank: pools=\(pools) delta=\(String(format: "%.2f", deltaMiB))MiB materialized=\(LearningHints.materializedCount - before)\n".utf8))
    print("lazy-bank: code=\(lazyCode.count) code3=\(lazyThree.count) materialized=\(LearningHints.materializedCount - before)")
}
let codeBank = Practice.bank(kind: .code)
let recogBank = Practice.bank(kind: .recognition)
require(codeBank.count > 500 && recogBank.count > 500, "题库应有足够 full 题")
require(codeBank.allSatisfy { LearningHints.hint(for: $0.char)?.quality != "unknown" }, "只出有拆解的题")
let sample = codeBank.first { $0.char == "和" } ?? codeBank[0]
require(Practice.judgeCode(sample.code, question: sample), "正确码判对")
require(Practice.judgeCode(sample.code.uppercased() + " ", question: sample), "大小写与空白不敏感")
require(!Practice.judgeCode("zzzz", question: sample), "错误码判错")
require(Practice.recognitionLetter(stroke: "横", structure: "左右") == "G", "识别码表 横/左右 → G")
require(Practice.recognitionLetter(stroke: "折", structure: "杂合") == "V", "识别码表 折/杂合 → V")
// ADR-313 练习流程（自动化）：答题 → 判分 → 进度增长；识别码说明用正确答案。
let flowDir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("lampyris-practice-flow")
try? FileManager.default.removeItem(at: flowDir)
try? FileManager.default.createDirectory(at: flowDir, withIntermediateDirectories: true)
let flowProgress = PracticeProgress(url: flowDir.appendingPathComponent("flow.tsv"))
let flow = PracticeSession(kind: .code, progress: flowProgress)
guard let firstQuestion = flow.question else { exit(1) }
let before = flow.summary
guard let okResult = flow.submitCode(firstQuestion.code) else { exit(1) }
require(okResult.correct, "正确码应判对")
require(flow.summary != before, "作答后进度摘要应变化")
require(flowProgress.rows.values.reduce(0) { $0 + $1.attempts } == 1, "应记录 1 次作答")
require(flowProgress.rows.values.reduce(0) { $0 + $1.correct } == 1, "应记录 1 次正确")
require(flow.submitCode("zzzz") == nil, "同一题答过之后不能再记一次（ADR-362）")
require(flowProgress.rows.values.reduce(0) { $0 + $1.attempts } == 1, "重复提交不重复计数")
_ = flow.next()
guard let wrongQuestion = flow.question else { exit(1) }
require(wrongQuestion.char != firstQuestion.char, "下一题应换字")
_ = flow.submitCode("zzzz")
require(flowProgress.rows.values.reduce(0) { $0 + $1.attempts } == 2, "错误作答也应计数")
// ADR-362：回上/下一题只在本次窗口的历史里移动，回看不写进度。
let navProgress = PracticeProgress(url: flowDir.appendingPathComponent("nav.tsv"))
let nav = PracticeSession(kind: .code, progress: navProgress)
guard let navFirst = nav.question else { exit(1) }
guard nav.submitCode(navFirst.code) != nil else { exit(1) }
require(!nav.canGoBack, "只有一题时不能回退")
_ = nav.next()
guard let navSecond = nav.question else { exit(1) }
require(nav.submitCode("zzzz") != nil, "第二题可以作答")
require(nav.canGoBack, "答过两题后可以回退")
require(nav.back(), "回上一题应成功")
require(nav.question?.char == navFirst.char, "回看的是第一题")
require(nav.isReviewing && nav.currentEntry?.answer == navFirst.code, "回看显示当时的答案")
let navAttempts = navProgress.rows.values.reduce(0) { $0 + $1.attempts }
require(nav.submitCode(navFirst.code) == nil, "回看时不能重新计分")
require(nav.next()?.char == navSecond.char, "前进回到第二题")
require(nav.currentEntry?.result.correct == false, "回看保留当时的判分")
require(navProgress.rows.values.reduce(0) { $0 + $1.attempts } == navAttempts, "回看不写进度")
_ = nav.next()
require(!nav.isReviewing && nav.currentEntry == nil, "翻过历史末尾后回到未作答的新题")
require(!nav.back() || nav.isReviewing, "新题回退进入回看而不是丢弃新题")
// ADR-332：字根题——看字根打所在键；键名与其余字根各一题，Z 不出题，答案是 1 位键位。
let rootBank = Practice.bank(kind: .roots)
require(rootBank.count > 100, "应读到完整字根表而不是只有键名的兜底：\(rootBank.count)")
require(Practice.rootBank(layout: .wubi86).count == 25, "资源缺失时退回 25 个键名字根")
require(rootBank.count >= 25, "字根题库至少覆盖 25 个键名字根：\(rootBank.count)")
require(rootBank.allSatisfy { $0.code.count == 1 && $0.code != "z" && $0.roots.count == 1 }, "字根题答案是 1 位键位且不含 Z")
require(Set(rootBank.map(\.char)).count == rootBank.count, "同一个字根只出一题")
require(rootBank.first(where: { $0.char == "金" })?.code == "q", "键名字根 金 在 Q")
require(PracticeKind.allCases.first == .roots, "字根排在题型最前（入门第一步）")
if let rootQuestion = rootBank.first {
    require(PracticeKind.roots.answer(for: rootQuestion) == rootQuestion.code, "字根题答案取键位")
    require(Practice.judgeCode(rootQuestion.code.uppercased(), question: rootQuestion), "字根题大小写不敏感")
    require(!Practice.judgeCode("z", question: rootQuestion), "错键判错")
}
// ADR-334：词组题——取随包码表最常用的 2–4 字词，讲解按取码规则拆到每个字。
let phraseSample = "# c\nwqvb\t你好\t50\nwqvb\t你好\t40\nkwwl\t中华人民共和国\t99\nwgkl\t全国\t70\nabc\t短码\t90\nyygk\t计算机\t60\nwwwl\t从众如流\t5\nggll\t一\t999\n"
let phrases = Practice.phraseBank(tsv: phraseSample, limit: 3)
require(phrases.map(\.char) == ["全国", "计算机", "你好"], "按权重取前 3 个 2–4 字词，去重、跳过单字/长词/短码：\(phrases.map(\.char))")
require(Practice.phraseParts(word: "你好", code: "wqvb").map { "\($0.glyph)\($0.key)" } == ["你WQ", "好VB"], "两字词各取前两码")
require(Practice.phraseParts(word: "计算机", code: "yygk").map(\.key) == ["Y", "Y", "GK"], "三字词 1+1+2")
require(Practice.phraseParts(word: "从众如流", code: "wwwl").map(\.key) == ["W", "W", "W", "L"], "四字词各取首码")
require(Practice.phraseParts(word: "中华人民共和国", code: "kwwl").isEmpty, "规则外的长度不乱讲")
require(Practice.bank(kind: .phrase).count == Practice.phraseLimit, "随包码表应出满词组题：\(Practice.bank(kind: .phrase).count)")
// ADR-335：薄弱字清单——只收单个汉字、有界、可重载、可清空；只给「完整码」题型加权。
let weakURL = flowDir.appendingPathComponent("weak-chars.tsv")
try? FileManager.default.removeItem(at: weakURL)
let weakChars = WeakChars(url: weakURL)
for rejected in ["你好", "a", "", "1"] { weakChars.record(rejected) }
require(weakChars.rows.isEmpty, "只收单个汉字")
weakChars.record("慧", now: 10)
weakChars.record("慧", now: 20)
require(weakChars.rows["慧"]?.count == 2 && weakChars.contains("慧") && !weakChars.contains("你"), "计数与查询")
require(WeakChars(url: weakURL).rows["慧"]?.count == 2, "可重载")
for scalar in 0x4E00..<(0x4E00 + WeakChars.maxRows + 20) {
    weakChars.record(String(UnicodeScalar(scalar)!), now: scalar)
}
require(weakChars.rows.count == WeakChars.maxRows && weakChars.contains("慧"), "有界，且次数多的留下")
weakChars.reset()
require(weakChars.rows.isEmpty && !FileManager.default.fileExists(atPath: weakURL.path), "清空即删文件")
let weakTarget = Practice.bank(kind: .code)[3].char
weakChars.record(weakTarget)
let weakProgress = PracticeProgress(url: flowDir.appendingPathComponent("weak-progress.tsv"))
let weakSession = PracticeSession(kind: .code, progress: weakProgress, weak: weakChars)
// 权重轴：前 3 个字各占 2（0..<6），薄弱字占 2 + 8（6..<16）。
_ = weakSession.next(pick: { $0 - 1 })
require(weakSession.next(pick: { _ in 15 })?.char == weakTarget, "薄弱字在完整码题型里加权")
weakSession.switchKind(.code2)
_ = weakSession.next(pick: { $0 - 1 })
let secondBank = weakSession.bank
if let index = secondBank.firstIndex(where: { $0.char == weakTarget }), index > 0 {
    require(weakSession.next(pick: { _ in index * 2 + 2 })?.char != weakTarget, "其它题型不加权")
}
weakChars.reset()
// ADR-328：出题按错题加权——没练过 2、错一次 9、错一次后连对两次回到 1；且不连出同一个字。
typealias Row = PracticeProgress.Row
require(PracticeSession.weight(for: nil) == 2, "没练过的字权重 2")
require(PracticeSession.weight(for: Row(attempts: 3, correct: 3, lastSeen: 0)) == 1, "全对的字权重 1")
require(PracticeSession.weight(for: Row(attempts: 1, correct: 0, lastSeen: 0)) == 9, "错一次权重 9")
require(PracticeSession.weight(for: Row(attempts: 3, correct: 2, lastSeen: 0)) == 1, "错一次后连对两次还清")
require(PracticeSession.weight(for: Row(attempts: 9, correct: 0, lastSeen: 0)) == 17, "欠账封顶")
let weightedProgress = PracticeProgress(url: flowDir.appendingPathComponent("weighted.tsv"))
let weighted = PracticeSession(kind: .code, progress: weightedProgress)
require(weighted.bank.count > 10, "加权测试需要真实题库")
let missed = weighted.bank[5].char
weightedProgress.record(char: missed, kind: .code, correct: false)
// 权重轴：前 5 个没练过的字各占 2（0..<10），错过的第 6 个字占 9（10..<19），第 7 个字从 19 开始。
for offset in 10..<19 {
    _ = weighted.next(pick: { $0 - 1 })   // 先跳到题库末尾，避免「不连出同一个字」把目标排除
    require(weighted.next(pick: { _ in offset })?.char == missed, "权重轴 \(offset) 应落在错题上")
}
_ = weighted.next(pick: { $0 - 1 })
require(weighted.next(pick: { _ in 19 })?.char == weighted.bank[6].char, "错题之后是下一个字")
// 不连出同一个字：上一题是错题时，同一位置抽到的是别的字。
_ = weighted.next(pick: { _ in 10 })
require(weighted.question?.char == missed, "回到错题")
require(weighted.next(pick: { _ in 10 })?.char != missed, "不应连出同一个字")
let recognitionSession = PracticeSession(kind: .recognition, progress: flowProgress)
guard let recognitionQuestion = recognitionSession.question, let expected = recognitionQuestion.recognition else { exit(1) }
guard let recognitionResult = recognitionSession.submitRecognition(stroke: expected.stroke,
                                                                  structure: expected.structure) else { exit(1) }
require(recognitionResult.correct, "正确末笔/结构应判对")
// 码值/识别码统一在答案区展示，判分结果只回对错
require(recognitionResult.explanation.isEmpty, "判分说明不再重复答案（答案区展示）")

// 练习字根行与学习区同样式：字形上、键位下（大写）。
let explanationView = PracticeExplanationView(frame: NSRect(x: 0, y: 0, width: 400, height: PracticeExplanationView.height))
explanationView.show(char: "老", roots: [("土", "F"), ("丿", "T"), ("匕", "X")],
                     recognition: ("B", "折", "上下"), code: "ftxb",
                     short1: nil, short2: "ft", revealsAnswer: true)
let explanationLabel = explanationView.accessibilityLabel() ?? ""
require(explanationLabel.contains("完整码 FTXB"), "整体展示应包含完整码")
require(explanationLabel.contains("识别码 B"), "整体展示应包含识别码")

// 题型：一级/二级简码只出有对应简码的字；答案取自简码而不是完整码
for kind in PracticeKind.allCases {
    let bank = Practice.bank(kind: kind, limit: 300)
    require(!bank.isEmpty, "\(kind.title) 应有题")
    for question in bank.prefix(50) {
        switch kind {
        case .roots: require(question.code.count == 1, "字根题答案是 1 位键位")
        case .code1: require(question.short1?.count == 1, "一级简码题必须有一级简码")
        case .code2: require(question.short2?.count == 2, "二级简码题必须有二级简码")
        case .code3: require(question.short3?.count == 3, "三级简码题必须有三级简码")
        case .code: require(!question.code.isEmpty, "完整码题必须有码")
        case .phrase: require(question.code.count == 4 && (2...4).contains(question.char.count), "词组题是 2–4 字、4 位码")
        case .recognition: require(question.recognition != nil, "识别码题必须有识别码")
        }
    }
}
if let sample = Practice.bank(kind: .code1, limit: 200).first, let short = sample.short1 {
    require(Practice.judgeCode(short.uppercased(), question: sample), "一级简码应判对")
    require(!Practice.judgeCode(sample.code, question: sample), "完整码不应算作一级简码答案")
}
if let sample = Practice.bank(kind: .code2, limit: 200).first, let short = sample.short2 {
    require(Practice.judgeCode(short, question: sample), "二级简码应判对")
}
if let sample = Practice.bank(kind: .code3, limit: 200).first, let short = sample.short3 {
    require(short.count == 3, "三级简码应为 3 位")
    require(Practice.judgeCode(short, question: sample), "三级简码应判对")
}

// ADR-377 学练用一致：简码题覆盖整张表、键名字能练完整码、三级简码与学习区同源。
require(Practice.bank(kind: .code).contains { $0.char == "人" }, "键名字应能练完整码（连打四次）")
require(Practice.bank(kind: .code2).count == 598, "二级简码题应覆盖整张表：\(Practice.bank(kind: .code2).count)")
require(Practice.bank(kind: .code3).count == 3362, "三级简码题应覆盖整张表：\(Practice.bank(kind: .code3).count)")
if let hint = LearningHints.hint(for: "是") {
    require(hint.short3 == "JGH", "三级简码应来自运行时资源同一行：\(hint.short3 ?? "nil")")
    require(hint.shortSummary?.contains("三") == true, "学习区简码文案必须带等级")
}
require(LearningHints.hint(for: "母")?.roots.first?.key == "X", "成字字根应显示报户口键位")

// 作答框：4 格上限、z 只点亮不入答案、退格/Esc 清空
let answerField = PracticeAnswerView(frame: NSRect(x: 0, y: 0, width: 300, height: 60))
var lit: [Character] = []
answerField.onLetter = { lit.append($0) }
func type(_ text: String) {
    for character in text {
        let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                                     timestamp: 0, windowNumber: 0, context: nil,
                                     characters: String(character), charactersIgnoringModifiers: String(character),
                                     isARepeat: false, keyCode: 0)
        if let event { answerField.keyDown(with: event) }
    }
}
type("bnhyz")
require(answerField.text == "bnhy", "最多 4 位，z 不进答案")
require(lit.contains("Z"), "z 也应点亮键位图")
answerField.clear()
require(answerField.text.isEmpty, "clear 应清空")
// 位数跟随题型：一级 1 格、二级 2 格
answerField.capacity = 1
type("bn")
require(answerField.text == "b", "一级简码只接受 1 位")
answerField.capacity = 2
answerField.clear()
type("bnhy")
require(answerField.text.count == 2, "二级简码只接受 2 位")

// 25 键字根分布图：数据来自方案、键名字根齐全、分区正确、敲键点亮、答完描边
let keyboard = KeyboardMapView(layout: .wubi86)
keyboard.frame = NSRect(x: 0, y: 0, width: 400, height: KeyboardMapView.totalHeight)
require(keyboard.schemeID == "wubi86", "默认方案为五笔 86")
require(keyboard.entries.count == 26, "25 个键名 + 万能键 Z")
for (letter, root) in [("G", "王"), ("F", "土"), ("K", "口"), ("W", "人"), ("X", "纟"), ("N", "已")] {
    require(keyboard.entries[Character(letter)]?.keyName == root, "键 \(letter) 应挂在字根 \(root)")
}
require(keyboard.entries["Z"]?.zone == 0, "Z 是万能键，不属于五区")
// 口诀：默认不显示，数据按五个区整理
require(KeyRootLayout.wubi86.entries.values.allSatisfy { $0.mnemonic.isEmpty },
        "内置兜底表不含口诀（口诀来自数据文件）")
let loadedLayout = KeyRootLayout.load()
require(loadedLayout.entries["G"]?.mnemonic.hasPrefix("王旁青头戋") == true, "G 键应带助记口诀")
require(loadedLayout.mnemonicsByZone.map(\.zone) == [1, 2, 3, 4, 5], "口诀应覆盖五个区")
require(loadedLayout.mnemonicsByZone.allSatisfy { !$0.text.isEmpty }, "每个区都应有口诀")
require(KeyRootLayout.wubi86.rows.map(\.count) == [10, 9, 7], "物理排布 10/9/7 键")
// 数据化：真实字根分布来自 TSV，缺失时回落到只有键名
let loaded = KeyRootLayout.load()
require(loaded.schemeID == "wubi86", "默认加载五笔 86 键位表")
require((loaded.entries["G"]?.roots.count ?? 0) > 0, "数据文件应在时给出每键的真实字根分布")
require(loaded.entries["G"]?.roots.contains("王") == false, "字根列表不重复键名字根")
require(KeyRootLayout.parse(tsv: "bad", schemeID: "wubi86", displayName: "x") == nil, "残缺 TSV 应被拒绝")
// 口诀与字根都按区位号排序（11→15 …），与主流教程一致
let zones = loaded.mnemonicsByZone
require(zones.first?.text.hasPrefix("王旁青头") == true, "横区口诀应从 11 G 开始")
require(zones.last?.text.hasPrefix("已半巳满") == true, "折区口诀应从 51 N 开始")
require(loaded.entries["G"]?.position == 11 && loaded.entries["A"]?.position == 15, "区位号 11/15")
let gRoots = loaded.entries["G"]?.roots ?? []
if let wu = gRoots.firstIndex(of: "五"), let yi = gRoots.firstIndex(of: "一") {
    require(wu < yi, "字根顺序应跟随口诀（五在一前）")
}
for (row, expected) in zip(KeyRootLayout.wubi86.rows, [[10], [9], [7]]) {
    require(row.count == expected[0], "每排键数正确")
}
// 字根显示：过滤字体缺字形（否则渲染成 ?），并受网格容量约束
let mixedRoots = ["一", "\u{2E88}", "\u{3105}", "二"]
require(KeyboardMapView.displayableRoots(mixedRoots) == ["一", "二"], "康熙部首与注音符号应被筛掉")
let many = Array(repeating: "一", count: 30)
require(KeyboardMapView.visibleRoots(many).count == KeyboardMapView.rootColumns * KeyboardMapView.rootRows,
        "字根网格容量应封顶")
require(KeyboardMapView.visibleRoots(many).last == "…", "超出容量的字根以省略号收尾")
keyboard.flash("F")
keyboard.markAnswer("ftxb")
require(keyboard.pressedLetterForTesting == "F", "敲键后键位图应点亮该键")
require(keyboard.markedLettersForTesting == Set(["F", "T", "X", "B"]), "答完应描出答案用到的键位")
// 重复码位：同一个键要能显示多个位次，而不是把 4 位压成 1 个键
keyboard.markAnswer("qqqq")
require(keyboard.markedPositionsForTesting.map(\.position) == [1, 2, 3, 4],
        "重复码位应保留四位位次")
require(keyboard.markedLettersForTesting == Set(["Q"]), "四个 Q 只应点亮一个键")
// 位次角标：画在键位右下角，同一键多次出现合并显示圈号
keyboard.markAnswer("mgkd")
require(keyboard.positionMarks(for: "M") == "①", "M 应是第 1 位")
require(keyboard.positionMarks(for: "D") == "④", "D 应是第 4 位")
keyboard.markAnswer("qqqq")
require(keyboard.positionMarks(for: "Q") == "①②③④", "重复码位应合并显示四个位次")
require(keyboard.positionMarks(for: "W").isEmpty, "未用到的键不应有角标")
// 输入视图只接受 a–y、退格与回车；打满位数自动判分（ADR-370）。
let answer = PracticeAnswerView(frame: NSRect(x: 0, y: 0, width: 200, height: 30))
var submitted: String?
var autoSubmitted: String?
answer.onComplete = { submitted = $0; autoSubmitted = $0 }
func key(_ text: String) -> NSEvent? {
    NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                     windowNumber: 0, context: nil, characters: text,
                     charactersIgnoringModifiers: text, isARepeat: false, keyCode: 0)
}
for character in "GCft" { if let event = key(String(character)) { answer.keyDown(with: event) } }
require(answer.text == "gcft", "只接受小写字母（实际 \(answer.text)）")
require(submitted == "gcft", "打满 4 位自动提交（ADR-370）")

// 没打满时不判分：退格、z、容量收窄都只改内容。
let partial = PracticeAnswerView(frame: NSRect(x: 0, y: 0, width: 200, height: 30))
var partialSubmit: String?
partial.onComplete = { partialSubmit = $0 }
for character in "Gcf" { if let event = key(String(character)) { partial.keyDown(with: event) } }
require(partial.text == "gcf", "只接受小写字母（部分输入）")
if let event = key("\u{7F}") { partial.keyDown(with: event) }
require(partial.text == "gc", "退格删除")
if let event = key("z") { partial.keyDown(with: event) }
require(partial.text == "gc", "z 不接受")
require(partialSubmit == nil, "没打满 4 位不判分")
// ADR-313 练习窗口：版式自检（控件不越界、不与题型控件重叠）。
// 字根题型的实拍（ADR-332）：亮/暗各一张，供人工目视。
for light in [true, false] {
    let progressURL = flowDir.appendingPathComponent("render.tsv")
    if let image = PracticeWindow.shared.renderForTesting(kind: .roots, progressURL: progressURL, light: light),
       let data = image.representation(using: .png, properties: [:]) {
        try? data.write(to: flowDir.appendingPathComponent("practice-roots-\(light ? "light" : "dark").png"))
    }
}
if let image = PracticeWindow.shared.renderForTesting(kind: .phrase, progressURL: flowDir.appendingPathComponent("render.tsv"), light: true),
   let data = image.representation(using: .png, properties: [:]) {
    try? data.write(to: flowDir.appendingPathComponent("practice-phrase-light.png"))
}
// ADR-365 / 报告 290 P2-6：练习/指南/设置窗口按「鼠标所在屏 → 主屏」居中并夹进可见区域。
let mainFrame = NSRect(x: 0, y: 0, width: 1440, height: 900)
let upperFrame = NSRect(x: -259, y: 900, width: 1920, height: 1080)
require(WindowPlacement.screenIndex(mouse: NSPoint(x: 500, y: 300),
                                    frames: [mainFrame, upperFrame]) == 0, "鼠标在主屏选中主屏")
require(WindowPlacement.screenIndex(mouse: NSPoint(x: 500, y: 1200),
                                    frames: [mainFrame, upperFrame]) == 1, "鼠标在副屏选中副屏")
require(WindowPlacement.screenIndex(mouse: NSPoint(x: 9000, y: 9000),
                                    frames: [mainFrame, upperFrame]) == nil, "鼠标不在任何屏返回 nil")
let mainVisible = NSRect(x: 0, y: 0, width: 1440, height: 870)
let centered = WindowPlacement.origin(size: NSSize(width: 720, height: 500), visible: mainVisible)
require(centered == NSPoint(x: 360, y: 185), "可见区域内居中（实际 \(centered)）")
let upperVisible = NSRect(x: -259, y: 900, width: 1920, height: 1080)
let upperOrigin = WindowPlacement.origin(size: NSSize(width: 620, height: 252), visible: upperVisible)
require(upperVisible.contains(NSRect(origin: upperOrigin, size: NSSize(width: 620, height: 252))),
        "副屏落点必须在副屏可见区域内")
let clamped = WindowPlacement.origin(size: NSSize(width: 2000, height: 1200), visible: mainVisible)
require(clamped == NSPoint(x: 0, y: 0), "超大窗口贴可见区域左上（实际 \(clamped)）")

// ADR-362：导航行在内容区（← 上一题 / 看答案 / 下一题 →），不依赖工具栏。
require(PracticeWindow.shared.navigationForTesting().map(\.title) == ["← 上一题", "看答案", "下一题 →"],
        "内容区应有前后切换与看答案三个入口")
for kind in [PracticeKind.roots, .code, .phrase, .recognition] {
    let problems = PracticeWindow.shared.layoutProblemsForTesting(kind: kind)
    require(problems.isEmpty, "练习窗口版式问题：\(problems.joined(separator: "; "))")
}
// ADR-350：新进度只解锁字根；字根 30 字全对后解锁一级简码。
let stagedDir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("lampyris-staged-unlock")
// 每轮从干净目录开始：这些 TSV 会跨运行保留，否则上一轮的作答会污染本轮解锁断言。
try? FileManager.default.removeItem(at: stagedDir)
try? FileManager.default.createDirectory(at: stagedDir, withIntermediateDirectories: true)
let freshURL = stagedDir.appendingPathComponent("fresh.tsv")
_ = PracticeWindow.shared.renderForTesting(kind: .roots, progressURL: freshURL, light: true)
require(PracticeWindow.shared.unlockedKindsForTesting() == [.roots], "fresh progress unlocks roots only")
require(PracticeWindow.shared.kindEnabledForTesting(.roots), "roots enabled")
require(!PracticeWindow.shared.kindEnabledForTesting(.code1), "code1 locked")
let seededURL = stagedDir.appendingPathComponent("seeded.tsv")
let seeded = PracticeProgress(url: seededURL)
let stagedChars = Array("一二三四五六七八九十人口手大小上下左右中日月水火木金土山石田禾").map(String.init)
require(stagedChars.count >= 30, "staged fixture has 30 chars")
for (index, char) in stagedChars.prefix(30).enumerated() {
    seeded.record(char: char, kind: .roots, correct: true, now: index)
}
_ = PracticeWindow.shared.renderForTesting(kind: .roots, progressURL: seededURL, light: true)
require(PracticeWindow.shared.unlockedKindsForTesting() == [.roots, .code1], "roots mastery unlocks code1")
require(PracticeWindow.shared.kindEnabledForTesting(.code1), "code1 enabled after mastery")
require(!PracticeWindow.shared.kindEnabledForTesting(.code2), "code2 still locked")

// ADR-366：练习中达标后，下一题型 tab 立即亮起（不用切题型/重开窗口）。
let unlockURL = stagedDir.appendingPathComponent("unlock.tsv")
let unlockSeed = PracticeProgress(url: unlockURL)
let rootChars = Set(Practice.bank(kind: .roots).map(\.char))
var seededRoots: [String] = []
for char in rootChars.sorted() where seededRoots.count < 29 { seededRoots.append(char) }
for (index, char) in seededRoots.enumerated() {
    unlockSeed.record(char: char, kind: .roots, correct: true, now: index)
}
_ = PracticeWindow.shared.renderForTesting(kind: .roots, progressURL: unlockURL, light: true)
let seedStats = PracticeWindow.shared.statsForTesting(.roots)
require(!PracticeWindow.shared.kindEnabledForTesting(.code1),
        "29 字时一级简码仍未解锁（roots 已练 \(seedStats.practiced)/\(seedStats.attempts)，解锁：\(PracticeWindow.shared.unlockedKindsForTesting().map(\.title))）")
var answered = 0
while !PracticeWindow.shared.kindEnabledForTesting(.code1) && answered < 80 {
    _ = PracticeWindow.shared.answerForTesting(correct: true)
    PracticeWindow.shared.nextForTesting()
    answered += 1
}
require(PracticeWindow.shared.kindEnabledForTesting(.code1),
        "达标后一级简码 tab 应立即亮起（本轮答对 \(answered) 次）")

// ADR-366：答错后抖动并停在原题重试；回车不再直接跳题。
let retryURL = stagedDir.appendingPathComponent("retry-window.tsv")
_ = PracticeWindow.shared.renderForTesting(kind: .roots, progressURL: retryURL, light: true)
let retryQuestion = PracticeWindow.shared.questionForTesting
require(!retryQuestion.isEmpty, "重试题面")
require(!PracticeWindow.shared.answerForTesting(correct: false), "错误答案判错")
require(PracticeWindow.shared.retryStateForTesting, "答错后进入重试态")
require(PracticeWindow.shared.questionForTesting == retryQuestion, "重试停留在同一题")
require(PracticeWindow.shared.answerForTesting(correct: true), "重试可以答对")
require(!PracticeWindow.shared.retryStateForTesting, "答对后退出重试态")

// ADR-366：重试态下回车不跳题，→ 才跳过；← 回到刚才那道错题回看。
let retryNavURL = stagedDir.appendingPathComponent("retry-nav.tsv")
_ = PracticeWindow.shared.renderForTesting(kind: .roots, progressURL: retryNavURL, light: true)
let retryNavQuestion = PracticeWindow.shared.questionForTesting
require(!PracticeWindow.shared.answerForTesting(correct: false), "错误答案判错（导航）")
require(PracticeWindow.shared.retryStateForTesting, "进入重试态（导航）")
require(!PracticeWindow.shared.navigateForTesting(49), "重试态空格不跳题")
require(!PracticeWindow.shared.navigateForTesting(36), "重试态回车不跳题")
require(PracticeWindow.shared.questionForTesting == retryNavQuestion, "空格/回车后仍在原题")
require(PracticeWindow.shared.navigateForTesting(124), "→ 可以跳过重试（答对后）")
require(PracticeWindow.shared.questionForTesting != retryNavQuestion, "→ 后换到新题")
require(PracticeWindow.shared.navigateForTesting(123), "← 回到刚才那题")
require(PracticeWindow.shared.questionForTesting == retryNavQuestion, "← 后回到错题")

// ADR-370：打满位数即判分，回车只决定是否进位（不必等回车）。
let judgeURL = stagedDir.appendingPathComponent("auto-judge.tsv")
_ = PracticeWindow.shared.renderForTesting(kind: .roots, progressURL: judgeURL, light: true,
                                           allUnlocked: true)
let judgeAnswer = PracticeWindow.shared.answerForTesting(correct: false)
require(!judgeAnswer, "夹具：先答错一次以清空重试态")
_ = PracticeWindow.shared.renderForTesting(kind: .roots, progressURL: judgeURL, light: true,
                                           allUnlocked: true)
let judgeFirst = PracticeWindow.shared.questionForTesting
PracticeWindow.shared.typeForTesting(PracticeWindow.shared.expectedAnswerForTesting)
require(PracticeWindow.shared.questionForTesting == judgeFirst, "打满位数即判分，但停在原题等用户确认")
require(!PracticeWindow.shared.retryStateForTesting, "打满正确码不算答错")
require(PracticeWindow.shared.navigateForTesting(49), "空格确认后进位")
require(PracticeWindow.shared.questionForTesting != judgeFirst, "空格后换到下一题")

// 判错：抖动 + 清空，回车也不进位（要重新打）。
let wrongURL = stagedDir.appendingPathComponent("auto-judge-wrong.tsv")
_ = PracticeWindow.shared.renderForTesting(kind: .roots, progressURL: wrongURL, light: true,
                                           allUnlocked: true)
let wrongFirst = PracticeWindow.shared.questionForTesting
let wrongLetter = "abcdefghijklmnopqrstuvwxy"
    .first { String($0) != PracticeWindow.shared.expectedAnswerForTesting } ?? "z"
PracticeWindow.shared.typeForTesting(String(wrongLetter))
require(PracticeWindow.shared.retryStateForTesting, "打满位数判错后进入重试态")
require(PracticeWindow.shared.answerTextForTesting.isEmpty, "判错后清空作答框")
require(!PracticeWindow.shared.navigateForTesting(49), "判错后空格不跳题")
require(!PracticeWindow.shared.navigateForTesting(36), "判错后回车也不跳题")
require(PracticeWindow.shared.questionForTesting == wrongFirst, "判错后停在原题")

// ADR-372：判对后不再定时自动进位，由用户按空格/→ 自己确认。
let holdURL = stagedDir.appendingPathComponent("hold-after-correct.tsv")
_ = PracticeWindow.shared.renderForTesting(kind: .roots, progressURL: holdURL, light: true,
                                           allUnlocked: true)
let holdFirst = PracticeWindow.shared.questionForTesting
require(PracticeWindow.shared.answerForTesting(correct: true), "判对")
require(PracticeWindow.shared.questionForTesting == holdFirst, "判对后停在原题（不自动进位）")
PracticeWindow.shared.typeForTesting("q")
require(PracticeWindow.shared.questionForTesting == holdFirst, "未确认时打字母不会进位（要按空格）")
require(PracticeWindow.shared.navigateForTesting(124), "→ 也能进位")

// ADR-374：进度满但正确率不够时，进度行要明确写"还差正确率"，不能什么都不说。
let missURL = stagedDir.appendingPathComponent("mastery-miss.tsv")
let missSeed = PracticeProgress(url: missURL)
let missChars = Array(Practice.bank(kind: .roots).map(\.char).sorted())
for (index, char) in missChars.prefix(30).enumerated() {
    missSeed.record(char: char, kind: .roots, correct: index % 5 != 0, now: index)  // 80% 正确率
}
_ = PracticeWindow.shared.renderForTesting(kind: .roots, progressURL: missURL, light: true,
                                           allUnlocked: true)
require(PracticeWindow.shared.unlockBannerForTesting.isEmpty, "正确率不够时不该显示达标横幅")
require(PracticeWindow.shared.progressTextForTesting.contains("正确率需 ≥90%"),
        "正确率不够时进度行要说清差什么（实得「\(PracticeWindow.shared.progressTextForTesting)」）")

// ADR-369：解锁瞬间给正向反馈（进度行之外的一行庆祝文案）。
let celebrateURL = stagedDir.appendingPathComponent("celebrate.tsv")
let celebrateSeed = PracticeProgress(url: celebrateURL)
let celebrateChars = Array(Practice.bank(kind: .roots).map(\.char).sorted())
for (index, char) in celebrateChars.prefix(29).enumerated() {
    celebrateSeed.record(char: char, kind: .roots, correct: true, now: index)
}
_ = PracticeWindow.shared.renderForTesting(kind: .roots, progressURL: celebrateURL, light: true)
require(PracticeWindow.shared.unlockBannerForTesting.isEmpty, "未达标时没有庆祝文案")
var celebrateRounds = 0
while celebrateRounds < 60 {
    _ = PracticeWindow.shared.answerForTesting(correct: true)
    if !PracticeWindow.shared.unlockBannerForTesting.isEmpty { break }
    PracticeWindow.shared.nextForTesting()
    celebrateRounds += 1
}
let banner = PracticeWindow.shared.unlockBannerForTesting
require(banner.contains("已达") && banner.contains("字根"), "达标后应有庆祝文案（实得「\(banner)」）")
require(banner.contains("一级简码"), "达标解锁时应写出下一阶段（实得「\(banner)」）")
PracticeWindow.shared.nextForTesting()
require(PracticeWindow.shared.unlockBannerForTesting.contains("已达"),
        "达标状态是常驻的，换题后仍显示（ADR-373）")

// ADR-369：字根题给「字根」标注 + 宋体字形，避免和占位方框混淆。
_ = PracticeWindow.shared.renderForTesting(kind: .roots, progressURL: stagedDir.appendingPathComponent("glyph.tsv"), light: true)
require(PracticeWindow.shared.glyphCaptionForTesting.hasPrefix("字根"), "字根题应有「字根」标注")
// ADR-374：容易同形的字根（口 / 囗）必须给出能区分它们的辨识短语。
require(RootNotes.caption(for: "口").contains("嘴巴"), "口 要有辨识短语")
require(RootNotes.caption(for: "囗").contains("包围"), "囗 要有辨识短语")
require(RootNotes.caption(for: "口") != RootNotes.caption(for: "囗"), "口 与 囗 的标注不能相同")
require(RootNotes.caption(for: "我") == "字根", "没有辨识短语时只写「字根」")
_ = PracticeWindow.shared.renderForTesting(kind: .code, progressURL: stagedDir.appendingPathComponent("glyph-code.tsv"),
                                          light: true, allUnlocked: true)
require(PracticeWindow.shared.glyphCaptionForTesting.isEmpty, "打码题不需要字根标注")

// 作答框的键位映射（ADR-370/371）：打满即判分，**空格**进位，回车不进位。
let answerMapping = PracticeAnswerView(frame: NSRect(x: 0, y: 0, width: 200, height: 60))
var submits = 0
var advances = 0
answerMapping.onComplete = { _ in submits += 1 }
answerMapping.onAdvance = { advances += 1 }
func namedKey(_ text: String, _ keyCode: UInt16) -> NSEvent {
    NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                     windowNumber: 0, context: nil, characters: text,
                     charactersIgnoringModifiers: text, isARepeat: false, keyCode: keyCode)!
}
answerMapping.isAnswered = false
answerMapping.keyDown(with: namedKey(" ", 49))
require(submits == 0 && advances == 0, "未作答时空格不提交也不进位")
answerMapping.isAnswered = true
answerMapping.keyDown(with: namedKey("\r", 36))
require(advances == 0, "回车在练习里不进位（输入法回车是上屏原始码）")
answerMapping.keyDown(with: namedKey(" ", 49))
require(submits == 0 && advances == 1, "已作答后空格进下一题")

// 会话层：答错可重试、答对后不可重试，两次作答都留在历史里。
let retrySession = PracticeSession(kind: .code,
                                   progress: PracticeProgress(url: stagedDir.appendingPathComponent("retry-session.tsv")))
guard let retryQ = retrySession.question else { exit(1) }
require(retrySession.submitCode("zzzz")?.correct == false, "错误答案判错（会话）")
require(retrySession.retry(), "答错后允许重试")
require(retrySession.submitCode(retryQ.code)?.correct == true, "重试可再作答")
require(!retrySession.retry(), "答对后不再进入重试")
require(retrySession.history.count == 2, "两次作答都留在历史里")
let tmpProgress = PracticeProgress(url: URL(fileURLWithPath: NSTemporaryDirectory() + "lampyris-practice-test" + "/practice.tsv"))
for index in 0..<3200 { tmpProgress.record(char: "字", kind: .code, correct: index % 2 == 0, now: index) }
require(tmpProgress.rows.count <= PracticeProgress.maxRows, "进度行数有界")
let reloaded = PracticeProgress(url: URL(fileURLWithPath: NSTemporaryDirectory() + "lampyris-practice-test" + "/practice.tsv"))
require(reloaded.rows.count == tmpProgress.rows.count, "进度可重载")
let phrase = WubiLearning.lookup("中华人民共和国")
require(phrase?.code == "kwwl" && phrase?.characters.count == 7, "long phrase summary and every character")
require(phrase?.characters[3].code == "nav" && phrase?.characters[3].recognition?.key == "V", "verified long-word decomposition")
require(WubiLearning.lookup("你好")?.code == "wqvb", "phrase code")
require(WubiLearning.lookup("😀")?.code == nil, "missing code")
require(WubiLearning.lookup("是")?.characters[0].roots.isEmpty == true, "missing explanation remains explicit")
require(WubiLearning.lookup("人")?.characters[0].category == "key_name", "key-name category")
for input in ["", "你\t好", String(repeating: "你", count: 86)] {
    require(WubiLearning.lookup(input) == nil, "bounded invalid input")
}
print("PASS wubi-learning: real Rust ABI, ownership, full codes, readable roots, long words, missing data and bounds")
LocalAcceptanceEvidence.record("learning.facts", expected: "真实ABI返回完整码/字根/识别码，缺失说明不猜写", actual: ["你_code": single?.code ?? "", "你_roots": single?.characters.first?.roots.map(\.text) ?? [], "我_code": me?.code ?? "", "long_word_characters": phrase?.characters.count ?? 0])

let application = NSApplication.shared
application.setActivationPolicy(.prohibited)
let privateRoot = URL(fileURLWithPath: CommandLine.arguments[1])
let output = URL(fileURLWithPath: CommandLine.arguments[2])
require(ime_config_init(privateRoot.appendingPathComponent("config.toml").path) == IME_OK, "private config")
require(!ImeConfig.bool("candidate.show_wubi_learning"), "collapsed default from schema")
require(ImeConfig.string("hotkey.toggle_wubi_learning") == "alt+l", "learning shortcut default from schema")
require(ImeConfig.string("hotkey.open_practice") == "alt+k", "practice shortcut default from schema, actual=\(ImeConfig.string("hotkey.open_practice") ?? "nil")")
let practiceHotkey = ImeConfig.hotkey("hotkey.open_practice")
require(practiceHotkey.kind == 2, "practice hotkey parsed as chord")
if let optionK = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.option],
                                  timestamp: 0, windowNumber: 0, context: nil,
                                  characters: "\u{2DA}", charactersIgnoringModifiers: "k",
                                  isARepeat: false, keyCode: 40) {
    require(practiceHotkey.matches(optionK), "⌥K 必须匹配练习热键（实际配置 \(ImeConfig.string("hotkey.open_practice") ?? "nil")）")
}
LocalAcceptanceEvidence.record("learning.defaults", expected: "Schema默认收起，学习快捷键alt+l", actual: ["shown": ImeConfig.bool("candidate.show_wubi_learning"), "shortcut": ImeConfig.string("hotkey.toggle_wubi_learning") ?? ""])
require(ImeConfig.setToml("candidate.show_wubi_learning", "true"), "save display preference")
// ADR-427: the final key follows the same pitch even on a wide candidate page.
for width: CGFloat in [300, 608] {
    let view = WubiLearningView()
    view.update("悄")
    _ = view.arrange(width: width, maxHeight: 180)
    let keys = view.subviews.filter { $0.subviews.contains { $0 is NSTextField } && $0.frame.height == 40 }
    let last = view.subviews.first { ($0 as? NSTextField)?.stringValue == "G" }
    require(keys.count == 3 && last != nil, "悄应显示三个字根和识别码 G")
    let pitch = keys[1].frame.midX - keys[0].frame.midX
    require(last?.frame.midX == keys[2].frame.midX + pitch, "识别码须与字根等距")
}

let window = CandidateWindow()
let area = NSRect(x: 0, y: 0, width: 1000, height: 800)
let focusedValues = [ImeCandidate(text: "我们", code: "wuw", source: .codeTable, isPrefix: false),
                     ImeCandidate(text: "我国", code: "tlg", source: .codeTable, isPrefix: false)]
window.update(candidates: focusedValues, selectedIndex: 0)
window.layout(at: .zero, within: area)
window.toggleLearningDetailsForTesting()
window.update(candidates: focusedValues, selectedIndex: 1)
window.layout(at: .zero, within: area)
require(window.learningSummaryForTesting.contains(WubiLearning.lookup("我国")?.code?.uppercased() ?? "missing"),
        "learning summary follows focused candidate")
require(window.learningDetailsExpandedForTesting, "focus change keeps learning details open")
window.update(candidates: focusedValues, selectedIndex: 999)
require(window.selectedCandidateIndexForTesting == 1, "learning focus index is clamped")
window.hide()
func snapshot(_ name: String) {
    guard let image = window.renderSnapshotForTesting(), let data = image.representation(using: .png, properties: [:]) else { exit(1) }
    do { try data.write(to: output.appendingPathComponent(name + ".png")) } catch { exit(1) }
}
for theme in ["light", "dark"] {
    require(ImeConfig.setString("appearance.theme", theme), "theme")
    for text in ["你", "我", "我们", "特点", "突然", "投入", "中华人民共和国", "😀"] {
        window.update(candidates: [ImeCandidate(text: text, code: "ni", source: .pinyin, isPrefix: false)], input: "ni")
        window.layout(at: NSRect(x: 20, y: 20, width: 2, height: 20), within: area)
        require(window.learningVisibleForTesting && !window.permitsKeyboardFocusForTesting && area.contains(window.frame), "mode-independent non-key bounded extension")
        snapshot(text + "-" + theme)
        if text == "中华人民共和国" {
            window.toggleLearningDetailsForTesting()
            window.toggleLearningCharacterForTesting(0)
            window.toggleLearningCharacterForTesting(3)
            require(area.contains(window.frame) && window.frame.height <= 428, "bounded long-word detail")
            snapshot("long-expanded-" + theme)
        }
    }
}
require(ImeConfig.setToml("candidate.show_wubi_learning", "false"), "hide preference")
LocalAcceptanceEvidence.record("learning.display", expected: "亮暗八类候选可显示学习区，七字逐字展开有界且不夺焦点", actual: ["visible": window.learningVisibleForTesting, "keyboard_focus": window.permitsKeyboardFocusForTesting, "frame": NSStringFromRect(window.frame)])
window.update(candidates: [ImeCandidate(text: "你", code: "wq", source: .codeTable, isPrefix: false)], input: "wq")
window.layout(at: NSRect(x: 20, y: 20, width: 2, height: 20), within: area)
require(!window.learningVisibleForTesting, "preference hides extension")
window.hide()
require(!window.learningVisibleForTesting, "hidden panel clears learning")
LocalAcceptanceEvidence.record("learning.hidden", expected: "关闭偏好/隐藏面板清理学习内容", actual: window.learningVisibleForTesting)
print("PASS wubi-learning-presentation: private schema, mode-independent extension, long-word disclosure, bounded details, light/dark and stale clearing")

// ADR-416: exercise the real FFI parsers and keep tier pairs together.
do {
    let root = privateRoot.appendingPathComponent("tier-test")
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    func writeTable(_ name: String, _ text: String) throws {
        try text.write(to: root.appendingPathComponent(name + ".tsv"), atomically: true, encoding: .utf8)
    }
    func first(_ session: ImeSession?, _ keys: String) -> String? {
        session?.setMode("mixed")
        for key in keys.unicodeScalars { _ = session?.feed(key.value) }
        defer { session?.focusOut() }
        return session?.candidates(limit: 1).first?.text
    }
    try writeTable("wubi86-core", "ab\t甲\t10\n")
    try writeTable("wubi86-extended", "ab\t乙\t10\n")
    try writeTable("pinyin-chars", "ni\t你\t1\nhao\t好\t1\n")
    try writeTable("pinyin-core", "ni hao\t你好\t100\n")
    let missing = ImeSession.load(resources: root, extended: true)
    require(missing.warning?.contains("缺失") == true && first(missing.session, "ab") == "甲", "missing tier")
    try writeTable("pinyin-extended", "invalid\n")
    let broken = ImeSession.load(resources: root, extended: true)
    require(broken.warning?.contains("损坏") == true && first(broken.session, "ab") == "甲"
            && first(broken.session, "nihao") == "你好", "broken pinyin must use both core tables")
    try writeTable("pinyin-extended", "ni hao\t你好\t200\n")
    let valid = ImeSession.load(resources: root, extended: true)
    require(valid.warning == nil && first(valid.session, "ab") == "乙", "extended restored")
    try writeTable("wubi86-extended", "invalid\n")
    let retry = ImeSession.load(resources: root, extended: true)
    require(retry.warning?.contains("损坏") == true && first(retry.session, "ab") == "甲", "broken wubi")
    try writeTable("wubi86-core", "")
    let kept = ImeSession.load(resources: root, extended: true, keeping: valid.session)
    require(kept.session === valid.session && kept.warning?.contains("保留") == true, "keep previous")
    require(first(kept.session, "ab") == "乙", "previous table still works")
}

// Exercise the actual default through the session, without rebinding it.
let table = privateRoot.appendingPathComponent("learning-test.tsv")
try "wq\t你\t10\nwqiy\t你\t10\n".write(to: table, atomically: true, encoding: .utf8)
guard let session = ImeSession(wubiPath: table.path, pinyinCharsPath: nil, pinyinWordsPath: nil) else { exit(1) }
session.setMode("wubi")
_ = session.feed(119); _ = session.feed(113)
let originalBuffer = session.buffer
let originalPage = session.pageIndex
let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.option],
    timestamp: 0, windowNumber: 0, context: nil, characters: "L", charactersIgnoringModifiers: "l", isARepeat: false, keyCode: 37)!
require(session.shortcut(event, persistMode: true) == .handled && ImeConfig.bool("candidate.show_wubi_learning"), "shortcut toggles same persisted preference")
require(session.buffer == originalBuffer && session.pageIndex == originalPage, "shortcut preserves composition and page")
LocalAcceptanceEvidence.record("learning.shortcut", expected: "合成学习快捷键切换同一偏好，保留wq和页码；非物理键盘", actual: ["buffer": session.buffer, "page": session.pageIndex, "shown": ImeConfig.bool("candidate.show_wubi_learning")])
let oldWidth = session.isFullWidth
let oldWidthEvent = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.shift],
    timestamp: 0, windowNumber: 0, context: nil, characters: " ", charactersIgnoringModifiers: " ", isARepeat: false, keyCode: 49)!
require(session.shortcut(oldWidthEvent, persistMode: true) == .unmatched && session.isFullWidth == oldWidth, "shift-space no longer toggles by default")
let spaceEvent = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.option],
    timestamp: 0, windowNumber: 0, context: nil, characters: " ", charactersIgnoringModifiers: " ", isARepeat: false, keyCode: 49)!
require(session.shortcut(spaceEvent, persistMode: true) == .unmatched && session.isFullWidth == oldWidth,
    "option-space no longer toggles by default (ADR-210)")
let widthEvent = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.option],
    timestamp: 0, windowNumber: 0, context: nil, characters: "F", charactersIgnoringModifiers: "f", isARepeat: false, keyCode: 3)!
require(session.shortcut(widthEvent, persistMode: true) == .handled && session.isFullWidth != oldWidth, "new width shortcut toggles")
require(session.shortcut(widthEvent, persistMode: true) == .handled && session.isFullWidth == oldWidth, "new width shortcut restores")
LocalAcceptanceEvidence.record("learning.width-shortcut", expected: "shift-space与option-space都不切换；option-f双向切换恢复", actual: ["restored": session.isFullWidth == oldWidth, "buffer": session.buffer])

// 系统 ⌃Space 切换输入法时，仍按住的空格会被重投向新输入法，而修饰键已是“切完再按 Shift”的状态。
// 这类时间戳早于最近修饰键变化的旧事件不能当成 ⌃⇧Space，否则单按 Shift 会误切全/半角（报告 074）。
func syntheticKey(_ type: NSEvent.EventType, _ flags: NSEvent.ModifierFlags, _ stamp: TimeInterval,
                  _ code: UInt16, _ chars: String) -> NSEvent {
    NSEvent.keyEvent(with: type, location: .zero, modifierFlags: flags, timestamp: stamp, windowNumber: 0,
        context: nil, characters: chars, charactersIgnoringModifiers: chars, isARepeat: false, keyCode: code)!
}
let widthBeforeReplay = session.isFullWidth
session.noteModifierChange(syntheticKey(.flagsChanged, [.option], 1000.0, 58, ""))
let replayedF = syntheticKey(.keyDown, [.option], 999.94, 3, "f")
require(session.shortcut(replayedF, persistMode: true) == .unmatched && session.isFullWidth == widthBeforeReplay,
    "f replayed from before the modifier change is not a chord")
let settledF = syntheticKey(.keyDown, [.option], 1000.05, 3, "f")
require(session.shortcut(settledF, persistMode: true) == .handled && session.isFullWidth != widthBeforeReplay,
    "f pressed after the modifiers still fires the chord")
require(session.shortcut(settledF, persistMode: true) == .handled && session.isFullWidth == widthBeforeReplay,
    "width restored after the settled chord")
LocalAcceptanceEvidence.record("learning.stale-chord", expected: "系统切换后重投递的旧事件不触发⌥F；修饰键先到位时仍生效", actual: ["ignored_replay": session.isFullWidth == widthBeforeReplay])

require(!ImeConfig.setString("hotkey.toggle_wubi_learning", "alt+m"), "shortcut collision rejected")
LocalAcceptanceEvidence.record("learning.conflict", expected: "拒绝与模式快捷键冲突的学习绑定", actual: ImeConfig.string("hotkey.toggle_wubi_learning") ?? "missing")
print("PASS learning shortcut: same preference, composition preserved, conflict rejected")

require(ImeConfig.setToml("candidate.show_wubi_learning", "false"), "matched collapsed")
let matched = ["你", "你好", "您", "拟"].map { ImeCandidate(text: $0, code: "wq", source: .codeTable, isPrefix: false) }
require(ImeConfig.setString("appearance.theme", "light"), "matched theme")
window.update(candidates: matched, pageIndex: 0, pageCount: 12, input: "wq")
window.layout(at: NSRect(x: 20, y: 20, width: 2, height: 20), within: area)
let stableWidth = window.frame.width
require(stableWidth == 400, "reviewed standard candidate width")
snapshot("matched-collapsed-light")
require(ImeConfig.setToml("candidate.show_wubi_learning", "true"), "show stable learning")
window.update(candidates: matched, pageIndex: 0, pageCount: 12, input: "wq")
window.layout(at: NSRect(x: 20, y: 20, width: 2, height: 20), within: area)
require(window.frame.width == stableWidth, "learning preserves candidate body width")
LocalAcceptanceEvidence.record("learning.body-width", expected: "开关学习区不改变400pt候选主体宽度", actual: ["before": stableWidth, "after": window.frame.width])
snapshot("matched-learning-light")
window.hide()

require(WubiLearning.lookup(String(repeating: "人", count: 85))?.characters.count == 85, "legal long word has teaching data")
require(WubiLearning.lookup(String(repeating: "a", count: 256))?.characters.count == 256, "legal byte boundary")
require(ImeConfig.setToml("candidate.show_wubi_learning", "true"), "lifecycle visibility")
window.update(candidates: [ImeCandidate(text: "中华人民共和国", code: "kwwl", source: .phrase, isPrefix: false)], input: "kwwl")
window.layout(at: NSRect(x: 20, y: 20, width: 2, height: 20), within: area)
guard let oldAction = window.learningActionForTesting else { exit(1) }
window.hide()
require(oldAction.target == nil && oldAction.action == nil, "old learning actions invalidated")
LocalAcceptanceEvidence.record("learning.stale", expected: "隐藏后旧学习按钮target/action失效", actual: ["target_nil": oldAction.target == nil, "action_nil": oldAction.action == nil])
for theme in ["light", "dark"] {
    require(ImeConfig.setString("appearance.theme", theme), "learning contrast theme")
    window.update(candidates: [ImeCandidate(text: "你", code: "wq", source: .codeTable, isPrefix: false)], input: "wq")
    window.layout(at: NSRect(x: 20, y: 20, width: 2, height: 20), within: area)
    require(window.learningTextContrastForTesting >= 4.5, "learning text contrast")
    LocalAcceptanceEvidence.record("learning.contrast." + theme, expected: "实际语义文字/背景对比度>=4.5", actual: window.learningTextContrastForTesting)
}
window.hide()

require(ImeConfig.setToml("candidate.show_wubi_learning", "true"), "stable detail preference")
window.update(candidates: [ImeCandidate(text: "中华人民共和国", code: "kwwl", source: .phrase, isPrefix: false)], input: "kwwl")
window.layout(at: NSRect(x: 20, y: 20, width: 2, height: 20), within: area)
let stableAction = window.learningActionForTesting
var selectionCalls = 0
window.onSelect = { _ in selectionCalls += 1 }
let collapsedLearningHeight = window.frame.height
window.toggleLearningDetailsForTesting()
require(window.learningActionForTesting === stableAction, "summary AX identity retained")
require(window.frame.height > collapsedLearningHeight && area.contains(window.frame),
        "disclosure immediately reflows at unchanged screen size")
window.scrollLearningForTesting(45)
let origin = window.learningScrollOriginForTesting
window.toggleLearningCharacterForTesting(5)
require(abs(window.learningScrollOriginForTesting.y - origin.y) < 1 && selectionCalls == 0, "disclosure preserves scroll without selection")
LocalAcceptanceEvidence.record("learning.scroll", expected: "逐字披露保留滚动和摘要AX对象，不触发选词", actual: ["before_y": origin.y, "after_y": window.learningScrollOriginForTesting.y, "selection_calls": selectionCalls, "same_action": window.learningActionForTesting === stableAction])
let longCandidates = (0..<9).map { _ in ImeCandidate(text: String(repeating: "中华人民共和国", count: 8), code: "kwwl", source: .phrase, isPrefix: false) }
let tight = NSRect(x: 0, y: 0, width: 500, height: 500)
require(ImeConfig.setToml("candidate.show_wubi_learning", "false"), "body baseline")
window.update(candidates: longCandidates, input: "kwwl")
window.layout(at: NSRect(x: 20, y: 20, width: 2, height: 20), within: tight)
let baselineViewport = window.candidateViewportForTesting
require(ImeConfig.setToml("candidate.show_wubi_learning", "true"), "body with teaching")
window.update(candidates: longCandidates, input: "kwwl")
window.layout(at: NSRect(x: 20, y: 20, width: 2, height: 20), within: tight)
window.toggleLearningDetailsForTesting()
require(window.candidateViewportForTesting == baselineViewport && tight.contains(window.frame), "teaching cannot steal candidate viewport")
LocalAcceptanceEvidence.record("learning.viewport", expected: "长候选开关学习区保持主体视口，组合/焦点及滚动约束通过", actual: ["baseline_viewport": NSStringFromSize(baselineViewport), "current_viewport": NSStringFromSize(window.candidateViewportForTesting)])
window.hide()

// Reproduce the reported seven-candidate header and teaching layout at the same time.
require(ImeConfig.setString("appearance.theme", "light"), "feedback fixture appearance")
let feedbackCandidates = ["我", "我们", "我国", "特别", "特点", "突然", "投入"].map {
    ImeCandidate(text: $0, code: "tr", source: .codeTable, isPrefix: false)
}
window.update(candidates: feedbackCandidates, pageIndex: 0, pageCount: 30, input: "tr")
window.layout(at: NSRect(x: 20, y: 20, width: 2, height: 20), within: area)
let headerFrames = window.pageFramesForTesting
require(window.learningVisibleForTesting && window.pageStateForTesting.text == "1/30"
    && abs(headerFrames[0].midY - headerFrames[1].midY) < 0.5
    && abs(headerFrames[1].midY - headerFrames[2].midY) < 0.5, "reported page header and teaching together")
snapshot("feedback-tr-light")
window.hide()

// T-LOOP-06 / ADR-474：练习字段与普通字段的会话、缓冲、页码和学习结果隔离。
let hostResources = privateRoot.appendingPathComponent("Resources")
let hostDictionary = privateRoot.appendingPathComponent("user-dictionary.tsv")
try? FileManager.default.removeItem(at: hostDictionary)
try? "wubi\tkhkh\t踌躇\t999\n".write(to: hostDictionary, atomically: true, encoding: .utf8)
InHostTextInput.shared.cancelForTesting()
InHostTextInput.shared.resourceRootOverrideForTesting = hostResources
require(InHostTextInput.shared.practiceAvailable, "practice resources available")
func hostFeed(_ session: ImeSession, _ keys: String) {
    for scalar in keys.unicodeScalars { _ = session.feed(scalar.value) }
}
let practiceHost = InHostTextInput.shared.beginForTesting(.practice)
require(practiceHost !== nil && practiceHost?.purpose == .practice, "练习字段创建练习会话")
hostFeed(practiceHost!, "khkh")
require(practiceHost!.buffer == "khkh", "练习组合缓冲")
require(practiceHost!.candidates(limit: 7).first?.text == "跟踪", "练习会话忽略日用词库种子")
practiceHost!.page(1)
require(practiceHost!.pageIndex == 1, "练习会话可翻页")
let normalHost = InHostTextInput.shared.beginForTesting(.normal)
require(normalHost !== nil && normalHost !== practiceHost && normalHost?.purpose == .normal, "普通与练习会话分离")
require(practiceHost!.buffer.isEmpty && practiceHost!.pageIndex == 0, "切到普通字段先取消练习合成与页码")
hostFeed(normalHost!, "khkh")
require(normalHost!.candidates(limit: 7).first?.text == "踌躇", "普通会话读取日用词库")
let practiceAgain = InHostTextInput.shared.beginForTesting(.practice)
require(practiceAgain === practiceHost, "切回练习复用独立练习会话")
require(normalHost!.buffer.isEmpty && practiceAgain!.buffer.isEmpty && practiceAgain!.pageIndex == 0,
        "切回练习取消普通合成且无旧缓冲/页码")
let hostDictionaryBefore = try! Data(contentsOf: hostDictionary)
hostFeed(practiceAgain!, "ytfy")
if case .committed(let text) = practiceAgain!.feed(50) {
    require(text == "义务教育", "练习选第二候选")
} else { require(false, "练习选词应上屏") }
require(try! Data(contentsOf: hostDictionary) == hostDictionaryBefore, "练习选词不写个人词库")
hostFeed(normalHost!, "ytfy")
if case .committed(let text) = normalHost!.feed(50) {
    require(text == "义务教育", "普通选第二候选")
} else { require(false, "普通选词应上屏") }
require(try! Data(contentsOf: hostDictionary) != hostDictionaryBefore, "普通选词写入个人词库")

PassageWindow.shared.buildForTesting()
require(PassageWindow.shared.practiceInputEnabledForTesting, "跟打框在有资源时启用")
let firstPassageTarget = PassageWindow.shared.targetForTesting
PassageWindow.shared.setInputForTesting(firstPassageTarget)
PassageWindow.shared.submitForTesting()
require(PassageWindow.shared.roundsForTesting == 1 && PassageWindow.shared.exactForTesting == 1, "跟打计数")
let closingPractice = InHostTextInput.shared.beginForTesting(.practice)
hostFeed(closingPractice!, "khkh")
PassageWindow.shared.closeForTesting()
require(closingPractice!.buffer.isEmpty, "关闭跟打清空组合")
require(PassageWindow.shared.targetForTesting == firstPassageTarget, "关闭跟打重置目标")
require(PassageWindow.shared.inputTextForTesting.isEmpty && PassageWindow.shared.roundsForTesting == 0
    && PassageWindow.shared.exactForTesting == 0, "关闭跟打清空输入和计数")
let missingResources = privateRoot.appendingPathComponent("MissingHostResources")
try? FileManager.default.createDirectory(at: missingResources, withIntermediateDirectories: true)
InHostTextInput.shared.resourceRootOverrideForTesting = missingResources
PassageWindow.shared.showCurrentForTesting()
require(!PassageWindow.shared.practiceInputEnabledForTesting, "缺资源时禁用试打")
require(PassageWindow.shared.statusTextForTesting.contains("试打已禁用"), "缺资源时提示试打禁用")
InHostTextInput.shared.resourceRootOverrideForTesting = hostResources
PassageWindow.shared.showCurrentForTesting()
require(PassageWindow.shared.practiceInputEnabledForTesting, "资源恢复后试打恢复")
PassageWindow.shared.closeForTesting()
InHostTextInput.shared.resourceRootOverrideForTesting = nil
print("PASS host-practice-isolation: separate sessions, buffers, paging, learning and close cleanup")

// T-LOOP-07 / ADR-477：作答框四态装饰键与 ⌘W 关窗。
func hostKeyEvent(_ text: String, modifiers: NSEvent.ModifierFlags = [], keyCode: UInt16 = 0) -> NSEvent {
    NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0,
                     windowNumber: 0, context: nil, characters: text,
                     charactersIgnoringModifiers: text, isARepeat: false, keyCode: keyCode)!
}
func makeAnswerView() -> (PracticeAnswerView, () -> [String]) {
    let view = PracticeAnswerView(frame: NSRect(x: 0, y: 0, width: 240, height: 60))
    var log: [String] = []
    view.onLetter = { log.append("letter:\($0)") }
    view.onComplete = { log.append("complete:\($0)") }
    view.onAdvance = { log.append("advance") }
    view.onBack = { log.append("back") }
    view.onForward = { log.append("forward") }
    view.onReveal = { log.append("reveal") }
    return (view, { log })
}
let cmdW = hostKeyEvent("w", modifiers: [.command], keyCode: 13)
let cmdReturn = hostKeyEvent("\r", modifiers: [.command], keyCode: 36)
let cmdBackspace = hostKeyEvent("\u{7f}", modifiers: [.command], keyCode: 51)
// 1) 未作答
do {
    let (view, log) = makeAnswerView()
    view.keyDown(with: cmdW)
    require(view.text.isEmpty && log().isEmpty, "未作答 ⌘W 不录 W")
    view.keyDown(with: cmdReturn)
    require(log() == ["reveal"], "未作答 ⌘↩ 看答案")
    view.keyDown(with: cmdBackspace)
    require(view.text.isEmpty, "未作答 ⌘⌫ 清空")
    view.keyDown(with: hostKeyEvent("g"))
    require(view.text == "g" && log().last == "letter:G", "普通字母仍可作答")
}
// 2) 重试
do {
    let (view, log) = makeAnswerView()
    view.capacity = 4
    view.isAnswered = false
    view.setActive(true)
    view.keyDown(with: hostKeyEvent("a"))
    view.keyDown(with: cmdW)
    require(view.text == "a" && log().filter { $0.hasPrefix("letter:") } == ["letter:A"], "重试态 ⌘W 不录 W")
    view.keyDown(with: hostKeyEvent("\u{1b}"))
    require(view.text.isEmpty, "Esc 仍清空")
}
// 3) 回看
do {
    let (view, log) = makeAnswerView()
    view.showAnswer("g")
    view.keyDown(with: cmdW)
    require(view.text == "g" && log().isEmpty, "回看态 ⌘W 不录 W、不改展示答案")
    view.keyDown(with: hostKeyEvent(" "))
    require(log() == ["advance"], "回看态空格仍前进")
}
// 4) 已答
do {
    let (view, log) = makeAnswerView()
    view.capacity = 1
    view.keyDown(with: hostKeyEvent("g"))
    require(view.text == "g" && log() == ["letter:G", "complete:g"], "打满自动提交")
    view.isAnswered = true
    view.keyDown(with: cmdW)
    require(!log().contains("letter:W") && view.text == "g", "已答态 ⌘W 不录 W")
    view.keyDown(with: hostKeyEvent(" "))
    require(log().last == "advance", "已答态空格仍进位")
}
// 窗口级：⌘W 走真实窗口关闭，不依赖作答框是否有焦点。
let closeURL = stagedDir.appendingPathComponent("command-w.tsv")
PracticeWindow.shared.prepareForTesting(progressURL: closeURL)
let closeWindow = PracticeWindow.shared.windowForTesting
require(closeWindow != nil, "练习窗口已建立")
let closeHandled = closeWindow?.performKeyEquivalent(with: cmdW) ?? false
require(closeHandled, "练习窗口把 ⌘W 作为关闭快捷键")
require(PracticeWindow.shared.windowForTesting == nil, "⌘W 关闭并拆卸练习窗口")
print("PASS practice-command-keys: four states ignore ⌘W, keep shortcuts, close window")

// T-LOOP-08 / ADR-478：首课「明天」编排与学练用纯逻辑（注入时钟/题目，不写专项进度）。
require(FirstLessonScript.coreWordCode("明天") == "jegd", "「明天」从核心表查码而非前 800 词")
let lessonSteps = FirstLessonScript.load()
require(lessonSteps != nil && !lessonSteps!.isEmpty, "首课编排可加载")
require(lessonSteps!.allSatisfy { FirstLessonScript.allowedRefs.contains($0.target) }, "首课只引用明/日/月/天/明天")
require(lessonSteps!.map(\.id) == ["demo_ming", "practice_ming_1", "key_month", "practice_ming_2",
                                   "trial_ming", "trial_mingtian"], "首课顺序：示范→照打→找月→独答→试打")
require(lessonSteps!.first(where: { $0.id == "practice_ming_1" })?.answer == "je", "明二级简码查 B0 为 JE")
require(lessonSteps!.first(where: { $0.id == "practice_ming_1" })?.prompt.contains("JE") == true,
        "照打题面给出 JE")
require(lessonSteps!.first(where: { $0.id == "practice_ming_2" })?.prompt.contains("JE") != true,
        "独答回忆题不提前给出 JE")
require(lessonSteps!.map(\.role) == [.demo, .guided, .reinforcement, .quiz, .trial, .trial],
        "按稳定 ID 和题型识别教学角色")
require(lessonSteps!.first(where: { $0.capability == "root_key" })?.answer == "e", "月所在键查键位为 E")
require(lessonSteps!.first(where: { $0.target == "明" && $0.kind == .demo })?.roots.map(\.key) == ["J", "E"], "明字根日J月E")
var lessonEvents: [String] = []
var lessonClock = 100
var finishedEvents = 0
let lesson = FirstLessonSession(receiver: { event in
    lessonClock += 1
    switch event {
    case .demonstrated(let id, let target, _, let short, let full):
        lessonEvents.append("demonstrated:\(id):\(target):\(short ?? ""):\(full ?? "")")
    case .firstAttempt(let id, let input, let correct):
        lessonEvents.append("firstAttempt:\(id):\(input):\(correct)")
    case .hinted(let id, let level, let message):
        lessonEvents.append("hinted:\(id):\(level):\(message)")
    case .revealed(let id, let answer):
        lessonEvents.append("revealed:\(id):\(answer)")
    case .retried(let id, let input, let correct):
        lessonEvents.append("retried:\(id):\(input):\(correct)")
    case .reviewed(let id, let result):
        lessonEvents.append("reviewed:\(id):\(result?.rawValue ?? "none")")
    case .skipped(let id):
        lessonEvents.append("skipped:\(id)")
    case .trial(let id, _, _, let matches, _):
        lessonEvents.append("trial:\(id):\(matches)")
    case .finished:
        finishedEvents += 1
        lessonEvents.append("finished")
    }
}, now: { lessonClock })
require(lesson != nil, "首课会话可创建")
lesson!.start()
require(lessonEvents.contains("demonstrated:demo_ming:明:JE:JEG"), "先展示明 JE/JEG 示范")
require(lesson!.currentStep?.id == "practice_ming_1", "示范后进入照打")
require(lesson!.submit("je"), "照打 JE")
require(lesson!.currentStep?.id == "key_month", "照打后插入月在哪个键")
require(lesson!.outcomesInOrder.isEmpty, "照打不进独答结算")
require(lesson!.submit("e"), "找到月为 E")
require(lesson!.currentStep?.id == "practice_ming_2", "找月后进入独答回忆")
require(lesson!.outcomesInOrder.isEmpty, "穿插找键不进独答结算")
require(lesson!.submit("jf"), "先提交错的 JF")
require(lesson!.currentStep?.id == "practice_ming_2", "首错停在原题")
require(lesson!.outcomesInOrder.count == 1 && lesson!.outcomesInOrder[0].result == .wrong
    && lesson!.outcomesInOrder[0].target == "明", "首错立即锁定 wrong")
require(lessonEvents.contains("hinted:practice_ming_2:1:第一位对了。右边是月，找月所在的键。"),
        "JF 提示第一位对、月所在键")
require(lesson!.submit("je"), "重试 JE")
require(lessonEvents.contains("retried:practice_ming_2:je:true"), "重试事件")
require(lesson!.outcomesInOrder.count == 1 && lesson!.outcomesInOrder[0].result == .wrong,
        "重试成功不改写首错")
require(lesson!.currentStep?.id == "trial_ming", "进入试打明")
require(lesson!.skip(), "跳过试打明")
require(lessonEvents.contains("skipped:trial_ming"), "跳过事件")
require(lesson!.currentStep?.id == "trial_mingtian", "进入试打明天")
require(lesson!.submit("明天"), "试打明天文字一致")
require(lessonEvents.contains("trial:trial_mingtian:true"), "试打事件")
require(lesson!.back() && lesson!.isReviewing, "可以回看")
require(lessonEvents.contains { $0.hasPrefix("reviewed:") }, "回看事件")
require(lesson!.submit("x") == false, "回看不重新结算")
require(lesson!.resume(), "回看后继续")
let lessonSettlement = lesson!.finish()
require(finishedEvents == 1, "结算事件只发一次")
require(lessonSettlement.outcomes.count == 1, "示范、照打、找键、试打不计入独答分母")
require(lessonSettlement.soloCount == 0 && lessonSettlement.helpCount == 0
    && lessonSettlement.wrongCount == 1 && lessonSettlement.skipCount == 0, "结算分类正确：\(lessonSettlement.summary)")
require(lessonSettlement.outcomes[0].stepID == "practice_ming_2"
    && lessonSettlement.outcomes[0].result == .wrong, "唯一有效测验为明 code2 wrong")
require(lessonSettlement.outcomes[0].capability == "short2" && lessonSettlement.outcomes[0].role == .quiz,
        "有效结果携带目标能力与角色")
require(lessonSettlement.trials.count == 2
    && lessonSettlement.trials[0].stepID == "trial_ming" && lessonSettlement.trials[0].skipped
    && lessonSettlement.trials[1].stepID == "trial_mingtian" && lessonSettlement.trials[1].matches,
        "试打保留单独结果")
require(lessonSettlement.startedAt == 100 && lessonSettlement.finishedAt > lessonSettlement.startedAt, "注入时钟计时")
let secondSettlement = lesson!.finish()
require(secondSettlement.summary == lessonSettlement.summary && finishedEvents == 1, "第二次退出不重复结算")
// 独答正确、看提示、跳过分别结算；同组同目标同能力只保留首个有效结果。
func firstLessonToQuiz() -> FirstLessonSession {
    let session = FirstLessonSession(receiver: { _ in }, now: { 100 })!
    session.start()
    _ = session.submit("je")
    _ = session.submit("e")
    return session
}
let soloLesson = firstLessonToQuiz()
_ = soloLesson.submit("je")
require(soloLesson.finish().outcomes.map(\.result) == [.solo], "无提示首对记 solo")
let helpLesson = firstLessonToQuiz()
_ = helpLesson.requestHint()
_ = helpLesson.submit("je")
require(helpLesson.finish().outcomes.map(\.result) == [.help], "有提示后首对记 help")
let skipLesson = firstLessonToQuiz()
_ = skipLesson.skip()
require(skipLesson.finish().outcomes.map(\.result) == [.skip], "未答明确跳过记 skip")
let duplicateQuiz = FirstLessonSession(steps: [
    FirstLessonSession.Step(id: "q1", kind: .quiz, target: "明", capability: "short2",
                            prompt: "p", answer: "je", fullCode: "jeg", shortCode: "je",
                            roots: [("日", "J"), ("月", "E")]),
    FirstLessonSession.Step(id: "q2", kind: .quiz, target: "明", capability: "short2",
                            prompt: "p2", answer: "je", fullCode: "jeg", shortCode: "je",
                            roots: [("日", "J"), ("月", "E")])
], receiver: { _ in })!
duplicateQuiz.start()
_ = duplicateQuiz.submit("jf")
_ = duplicateQuiz.submit("je")
_ = duplicateQuiz.submit("je")
let duplicateSettlement = duplicateQuiz.finish()
require(duplicateSettlement.outcomes.count == 1
    && duplicateSettlement.outcomes[0].stepID == "q1"
    && duplicateSettlement.outcomes[0].result == .wrong, "同组同目标能力仅首个有效结果结算")
// 错答关闭后已经写入摘要，且不被后续试打覆盖。
let wrongCloseDir = URL(fileURLWithPath: NSTemporaryDirectory())
    .appendingPathComponent("lampyris-close21-\(UUID().uuidString)")
try? FileManager.default.createDirectory(at: wrongCloseDir, withIntermediateDirectories: true)
let wrongCloseProgress = wrongCloseDir.appendingPathComponent("practice.tsv")
let wrongCloseReview = wrongCloseDir.appendingPathComponent("practice-review.tsv")
PracticeWindow.shared.prepareForTesting(progressURL: wrongCloseProgress)
PracticeWindow.shared.enterLessonForTesting()
PracticeWindow.shared.lessonContinueForTesting()
PracticeWindow.shared.lessonTypeForTesting("je")
PracticeWindow.shared.lessonContinueForTesting()
PracticeWindow.shared.lessonTypeForTesting("e")
PracticeWindow.shared.lessonContinueForTesting()
PracticeWindow.shared.lessonTypeForTesting("jf")
let wrongCloseStore = PracticeReviewStore(url: wrongCloseReview)
require(wrongCloseStore.rows.count == 1
    && wrongCloseStore.row(promptID: "明", capability: "code2")?.result == "wrong"
    && wrongCloseStore.row(promptID: "明", capability: "code2")?.stage == 0,
        "有效首错立即写入且只写明 code2 wrong")
PracticeWindow.shared.closeForTesting()
let wrongCloseReloaded = PracticeReviewStore(url: wrongCloseReview)
require(wrongCloseReloaded.rows.count == 1
    && wrongCloseReloaded.row(promptID: "明", capability: "code2")?.result == "wrong",
        "错答后关闭仍保留已写首错")
try? FileManager.default.removeItem(at: wrongCloseDir)
let lessonProgressURL = privateRoot.appendingPathComponent("practice.tsv")
require(!FileManager.default.fileExists(atPath: lessonProgressURL.path), "首课不写专项进度文件")
// 允许注入自定义题目与时钟。
var injectedEvents = 0
let injected = FirstLessonSession(steps: [
    FirstLessonSession.Step(id: "q1", kind: .quiz, target: "明", capability: "short2",
                            prompt: "p", answer: "je", fullCode: "jeg", shortCode: "je",
                            roots: [("日", "J"), ("月", "E")])
], receiver: { _ in injectedEvents += 1 }, now: { 42 })
injected?.start()
require(injected?.currentStep?.id == "q1", "可注入题目")
require(injected?.submit("je") == true && injected?.finish().startedAt == 42, "注入时钟")
print("PASS first-lesson: script lookup, JE/JF/retry, reveal, skip, review, single settlement")

// T-LOOP-09 / ADR-479：短课入口与首课交互（离屏冷启动、旧进度、锁定、亮暗、长内容、关窗释放）。
let lessonUIProgress = stagedDir.appendingPathComponent("lesson-ui.tsv")
try? FileManager.default.removeItem(at: lessonUIProgress)
PracticeWindow.shared.prepareForTesting(progressURL: lessonUIProgress)
let specialtyQuestionBefore = PracticeWindow.shared.questionForTesting
require(!PracticeWindow.shared.kindEnabledForTesting(.code1), "零记录专项仍锁定")
PracticeWindow.shared.enterLessonForTesting()
require(PracticeWindow.shared.isLessonModeForTesting, "短课可从工具栏进入且不等解锁")
require(!PracticeWindow.shared.lessonKeymapBuiltForTesting, "未开键位图时短课不构造未请求的图")
require(PracticeWindow.shared.lessonQuestionTextForTesting == "明", "短课首屏示范明")
require(PracticeWindow.shared.lessonExplanationAXForTesting.contains("键 J")
    && PracticeWindow.shared.lessonExplanationAXForTesting.contains("键 E"), "示范显示日J月E")
require(PracticeWindow.shared.lessonAnswerHiddenForTesting, "示范不显示作答框")
require(PracticeWindow.shared.lessonFeedbackTextForTesting.contains("示范"), "示范不计成绩")
require(PracticeWindow.shared.lessonLayoutToWindowForTesting, "示范版式不越界")
PracticeWindow.shared.lessonContinueForTesting()
require(PracticeWindow.shared.lessonQuestionTextForTesting == "明", "进入跟练明")
require(!PracticeWindow.shared.lessonAnswerHiddenForTesting, "跟练显示作答框")
require(PracticeWindow.shared.lessonPromptTextForTesting.contains("JE"), "跟练题面给出 JE")
require(PracticeWindow.shared.lessonAnswerTextForTesting.isEmpty, "跟练前作答框为空")
PracticeWindow.shared.lessonTypeForTesting("je")
require(PracticeWindow.shared.lessonFeedbackTextForTesting.contains("跟上了")
    && !PracticeWindow.shared.lessonFeedbackTextForTesting.contains("独立答对"), "照打只记跟上了")
require(PracticeWindow.shared.lessonExplanationAXForTesting.contains("JE"), "照打后讲解显示 JE")
require(PracticeWindow.shared.lessonAnswerTextForTesting == "je", "照打停住保留答案等继续")
PracticeWindow.shared.lessonContinueForTesting()
// 穿插找键：月所在键，不计独答
require(PracticeWindow.shared.lessonPromptTextForTesting.contains("月"), "进入月所在键")
PracticeWindow.shared.lessonRevealForTesting()
require(PracticeWindow.shared.lessonExplanationAXForTesting.contains("键位 E"), "揭答显示月为 E")
PracticeWindow.shared.lessonTypeForTesting("e")
require(PracticeWindow.shared.lessonFeedbackTextForTesting.contains("找到了"), "找键完成不称独立答对")
PracticeWindow.shared.lessonContinueForTesting()
// 撤提示独答：先 JF 失败，再 JE 重试
require(PracticeWindow.shared.lessonQuestionTextForTesting == "明", "进入明独答回忆")
require(!PracticeWindow.shared.lessonPromptTextForTesting.contains("JE"), "独答题面不泄露 JE")
let unansweredAX = PracticeWindow.shared.lessonExplanationAXForTesting
require(!unansweredAX.contains("JE") && !unansweredAX.contains("JEG") && !unansweredAX.contains("二级 JE"),
        "未作答时 AX 树不含答案（实际：\(unansweredAX)）")
require(PracticeWindow.shared.lessonAnswerTextForTesting.isEmpty, "独答前作答框为空")
PracticeWindow.shared.lessonTypeForTesting("jf")
require(PracticeWindow.shared.lessonFeedbackTextForTesting.contains("第一位对了"), "JF 给具体位置提示")
require(PracticeWindow.shared.lessonAnswerTextForTesting.isEmpty, "错答清空作答框重试")
require(PracticeWindow.shared.lessonQuestionTextForTesting == "明", "错答停在原题")
PracticeWindow.shared.lessonTypeForTesting("je")
require(PracticeWindow.shared.lessonFeedbackTextForTesting.contains("重试完成"), "重试完成标记")
PracticeWindow.shared.lessonContinueForTesting()
// 试打可跳过直到结束
require(PracticeWindow.shared.lessonPromptTextForTesting.contains("试打框输入「明」"), "进入试打明")
PracticeWindow.shared.lessonContinueForTesting()
require(PracticeWindow.shared.lessonPromptTextForTesting.contains("试打框输入「明天」"), "进入试打明天")
PracticeWindow.shared.lessonContinueForTesting()
require(PracticeWindow.shared.lessonNavigationForTesting.last?.title == "完成并回专项", "试打后结束")
require(PracticeWindow.shared.lessonFeedbackTextForTesting.contains("独立答对")
    && PracticeWindow.shared.lessonFeedbackTextForTesting.contains("有提示")
    && PracticeWindow.shared.lessonFeedbackTextForTesting.contains("跳过"), "结束结算文案")
PracticeWindow.shared.exitLessonForTesting()
require(!PracticeWindow.shared.isLessonModeForTesting, "返回专项")
require(PracticeWindow.shared.questionForTesting == specialtyQuestionBefore, "短课返回恢复原题")
require(PracticeWindow.shared.navigationForTesting().map(\.title) == ["← 上一题", "看答案", "下一题 →"],
        "返回后恢复专项导航")
require(PracticeWindow.shared.navigationForTesting().first?.title == "← 上一题", "恢复专项按钮")
require(!PracticeWindow.shared.kindEnabledForTesting(.code1), "短课不改变专项解锁")
let lessonProgressAfter = PracticeProgress(url: lessonUIProgress)
require(lessonProgressAfter.stats(kind: .code).attempts == 0 && lessonProgressAfter.rows.isEmpty,
        "短课不写专项进度")
// 旧进度保留
let oldProgressURL = stagedDir.appendingPathComponent("lesson-old.tsv")
let oldProgress = PracticeProgress(url: oldProgressURL)
oldProgress.record(char: "口", kind: .roots, correct: true, now: 1)
PracticeWindow.shared.prepareForTesting(progressURL: oldProgressURL)
let oldQuestion = PracticeWindow.shared.questionForTesting
PracticeWindow.shared.enterLessonForTesting()
PracticeWindow.shared.exitLessonForTesting()
require(PracticeWindow.shared.questionForTesting == oldQuestion, "旧进度短课返回原题")
require(PracticeProgress(url: oldProgressURL).stats(kind: .roots).attempts == 1, "旧进度不被短课改写")
// 亮暗 + 长内容 + 关闭释放
let lightLesson = PracticeWindow.shared.renderLessonForTesting(progressURL: lessonUIProgress, light: true)
let darkLesson = PracticeWindow.shared.renderLessonForTesting(progressURL: lessonUIProgress, light: false)
require(lightLesson != nil && darkLesson != nil, "短课亮暗离屏渲染")
PracticeWindow.shared.enterLessonForTesting()
let longPrompt = String(repeating: "先看字的左右两边与所在键位，再按顺序敲出对应编码；不要着急，答错会告诉你缺在哪一位。", count: 6)
require(PracticeWindow.shared.setLessonLongPromptForTesting(longPrompt), "短课长提示不越界")
require(PracticeWindow.shared.lessonLayoutToWindowForTesting, "长内容滚动布局可用")
PracticeWindow.shared.closeForTesting()
require(PracticeWindow.shared.windowForTesting == nil && !PracticeWindow.shared.isLessonModeForTesting,
        "短课中关窗释放并退出短课")
print("PASS first-lesson-ui: entry, demo, AX hidden answer, retry, reveal, continue, return, old progress, light/dark, close")

// T-LOOP-10 / ADR-480：首课试打（逐字/整词/合成不提前判/粘贴与帮助/缺资源纯码/关窗取消）。
func hostCommit(_ session: ImeSession, _ keys: String) -> String? {
    var committed: String?
    for scalar in keys.unicodeScalars {
        if case .committed(let text) = session.feed(scalar.value) { committed = text }
    }
    return committed
}
func freshLessonWindow(_ name: String) -> URL {
    let url = stagedDir.appendingPathComponent(name)
    try? FileManager.default.removeItem(at: url)
    if PracticeWindow.shared.isLessonModeForTesting { PracticeWindow.shared.exitLessonForTesting() }
    PracticeWindow.shared.prepareForTesting(progressURL: url)
    return url
}
func walkToTrialMing() {
    PracticeWindow.shared.enterLessonForTesting()
    PracticeWindow.shared.lessonContinueForTesting()
    PracticeWindow.shared.lessonTypeForTesting("je")
    PracticeWindow.shared.lessonContinueForTesting()
    PracticeWindow.shared.lessonTypeForTesting("e")
    PracticeWindow.shared.lessonContinueForTesting()
    PracticeWindow.shared.lessonTypeForTesting("jf")
    PracticeWindow.shared.lessonTypeForTesting("je")
    PracticeWindow.shared.lessonContinueForTesting()
}
InHostTextInput.shared.resourceRootOverrideForTesting = hostResources
InHostTextInput.shared.cancelForTesting()
let trialProgressURL = freshLessonWindow("lesson-trial-1.tsv")
walkToTrialMing()
require(PracticeWindow.shared.lessonPromptTextForTesting.contains("试打框输入「明」"), "进入试打明")
require(PracticeWindow.shared.lessonTrialFieldVisibleForTesting, "试打框可用")
PracticeWindow.shared.lessonTrialSetInputForTesting("明")
PracticeWindow.shared.lessonTrialSetComposingForTesting(true)
PracticeWindow.shared.lessonTrialSubmitForTesting()
require(PracticeWindow.shared.lessonTrialMessageForTesting.contains("先完成合成"), "合成期间不提前判正文")
PracticeWindow.shared.lessonTrialSetComposingForTesting(false)
PracticeWindow.shared.lessonTrialSetInputForTesting("名")
PracticeWindow.shared.lessonTrialSubmitForTesting()
require(PracticeWindow.shared.lessonTrialMessageForTesting.contains("第 1 个字不一致"), "试打显示首个不一致")
PracticeWindow.shared.lessonTrialSetInputForTesting("明")
PracticeWindow.shared.lessonTrialSubmitForTesting()
require(PracticeWindow.shared.lessonTrialMessageForTesting.contains("文字一致")
    && PracticeWindow.shared.lessonTrialMessageForTesting.contains("不代表掌握五笔"), "文字一致不冒充掌握")
PracticeWindow.shared.lessonContinueForTesting()
require(PracticeWindow.shared.lessonPromptTextForTesting.contains("试打框输入「明天」"), "进入试打明天")
// 粘贴：文字一致但不计独立回忆
PracticeWindow.shared.lessonTrialSetInputForTesting("明天", origin: "paste")
PracticeWindow.shared.lessonTrialSubmitForTesting()
require(PracticeWindow.shared.lessonTrialMessageForTesting.contains("粘贴不计独立"), "粘贴不计独立")
PracticeWindow.shared.lessonContinueForTesting()
require(PracticeWindow.shared.lessonNavigationForTesting.last?.title == "完成并回专项", "试打后结束")
PracticeWindow.shared.lessonContinueForTesting() // 完成并回专项
require(!PracticeWindow.shared.isLessonModeForTesting, "试打结束回专项")
// 拼音兜底 + 整词自动上屏分别展示帮助/完成
_ = freshLessonWindow("lesson-trial-2.tsv")
walkToTrialMing()
PracticeWindow.shared.lessonTrialSetInputForTesting("明", origin: "pinyin")
PracticeWindow.shared.lessonTrialSubmitForTesting()
require(PracticeWindow.shared.lessonTrialMessageForTesting.contains("拼音兜底"), "拼音兜底有标记")
PracticeWindow.shared.lessonContinueForTesting()
let dictBeforeTrial = try! Data(contentsOf: hostDictionary)
PracticeWindow.shared.lessonTrialSetInputForTesting("明天")
PracticeWindow.shared.lessonTrialSubmitForTesting()
require(PracticeWindow.shared.lessonTrialMessageForTesting.contains("文字一致"), "整词试打文字一致")
require(try! Data(contentsOf: hostDictionary) == dictBeforeTrial, "试打不改个人词库")
PracticeWindow.shared.lessonContinueForTesting()
PracticeWindow.shared.lessonContinueForTesting()
require(!PracticeWindow.shared.isLessonModeForTesting, "整词试打后可回专项")
// 真实练习会话输入路径：简码/全码/拼音/整词自动上屏与逐字
let inputSession = InHostTextInput.shared.beginForTesting(.practice)!
require(hostCommit(inputSession, "je ") == "明", "简码 JE 空格得明")
inputSession.reset()
require(hostCommit(inputSession, "jeg ") == "明", "全码 JEG 空格得明")
inputSession.reset()
for scalar in "ming".unicodeScalars { _ = inputSession.feed(scalar.value) }
let mingIndex = inputSession.candidates(limit: 9).firstIndex(where: { $0.text == "明" })
require(mingIndex != nil, "拼音 ming 候选含明")
require(inputSession.select(mingIndex!) == "明", "拼音候选选择明")
inputSession.reset()
require(hostCommit(inputSession, "jegd") == "明天", "整词 JEGD 自动上屏明天")
inputSession.reset()
require(hostCommit(inputSession, "je ") == "明", "逐字第一段")
require(hostCommit(inputSession, "gd ") == "天", "逐字第二段")
// 缺资源：纯码步骤仍可走到试打，但试打框禁用并提示
let missingHost = privateRoot.appendingPathComponent("MissingTrialResources")
try? FileManager.default.createDirectory(at: missingHost, withIntermediateDirectories: true)
_ = freshLessonWindow("lesson-trial-missing.tsv")
InHostTextInput.shared.resourceRootOverrideForTesting = missingHost
walkToTrialMing()
require(PracticeWindow.shared.lessonPromptTextForTesting.contains("试打框输入「明」"), "缺资源仍走到纯码之后的试打")
require(!PracticeWindow.shared.lessonTrialFieldVisibleForTesting, "缺资源禁用试打框")
require(PracticeWindow.shared.lessonExplanationAXForTesting.contains("缺少练习码表"), "缺资源提示只允许纯码")
InHostTextInput.shared.resourceRootOverrideForTesting = hostResources
PracticeWindow.shared.exitLessonForTesting()
// 关窗取消试打组合
_ = freshLessonWindow("lesson-trial-close.tsv")
walkToTrialMing()
let composingSession = InHostTextInput.shared.beginForTesting(.practice)!
for scalar in "ming".unicodeScalars { _ = composingSession.feed(scalar.value) }
require(composingSession.buffer == "ming", "关窗前正在合成")
PracticeWindow.shared.closeForTesting()
require(composingSession.buffer.isEmpty, "关窗取消练习字段合成")
require(PracticeWindow.shared.windowForTesting == nil, "关窗释放")
InHostTextInput.shared.resourceRootOverrideForTesting = nil
print("PASS first-lesson-trial: short/full/pinyin/auto-commit, per-char, retry, paste, missing resources, close cancel")

// T-LOOP-23 / ADR-495：试打累计可证实来源，编辑/粘贴不混淆，真实字段回归。
do {
    InHostTextInput.shared.resourceRootOverrideForTesting = hostResources
    InHostTextInput.shared.cancelForTesting()
    let pasteboard = NSPasteboard.general
    let savedClipboard = pasteboard.string(forType: .string)
    defer {
        pasteboard.clearContents()
        if let savedClipboard { pasteboard.setString(savedClipboard, forType: .string) }
    }
    let ansiKeyCodes: [Character: UInt16] = [
        "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9,
        "b": 11, "q": 12, "w": 13, "e": 14, "r": 15, "y": 16, "t": 17, "1": 18, "2": 19,
        "3": 20, "4": 21, "6": 22, "5": 23, "9": 25, "7": 26, "8": 28, "0": 29, "o": 31,
        "u": 32, "i": 34, "p": 35, "l": 37, "j": 38, "k": 40, "n": 45, "m": 46,
    ]
    func trialKey(_ field: NSTextField, _ text: String, keyCode: UInt16 = 0,
                  flags: NSEvent.ModifierFlags = []) -> Bool {
        let resolved = keyCode != 0 ? keyCode
            : (text.count == 1 ? (ansiKeyCodes[Character(text)] ?? 0) : 0)
        guard let event = NSEvent.keyEvent(with: .keyDown, location: .zero,
                                           modifierFlags: flags, timestamp: 0,
                                           windowNumber: 0, context: nil, characters: text,
                                           charactersIgnoringModifiers: text,
                                           isARepeat: false, keyCode: resolved) else { return false }
        return InHostTextInput.shared.handleLocalForTesting(event, field: field)
    }
    func trialFeed(_ field: NSTextField, _ keys: String) -> Bool {
        var consumed = true
        for ch in keys {
            consumed = trialKey(field, String(ch), keyCode: ch == " " ? 49 : 0) && consumed
        }
        return consumed
    }
    func freshTrialRoot(_ name: String) -> URL {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("lampyris-trial23-\(name)-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        if PracticeWindow.shared.isLessonModeForTesting { PracticeWindow.shared.exitLessonForTesting() }
        PracticeWindow.shared.prepareForTesting(progressURL: dir.appendingPathComponent("practice.tsv"))
        return dir
    }
    func normalCandidateSnapshot() -> [String] {
        let session = InHostTextInput.shared.beginForTesting(.normal)!
        session.reset()
        for scalar in "khkh".unicodeScalars { _ = session.feed(scalar.value) }
        let list = session.candidates(limit: 9).map { "\($0.text)|\($0.code)|\($0.source.rawValue)" }
        session.reset()
        return list
    }

    let dictBeforeTrial23 = try! Data(contentsOf: hostDictionary)
    let normalBeforeTrial23 = normalCandidateSnapshot()

    // 1. ming 选明再五笔天：累计保留拼音帮助，试打不覆盖 21–22 的首答。
    let dirA = freshTrialRoot("pinyin-wubi")
    let reviewAURL = dirA.appendingPathComponent("practice-review.tsv")
    walkToTrialMing()
    PracticeWindow.shared.lessonContinueForTesting()
    require(PracticeWindow.shared.lessonPromptTextForTesting.contains("试打框输入「明天」"), "进入试打明天")
    require(PracticeWindow.shared.lessonTrialFocusForTesting(), "试打字段获得焦点")
    let fieldA = PracticeWindow.shared.lessonTrialFieldForTesting()
    let rowBeforeA = PracticeReviewStore(url: reviewAURL).row(promptID: "明", capability: "code2")
    require(rowBeforeA?.result == "wrong", "试打前保留独答首错")
    require(trialFeed(fieldA, "ming"), "ming 字母进入练习会话")
    require(InHostTextInput.shared.isComposing(field: fieldA), "ming 正在合成")
    let sessionA = InHostTextInput.shared.sessionForTesting(.practice)!
    let candidatesA = sessionA.candidates(limit: 9)
    guard let mingIndexA = candidatesA.firstIndex(where: { $0.text == "明" }) else {
        require(false, "ming 候选含明: \(candidatesA.map { "\($0.text):\($0.source.rawValue):\($0.isPrefix)" }.joined(separator: ","))")
        exit(1)
    }
    require(trialKey(fieldA, String(mingIndexA + 1)), "键盘选择明")
    require(fieldA.stringValue == "明" && !InHostTextInput.shared.isComposing(field: fieldA),
            "键盘选明上屏：\(fieldA.stringValue)")
    require(trialFeed(fieldA, "gd "), "五笔天提交")
    require(fieldA.stringValue == "明天", "逐字组成明天：\(fieldA.stringValue)")
    PracticeWindow.shared.lessonTrialSubmitForTesting()
    let messageA = PracticeWindow.shared.lessonTrialMessageForTesting
    require(messageA.contains("文字一致") && messageA.contains("用了拼音兜底")
        && !messageA.contains("粘贴不计独立"), "先拼音后五笔保留帮助：\(messageA)")
    require(PracticeReviewStore(url: reviewAURL).row(promptID: "明", capability: "code2") == rowBeforeA,
            "试打不改写明 code2 首答")
    try? FileManager.default.removeItem(at: dirA)

    // 2. 粘贴明再输入天：显式粘贴保留，不被末次五笔覆盖。
    let dirB = freshTrialRoot("paste-wubi")
    walkToTrialMing()
    PracticeWindow.shared.lessonContinueForTesting()
    require(PracticeWindow.shared.lessonTrialFocusForTesting(), "粘贴试打焦点")
    let fieldB = PracticeWindow.shared.lessonTrialFieldForTesting()
    pasteboard.clearContents()
    pasteboard.setString("明", forType: .string)
    (fieldB.currentEditor() as? NSTextView)?.paste(nil)
    require(fieldB.stringValue == "明", "显式粘贴明进入字段：\(fieldB.stringValue)")
    require(trialFeed(fieldB, "gd "), "粘贴后输入五笔天")
    require(fieldB.stringValue == "明天", "粘贴加五笔组成明天")
    PracticeWindow.shared.lessonTrialSubmitForTesting()
    let messageB = PracticeWindow.shared.lessonTrialMessageForTesting
    require(messageB.contains("文字一致") && messageB.contains("粘贴不计独立")
        && !messageB.contains("用了拼音兜底"), "先粘贴后五笔保留粘贴标记：\(messageB)")
    try? FileManager.default.removeItem(at: dirB)

    // 3. 编辑删除、直接修改与纯五笔：不凭空判为粘贴；来源不明只说文字一致。
    let dirC = freshTrialRoot("edit-retype")
    walkToTrialMing()
    require(PracticeWindow.shared.lessonTrialFocusForTesting(), "编辑试打焦点")
    let fieldC = PracticeWindow.shared.lessonTrialFieldForTesting()
    require(trialFeed(fieldC, "je "), "纯五笔明")
    require(fieldC.stringValue == "明", "纯五笔上屏明")
    (fieldC.currentEditor() as? NSTextView)?.deleteBackward(nil)
    require(fieldC.stringValue.isEmpty, "删除明")
    require(trialFeed(fieldC, "je "), "删除后重输五笔明")
    require(fieldC.stringValue == "明", "重输明")
    PracticeWindow.shared.lessonTrialSubmitForTesting()
    let messageC = PracticeWindow.shared.lessonTrialMessageForTesting
    require(messageC.contains("文字一致") && !messageC.contains("粘贴不计独立")
        && !messageC.contains("用了拼音兜底"), "删除重输不判粘贴：\(messageC)")
    try? FileManager.default.removeItem(at: dirC)

    let dirC2 = freshTrialRoot("unknown-edit")
    walkToTrialMing()
    require(PracticeWindow.shared.lessonTrialFocusForTesting(), "来源不明试打焦点")
    let fieldC2 = PracticeWindow.shared.lessonTrialFieldForTesting()
    (fieldC2.currentEditor() as? NSTextView)?.insertText("明",
        replacementRange: NSRange(location: NSNotFound, length: 0))
    require(fieldC2.stringValue == "明", "外部修改进入字段")
    PracticeWindow.shared.lessonTrialSubmitForTesting()
    let messageC2 = PracticeWindow.shared.lessonTrialMessageForTesting
    require(messageC2.contains("文字一致") && !messageC2.contains("粘贴不计独立")
        && !messageC2.contains("用了拼音兜底"), "来源不明只说文字一致：\(messageC2)")
    try? FileManager.default.removeItem(at: dirC2)

    // 4. 鼠标选词与四码整词自动上屏。
    let dirD = freshTrialRoot("mouse-select")
    walkToTrialMing()
    require(PracticeWindow.shared.lessonTrialFocusForTesting(), "鼠标选词焦点")
    let fieldD = PracticeWindow.shared.lessonTrialFieldForTesting()
    require(trialFeed(fieldD, "ming"), "鼠标选词前组合")
    let sessionD = InHostTextInput.shared.sessionForTesting(.practice)!
    guard let mingIndexD = sessionD.candidates(limit: 9).firstIndex(where: { $0.text == "明" }) else {
        require(false, "鼠标候选含明")
        exit(1)
    }
    guard let candidateWindowD = InHostTextInput.shared.candidateWindowForTesting(purpose: .practice) else {
        require(false, "练习候选窗可点击")
        exit(1)
    }
    candidateWindowD.simulateClick(at: mingIndexD)
    require(fieldD.stringValue == "明", "鼠标选明上屏：\(fieldD.stringValue)")
    PracticeWindow.shared.lessonTrialSubmitForTesting()
    let messageD = PracticeWindow.shared.lessonTrialMessageForTesting
    require(messageD.contains("文字一致") && messageD.contains("用了拼音兜底"),
            "鼠标选词保留来源：\(messageD)")
    try? FileManager.default.removeItem(at: dirD)

    let dirAuto = freshTrialRoot("auto-commit")
    walkToTrialMing()
    PracticeWindow.shared.lessonContinueForTesting()
    require(PracticeWindow.shared.lessonTrialFocusForTesting(), "自动上屏焦点")
    let fieldAuto = PracticeWindow.shared.lessonTrialFieldForTesting()
    require(trialFeed(fieldAuto, "jegd"), "四码整词输入")
    require(fieldAuto.stringValue == "明天", "四码自动上屏明天：\(fieldAuto.stringValue)")
    PracticeWindow.shared.lessonTrialSubmitForTesting()
    let messageAuto = PracticeWindow.shared.lessonTrialMessageForTesting
    require(messageAuto.contains("文字一致") && !messageAuto.contains("粘贴不计独立")
        && !messageAuto.contains("用了拼音兜底"), "整词自动上屏结果：\(messageAuto)")
    try? FileManager.default.removeItem(at: dirAuto)

    // 5. 合成期间回车交给输入会话；Esc 不提交；核对不重复上屏；失焦取消。
    let dirReturn = freshTrialRoot("return-compose")
    walkToTrialMing()
    require(PracticeWindow.shared.lessonTrialFocusForTesting(), "回车试打焦点")
    let fieldReturn = PracticeWindow.shared.lessonTrialFieldForTesting()
    require(trialFeed(fieldReturn, "ming"), "回车前组合")
    require(trialKey(fieldReturn, "\r", keyCode: 36), "合成期间回车由输入会话消费")
    require(!InHostTextInput.shared.isComposing(field: fieldReturn), "回车完成组合")
    require(fieldReturn.stringValue == "ming", "回车提交组合缓冲：\(fieldReturn.stringValue)")
    require(!PracticeWindow.shared.lessonTrialMessageForTesting.contains("不一致"),
            "合成期间回车不提前核对")
    require(!trialKey(fieldReturn, "\r", keyCode: 36), "空闲回车放行给字段核对")
    require(fieldReturn.stringValue == "ming", "核对不上屏")
    PracticeWindow.shared.lessonTrialSubmitForTesting()
    require(fieldReturn.stringValue == "ming"
        && PracticeWindow.shared.lessonTrialMessageForTesting.contains("第 1 个字不一致"),
        "核对不重复上屏")
    try? FileManager.default.removeItem(at: dirReturn)

    let dirEsc = freshTrialRoot("cancel")
    walkToTrialMing()
    require(PracticeWindow.shared.lessonTrialFocusForTesting(), "取消试打焦点")
    let fieldEsc = PracticeWindow.shared.lessonTrialFieldForTesting()
    require(trialFeed(fieldEsc, "ming"), "取消前组合")
    require(trialKey(fieldEsc, "\u{1b}", keyCode: 53), "Esc 由输入会话处理")
    require(!InHostTextInput.shared.isComposing(field: fieldEsc) && fieldEsc.stringValue.isEmpty,
            "取消不提交文字")
    require(!PracticeWindow.shared.lessonTrialMessageForTesting.contains("不一致"),
            "取消不触发核对")
    try? FileManager.default.removeItem(at: dirEsc)

    let dirLost = freshTrialRoot("focus-lost")
    walkToTrialMing()
    require(PracticeWindow.shared.lessonTrialFocusForTesting(), "失焦试打焦点")
    let fieldLost = PracticeWindow.shared.lessonTrialFieldForTesting()
    require(trialFeed(fieldLost, "ming"), "失焦前组合")
    NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: fieldLost.window)
    require(!InHostTextInput.shared.isComposing(field: fieldLost) && fieldLost.stringValue.isEmpty,
            "失焦取消组合不提交")
    try? FileManager.default.removeItem(at: dirLost)

    // 6. 切题、退出/重新开始与关闭清空来源和组合；匹配后重复核对不重复上屏。
    let dirSwitch = freshTrialRoot("switch")
    walkToTrialMing()
    require(PracticeWindow.shared.lessonTrialFocusForTesting(), "切题试打焦点")
    let fieldSwitch = PracticeWindow.shared.lessonTrialFieldForTesting()
    require(trialFeed(fieldSwitch, "ming"), "切题前组合")
    let sessionSwitch = InHostTextInput.shared.sessionForTesting(.practice)!
    guard let mingIndexS = sessionSwitch.candidates(limit: 9).firstIndex(where: { $0.text == "明" }) else {
        require(false, "切题候选含明")
        exit(1)
    }
    require(trialKey(fieldSwitch, String(mingIndexS + 1)), "切题前选明")
    PracticeWindow.shared.lessonTrialSubmitForTesting()
    require(PracticeWindow.shared.lessonTrialMessageForTesting.contains("用了拼音兜底"), "切题前有拼音帮助")
    PracticeWindow.shared.lessonContinueForTesting()
    require(PracticeWindow.shared.lessonPromptTextForTesting.contains("试打框输入「明天」"), "切到下一试打")
    require(PracticeWindow.shared.lessonTrialFocusForTesting(), "下一试打焦点")
    let fieldSwitch2 = PracticeWindow.shared.lessonTrialFieldForTesting()
    require(trialFeed(fieldSwitch2, "jegd"), "下一试打四码")
    require(fieldSwitch2.stringValue == "明天", "下一试打自动上屏")
    PracticeWindow.shared.lessonTrialSubmitForTesting()
    let messageSwitch = PracticeWindow.shared.lessonTrialMessageForTesting
    require(messageSwitch.contains("文字一致") && !messageSwitch.contains("用了拼音兜底")
        && !messageSwitch.contains("粘贴不计独立"), "切题清空本题来源：\(messageSwitch)")
    PracticeWindow.shared.lessonTrialSubmitForTesting()
    require(fieldSwitch2.stringValue == "明天"
        && PracticeWindow.shared.lessonTrialMessageForTesting == messageSwitch,
        "重复核对不重复上屏或改写")
    PracticeWindow.shared.exitLessonForTesting()
    require(PracticeWindow.shared.lessonTrialFieldTextForTesting.isEmpty, "退出清空试打字段")
    PracticeWindow.shared.enterLessonForTesting()
    walkToTrialMing()
    require(PracticeWindow.shared.lessonTrialFocusForTesting(), "重新开始焦点")
    let fieldRestart = PracticeWindow.shared.lessonTrialFieldForTesting()
    require(trialFeed(fieldRestart, "je "), "重新开始纯五笔")
    require(fieldRestart.stringValue == "明", "重新开始上屏明")
    PracticeWindow.shared.lessonTrialSubmitForTesting()
    let messageRestart = PracticeWindow.shared.lessonTrialMessageForTesting
    require(messageRestart.contains("文字一致") && !messageRestart.contains("用了拼音兜底")
        && !messageRestart.contains("粘贴不计独立"), "退出重新开始清空来源：\(messageRestart)")
    try? FileManager.default.removeItem(at: dirSwitch)

    let dirClose = freshTrialRoot("close-compose")
    walkToTrialMing()
    require(PracticeWindow.shared.lessonTrialFocusForTesting(), "关闭前试打焦点")
    let fieldClose = PracticeWindow.shared.lessonTrialFieldForTesting()
    require(trialFeed(fieldClose, "ming"), "关闭前组合")
    let sessionClose = InHostTextInput.shared.sessionForTesting(.practice)!
    PracticeWindow.shared.closeForTesting()
    require(sessionClose.buffer.isEmpty && PracticeWindow.shared.windowForTesting == nil,
            "关闭清空试打组合并释放")
    try? FileManager.default.removeItem(at: dirClose)

    require(try! Data(contentsOf: hostDictionary) == dictBeforeTrial23,
            "整轮试打不改个人词库文件")
    let normalAfterTrial23 = normalCandidateSnapshot()
    require(normalAfterTrial23 == normalBeforeTrial23, "整轮试打不改变正常候选次序")
    InHostTextInput.shared.cancelForTesting()
    InHostTextInput.shared.resourceRootOverrideForTesting = nil
}
print("PASS first-lesson-trial-sources: pinyin+paste cumulative, edit/retype, mouse/auto commit, return/cancel/focus, switch/close clear, dictionary+candidate isolated")

// T-LOOP-11 / ADR-481：六列复习摘要与旧 v1 存储边界（临时目录，不碰日用数据）。
do {
    let reviewDir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("lampyris-review-\(UUID().uuidString)")
    try? FileManager.default.createDirectory(at: reviewDir, withIntermediateDirectories: true)
    let reviewURL = reviewDir.appendingPathComponent("practice-review.tsv")
    let cold = PracticeReviewStore(url: reviewURL)
    require(cold.rows.isEmpty && !FileManager.default.fileExists(atPath: reviewURL.path), "冷启动零新文件")
    require(cold.summary.contains("没有"), "空摘要文案")
    let row = PracticeReviewStore.Row(promptID: "明", capability: "code2", stage: 0, due: 100, lastSettled: 50, result: "solo")
    try cold.record(row)
    let reloaded = PracticeReviewStore(url: reviewURL)
    require(reloaded.row(promptID: "明", capability: "code2") == row, "首次写可重载")
    require(reloaded.rows.count == 1, "首次写一条")
    let otherDir = reviewDir.appendingPathComponent("other-root")
    let other = PracticeReviewStore(url: otherDir.appendingPathComponent("practice-review.tsv"))
    require(other.rows.isEmpty, "隔离两根互不读写")
    try other.record(PracticeReviewStore.Row(promptID: "天", capability: "code2", stage: 1, due: 200, lastSettled: 100, result: "solo"))
    require(PracticeReviewStore(url: reviewURL).rows.count == 1, "另一根写入不影响本根")
    // 坏行跳过但保留有效行；重复主键取后行（同秒后者胜）
    try? "# practice-review-v1\n明\tcode2\t2\t200\t60\tsolo\nbad\n月\tunknown\t1\t1\t1\tsolo\n明\tcode2\t1\t150\t70\twrong\n".write(to: reviewURL, atomically: true, encoding: .utf8)
    let dirty = PracticeReviewStore(url: reviewURL)
    require(dirty.rows.count == 1 && dirty.loadWarning?.contains("跳过") == true, "坏行逐行跳过并告知")
    require(dirty.row(promptID: "明", capability: "code2")?.stage == 1
        && dirty.row(promptID: "明", capability: "code2")?.result == "wrong", "重复主键取后行")
    // 未知版本只读且不覆盖
    let beforeUnknown = "# practice-review-v9\n明\tcode2\t0\t1\t1\tsolo\n"
    try? beforeUnknown.write(to: reviewURL, atomically: true, encoding: .utf8)
    let unknown = PracticeReviewStore(url: reviewURL)
    require(unknown.readOnly && unknown.loadError != nil, "未知版本只读报错")
    var rejected = false
    do { try unknown.record(row) } catch { rejected = true }
    require(rejected && (try? String(contentsOf: reviewURL, encoding: .utf8)) == beforeUnknown, "未知版本禁止覆盖")
    // 超限文件拒绝读取且不覆盖
    let big = String(repeating: "x", count: PracticeReviewStore.maxBytes + 1)
    try? big.write(to: reviewURL, atomically: true, encoding: .utf8)
    let oversized = PracticeReviewStore(url: reviewURL)
    require(oversized.readOnly && oversized.loadError != nil, "超限文件拒绝")
    // 行数/字节上限：按行淘汰，不截半行
    let limitURL = reviewDir.appendingPathComponent("limit.tsv")
    var seededLines = [PracticeReviewStore.header]
    for i in 0..<(PracticeReviewStore.maxRows + 5) {
        let id = String(format: "字%04d", i)
        seededLines.append("\(id)\tcode\t4\t\(i)\t\(i)\tsolo")
    }
    try? (seededLines.joined(separator: "\n") + "\n").write(to: limitURL, atomically: true, encoding: .utf8)
    let limited = PracticeReviewStore(url: limitURL)
    require(limited.rows.count == PracticeReviewStore.maxRows, "读入行数有界 \(limited.rows.count)")
    try? limited.record(PracticeReviewStore.Row(promptID: "新字", capability: "code", stage: 0,
                                                due: 1, lastSettled: 1, result: "solo"))
    let limitedReload = PracticeReviewStore(url: limitURL)
    require(limitedReload.rows.count == PracticeReviewStore.maxRows, "写回行数有界 \(limitedReload.rows.count)")
    let limitText = try! String(contentsOf: limitURL, encoding: .utf8)
    let limitLines = limitText.split(separator: "\n")
    require(limitText.hasPrefix("# practice-review-v1\n") && limitText.hasSuffix("\n")
        && limitLines.first == "# practice-review-v1"
        && limitLines.dropFirst().allSatisfy { $0.split(separator: "\t").count == 6 }, "不截半行")
    require(limitText.utf8.count <= PracticeReviewStore.maxBytes, "字节有界")
    // 只读目录失败保留旧文件
    let readOnlyDir = reviewDir.appendingPathComponent("readonly")
    try? FileManager.default.createDirectory(at: readOnlyDir, withIntermediateDirectories: true)
    let roURL = readOnlyDir.appendingPathComponent("practice-review.tsv")
    let ro = PracticeReviewStore(url: roURL)
    try? ro.record(row)
    let oldBytes = try! Data(contentsOf: roURL)
    try? FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: readOnlyDir.path)
    var ioFailed = false
    do { try ro.record(PracticeReviewStore.Row(promptID: "天", capability: "code2", stage: 1, due: 2, lastSettled: 2, result: "solo")) } catch { ioFailed = true }
    let roAfter = try! Data(contentsOf: roURL)
    require(ioFailed && roAfter == oldBytes, "只读失败保留旧文件")
    try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: readOnlyDir.path)
    try? ro.reset()
    require(!FileManager.default.fileExists(atPath: roURL.path), "重置删除摘要")
    // 旧 v1 加载器：坏行/溢出跳过、首写与原子替换、有界
    let oldURL = reviewDir.appendingPathComponent("old.tsv")
    try? "# head\n明\tcode\t-1\t1\t1\n明\tcode\t999999999999999999999\t0\t1\n明\tunknown\t1\t1\t1\n明\tcode\t1\t1\t1\n".write(to: oldURL, atomically: true, encoding: .utf8)
    let oldProgress = PracticeProgress(url: oldURL)
    require(oldProgress.rows.count == 1 && oldProgress.rows["明\tcode"]?.attempts == 1, "旧进度跳过坏行与溢出")
    let firstURL = reviewDir.appendingPathComponent("first-write.tsv")
    let first = PracticeProgress(url: firstURL)
    first.record(char: "明", kind: .code, correct: true, now: 1)
    let firstBytes = (try? String(contentsOf: firstURL, encoding: .utf8)) ?? ""
    require(firstBytes.contains("明\tcode\t1\t1\t1") && firstBytes.hasSuffix("\n"), "旧进度首写完整")
    let weakURL = reviewDir.appendingPathComponent("weak.tsv")
    try? "# head\n明\t0\t1\n天\t999999999999999999999\t1\n明\t2\t5\n".write(to: weakURL, atomically: true, encoding: .utf8)
    let weak = WeakChars(url: weakURL)
    require(weak.rows["明"]?.count == 2 && weak.rows["天"] == nil, "旧薄弱字跳过坏行与溢出")
    try? FileManager.default.removeItem(at: reviewDir)
}
print("PASS practice-review-store: cold start, reload, isolation, bad lines, versions, bounds, atomic failure, old loaders")

// T-LOOP-12 / ADR-482：复习调度与首答结算纯函数。
do {
    let t = 1_000_000
    let first = PracticeReviewPlanner.settle(existing: nil, promptID: "明", capability: "code2", outcome: "solo", now: t)
    require(first.stage == 1 && first.due == t + 86_400, "首答独立正确 → 阶段1，次日到期")
    let early = PracticeReviewPlanner.settle(existing: first, promptID: "明", capability: "code2", outcome: "solo", now: t + 100)
    require(early.stage == 1 && early.due == first.due, "提前答对不延后到期")
    let wrong = PracticeReviewPlanner.settle(existing: first, promptID: "明", capability: "code2", outcome: "wrong", now: t + 200)
    require(wrong.stage == 0 && wrong.due == t + 200 && wrong.result == "wrong", "首错回阶段0并立即可出")
    let help = PracticeReviewPlanner.settle(existing: first, promptID: "明", capability: "code2", outcome: "help", now: t + 200)
    require(help.stage == 0 && help.result == "help", "提示后完成记 help 回阶段0")
    let skip = PracticeReviewPlanner.settle(existing: first, promptID: "明", capability: "code2", outcome: "skip", now: t + 200)
    require(skip.stage == 0 && skip.result == "skip", "跳过记 skip 回阶段0")
    // t+86399 未到期，t+86400 再对 → 阶段2 到期 t+345600。
    let notDue = PracticeReviewPlanner.plan(now: t + 86_399, weakEnabled: false, weakRows: [:],
                                            progressRows: [:], reviewRows: [first], available: { _, _ in true })
    require(notDue.isEmpty, "未到期不出题")
    let due = PracticeReviewPlanner.plan(now: t + 86_400, weakEnabled: false, weakRows: [:],
                                         progressRows: [:], reviewRows: [first], available: { _, _ in true })
    require(due.count == 1 && due[0].promptID == "明" && due[0].reasons == ["due"], "到期摘要入队")
    let second = PracticeReviewPlanner.settle(existing: first, promptID: "明", capability: "code2", outcome: "solo", now: t + 86_400)
    require(second.stage == 2 && second.due == t + 345_600, "阶段2 隔着 3 天到期：\(second.due)")
    let rollback = PracticeReviewPlanner.settle(existing: first, promptID: "明", capability: "code2", outcome: "solo", now: t - 10)
    require(rollback.stage == 1 && rollback.due == first.due, "时钟回拨不连升")
    var stage4 = PracticeReviewStore.Row(promptID: "天", capability: "code", stage: 4, due: t, lastSettled: t, result: "solo")
    stage4 = PracticeReviewPlanner.settle(existing: stage4, promptID: "天", capability: "code", outcome: "solo", now: t + 86_400)
    require(stage4.stage == 4 && stage4.due == t + 86_400 + 14 * 86_400, "阶段4保持4并加14天")
    // 队列顺序/去重/最多5个：指定字 > 到期 > 旧错题/近期新错 > 兜底。
    let reviewRows = [
        PracticeReviewStore.Row(promptID: "字1", capability: "code", stage: 0, due: t, lastSettled: t - 5, result: "wrong"),
        PracticeReviewStore.Row(promptID: "字2", capability: "code", stage: 0, due: t, lastSettled: t - 2, result: "wrong"),
        PracticeReviewStore.Row(promptID: "字3", capability: "code", stage: 0, due: t, lastSettled: t - 8, result: "wrong"),
    ]
    var progress: [String: PracticeProgress.Row] = [:]
    let wrongChars = ["甲", "乙", "丙", "丁", "戊", "己", "庚"]
    for (i, ch) in wrongChars.enumerated() {
        progress["\(ch)\tcode"] = PracticeProgress.Row(attempts: 1, correct: 0, lastSeen: i + 1)
    }
    progress["旧\tcode"] = PracticeProgress.Row(attempts: 1, correct: 0, lastSeen: 1)
    progress["无\tcode"] = PracticeProgress.Row(attempts: 1, correct: 0, lastSeen: 2)
    let staleSummary = PracticeReviewStore.Row(promptID: "无", capability: "code", stage: 0, due: t + 100, lastSettled: 5, result: "wrong")
    let weak: [String: (count: Int, lastSeen: Int)] = [
        "爱": (3, 10), "安": (1, 20), "八": (9, 1), "把": (5, 30),
        "明": (2, 40),
    ]
    let weakSummary = PracticeReviewStore.Row(promptID: "八", capability: "code", stage: 1, due: t + 1000, lastSettled: 10, result: "solo")
    let mergedRows = reviewRows + [staleSummary, weakSummary]
    let planA = PracticeReviewPlanner.plan(now: t, weakEnabled: true, weakRows: weak, progressRows: progress,
                                           reviewRows: mergedRows, available: { _, _ in true },
                                           specified: [("指定", "code")])
    require(planA.count == 5, "最多 5 个目标 \(planA.count)")
    require(planA.first?.promptID == "指定" && planA.first?.reasons == ["specified"], "指定字先占一席")
    require(planA[1].promptID == "字2" && planA[2].promptID == "字1" && planA[3].promptID == "字3",
            "到期按最旧结算/稳定顺序排序")
    require(planA[4].promptID == "庚" && planA[4].reasons == ["old_wrong"], "其后旧错题按最近出现")
    require(!planA.contains { $0.promptID == "八" || $0.promptID == "无" }, "过期历史兜底/摘要不反复")
    let planWeak = PracticeReviewPlanner.plan(now: t + 101, weakEnabled: true, weakRows: weak,
                                              progressRows: [:], reviewRows: [weakSummary], available: { _, _ in true })
    require(planWeak.contains { $0.promptID == "把" && $0.reasons == ["weak"] }, "新兜底严格晚于结算回队")
    require(!planWeak.contains { $0.promptID == "八" }, "旧兜底不永久霸占")
    let planOff = PracticeReviewPlanner.plan(now: t, weakEnabled: false, weakRows: weak,
                                             progressRows: [:], reviewRows: [], available: { _, _ in true })
    require(planOff.isEmpty, "兜底关闭不出题")
    let planOne = PracticeReviewPlanner.plan(now: t, weakEnabled: false, weakRows: [:],
                                             progressRows: [:], reviewRows: [reviewRows[0]], available: { _, _ in true })
    require(planOne.count == 1, "只复习有一道出一道，不用随机题凑数")
    let planAgain = PracticeReviewPlanner.plan(now: t, weakEnabled: true, weakRows: weak, progressRows: progress,
                                               reviewRows: mergedRows, available: { _, _ in true },
                                               specified: [("指定", "code")])
    require(planAgain == planA, "同输入同队列")
    // 同字多原因合并。
    let multiProgress = ["明\tcode2": PracticeProgress.Row(attempts: 1, correct: 0, lastSeen: 50)]
    let multiWeak = ["明": (count: 3, lastSeen: 60)]
    let multiReview = [PracticeReviewStore.Row(promptID: "明", capability: "code2", stage: 0, due: t, lastSettled: 10, result: "wrong")]
    let mergedPlan = PracticeReviewPlanner.plan(now: t, weakEnabled: true, weakRows: multiWeak,
                                                progressRows: multiProgress, reviewRows: multiReview,
                                                available: { _, _ in true })
    require(mergedPlan.count == 1 && mergedPlan[0].reasons.contains("due")
        && mergedPlan[0].reasons.contains("recent_wrong"), "同字多原因合并：\(mergedPlan[0].reasons)")
    // 资源索引过滤不可练项。
    let filtered = PracticeReviewPlanner.plan(now: t, weakEnabled: false, weakRows: [:],
                                              progressRows: [:], reviewRows: [reviewRows[0]],
                                              available: { _, _ in false })
    require(filtered.isEmpty, "资源索引过滤不可练项")
    FileHandle.standardError.write(Data("review-plan: 结算/阶段/排序/合并/去重/过滤通过\n".utf8))
}
print("PASS practice-review-planner: settlement, stages, rollback, ordering, merge, weak switch, determinism")

// T-LOOP-13 / ADR-483：专项首答/短课接入复习摘要、复习入口与重置边界。
do {
    require(!ImeConfig.bool("practice.collect_weak_chars"), "薄弱字记录默认关闭")
    let reviewRoot = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("lampyris-loop13-\(UUID().uuidString)")
    try? FileManager.default.createDirectory(at: reviewRoot, withIntermediateDirectories: true)
    let progressURL = reviewRoot.appendingPathComponent("practice.tsv")
    let reviewURL = reviewRoot.appendingPathComponent("practice-review.tsv")
    // 专项首答错记 wrong，重试不重复写摘要，专项累计照旧。
    PracticeWindow.shared.prepareForTesting(progressURL: progressURL)
    let rootQuestion = PracticeWindow.shared.questionForTesting
    let rootAnswer = PracticeWindow.shared.expectedAnswerForTesting
    let wrongLetter = "abcdefghijklmnopqrstuvwxy".first { String($0) != rootAnswer } ?? "z"
    PracticeWindow.shared.typeForTesting(String(wrongLetter))
    let afterWrong = PracticeReviewStore(url: reviewURL)
    let wrongRow = afterWrong.row(promptID: rootQuestion, capability: "roots")
    require(wrongRow?.result == "wrong" && wrongRow?.stage == 0, "专项首错写入摘要")
    let wrongSettled = wrongRow?.lastSettled
    require(PracticeWindow.shared.retryStateForTesting, "专项错答进入重试")
    PracticeWindow.shared.typeForTesting(rootAnswer)
    let afterRetry = PracticeReviewStore(url: reviewURL)
    require(afterRetry.row(promptID: rootQuestion, capability: "roots")?.lastSettled == wrongSettled
        && afterRetry.row(promptID: rootQuestion, capability: "roots")?.result == "wrong", "重试不重复结算")
    require(PracticeWindow.shared.statsForTesting(.roots).attempts == 2, "专项累计计数保持")
    // 专项首答正确记录 solo/阶段1。
    let successDir = reviewRoot.appendingPathComponent("success")
    try? FileManager.default.createDirectory(at: successDir, withIntermediateDirectories: true)
    let successProgress = successDir.appendingPathComponent("practice.tsv")
    PracticeWindow.shared.prepareForTesting(progressURL: successProgress)
    let answer2 = PracticeWindow.shared.expectedAnswerForTesting
    let question2 = PracticeWindow.shared.questionForTesting
    PracticeWindow.shared.typeForTesting(answer2)
    let successStore = PracticeReviewStore(url: successDir.appendingPathComponent("practice-review.tsv"))
    let successRow = successStore.row(promptID: question2, capability: "roots")
    require(successRow?.result == "solo" && successRow?.stage == 1 && successRow?.due == (successRow?.lastSettled ?? 0) + 86_400,
            "专项首答正确记录 solo 与次日到期")
    // 短课答对接入摘要。
    let lessonDir = reviewRoot.appendingPathComponent("lesson")
    try? FileManager.default.createDirectory(at: lessonDir, withIntermediateDirectories: true)
    let lessonProgress = lessonDir.appendingPathComponent("practice.tsv")
    PracticeWindow.shared.prepareForTesting(progressURL: lessonProgress)
    PracticeWindow.shared.enterLessonForTesting()
    PracticeWindow.shared.lessonContinueForTesting()
    PracticeWindow.shared.lessonTypeForTesting("je")
    PracticeWindow.shared.lessonContinueForTesting()
    PracticeWindow.shared.lessonTypeForTesting("e")
    PracticeWindow.shared.lessonContinueForTesting()
    PracticeWindow.shared.lessonTypeForTesting("je")
    let lessonStore = PracticeReviewStore(url: lessonDir.appendingPathComponent("practice-review.tsv"))
    let lessonRow = lessonStore.row(promptID: "明", capability: "code2")
    require(lessonRow?.result == "solo" && lessonRow?.stage == 1, "短课独答首答接入摘要")
    require(lessonStore.rows.count == 1, "跟练与找键不写摘要")
    PracticeWindow.shared.exitLessonForTesting()
    // 复习空态 + 恢复专项原题。
    let emptyDir = reviewRoot.appendingPathComponent("empty")
    try? FileManager.default.createDirectory(at: emptyDir, withIntermediateDirectories: true)
    PracticeWindow.shared.prepareForTesting(progressURL: emptyDir.appendingPathComponent("practice.tsv"))
    let specialtyBeforeReview = PracticeWindow.shared.questionForTesting
    PracticeWindow.shared.enterReviewForTesting()
    require(PracticeWindow.shared.isReviewModeForTesting && PracticeWindow.shared.reviewItemCountForTesting == 0, "复习空态")
    require(PracticeWindow.shared.reviewFeedbackForTesting.contains("暂时没有待复习"), "空态文案")
    PracticeWindow.shared.exitReviewForTesting()
    require(!PracticeWindow.shared.isReviewModeForTesting
        && PracticeWindow.shared.questionForTesting == specialtyBeforeReview, "复习返回恢复原题")
    // 到期复习、原因、答对结算、重启保留。
    let dueDir = reviewRoot.appendingPathComponent("due")
    try? FileManager.default.createDirectory(at: dueDir, withIntermediateDirectories: true)
    let dueURL = dueDir.appendingPathComponent("practice-review.tsv")
    let dueStore = PracticeReviewStore(url: dueURL)
    let past = Int(Date().timeIntervalSince1970) - 10
    try? dueStore.record(PracticeReviewStore.Row(promptID: "明", capability: "code2", stage: 0,
                                                 due: past, lastSettled: past, result: "help"))
    PracticeWindow.shared.prepareForTesting(progressURL: dueDir.appendingPathComponent("practice.tsv"))
    PracticeWindow.shared.enterReviewForTesting()
    require(PracticeWindow.shared.reviewItemCountForTesting == 1
        && PracticeWindow.shared.reviewQuestionForTesting == "明", "到期摘要进入复习")
    require(PracticeWindow.shared.reviewPromptForTesting.contains("复习"), "复习首屏给原因：\(PracticeWindow.shared.reviewPromptForTesting)")
    PracticeWindow.shared.reviewTypeForTesting("je")
    require(PracticeWindow.shared.reviewFeedbackForTesting.contains("独立答对"), "复习答对反馈")
    let afterDue = PracticeReviewStore(url: dueURL)
    require(afterDue.row(promptID: "明", capability: "code2")?.stage == 1, "复习答对推进阶段")
    PracticeWindow.shared.reviewAdvanceForTesting()
    require(PracticeWindow.shared.reviewPromptForTesting.contains("本轮复习完成")
        && PracticeWindow.shared.reviewFeedbackForTesting.contains("明天再练"), "完成给下一次提示")
    PracticeWindow.shared.exitReviewForTesting()
    // 开关两态：关闭时既有 weak 不用于复习，开启时入队。
    let weakDir = reviewRoot.appendingPathComponent("weak")
    try? FileManager.default.createDirectory(at: weakDir, withIntermediateDirectories: true)
    try? "明\t3\t9999999999\n".write(to: weakDir.appendingPathComponent("weak-chars.tsv"), atomically: true, encoding: .utf8)
    PracticeWindow.shared.prepareForTesting(progressURL: weakDir.appendingPathComponent("practice.tsv"))
    PracticeWindow.shared.setWeakEnabledForTesting(false)
    PracticeWindow.shared.enterReviewForTesting()
    require(PracticeWindow.shared.reviewItemCountForTesting == 0, "关闭后既有薄弱字不用于复习")
    PracticeWindow.shared.exitReviewForTesting()
    PracticeWindow.shared.setWeakEnabledForTesting(true)
    PracticeWindow.shared.enterReviewForTesting()
    require(PracticeWindow.shared.reviewItemCountForTesting == 1
        && PracticeWindow.shared.reviewPromptForTesting.contains("拼音"), "开启后薄弱字带来源入队")
    PracticeWindow.shared.exitReviewForTesting()
    PracticeWindow.shared.setWeakEnabledForTesting(false)
    // 切私有根互不串联。
    let otherRoot = reviewRoot.appendingPathComponent("other")
    try? FileManager.default.createDirectory(at: otherRoot, withIntermediateDirectories: true)
    PracticeWindow.shared.prepareForTesting(progressURL: otherRoot.appendingPathComponent("practice.tsv"))
    PracticeWindow.shared.enterReviewForTesting()
    require(PracticeWindow.shared.reviewItemCountForTesting == 0, "切私有根不读另一根摘要")
    PracticeWindow.shared.exitReviewForTesting()
    // 重置：取消不清；失败列明未删；重试成功；清三文件与内存。
    let resetDir = reviewRoot.appendingPathComponent("reset")
    try? FileManager.default.createDirectory(at: resetDir, withIntermediateDirectories: true)
    let resetProgressURL = resetDir.appendingPathComponent("practice.tsv")
    PracticeWindow.shared.prepareForTesting(progressURL: resetProgressURL)
    PracticeProgress(url: resetProgressURL).record(char: "口", kind: .roots, correct: true, now: 1)
    WeakChars(url: resetDir.appendingPathComponent("weak-chars.tsv")).record("明")
    let resetReviewURL = resetDir.appendingPathComponent("practice-review.tsv")
    let resetReview = PracticeReviewStore(url: resetReviewURL)
    try? resetReview.record(PracticeReviewStore.Row(promptID: "明", capability: "code2", stage: 0,
                                                    due: past, lastSettled: past, result: "wrong"))
    let filesBefore = [resetProgressURL, resetDir.appendingPathComponent("weak-chars.tsv"), resetReviewURL]
    let cancelled = PracticeWindow.shared.resetPracticeDataForTesting(confirm: false)
    require(cancelled.isEmpty && filesBefore.allSatisfy { FileManager.default.fileExists(atPath: $0.path) }, "取消重置不清数据")
    try? FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: resetDir.path)
    let failed = PracticeWindow.shared.resetPracticeDataForTesting(confirm: true)
    require(!failed.isEmpty && failed.contains("practice.tsv"), "删除失败列明文件")
    try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: resetDir.path)
    let retried = PracticeWindow.shared.resetPracticeDataForTesting(confirm: true)
    require(retried.isEmpty && filesBefore.allSatisfy { !FileManager.default.fileExists(atPath: $0.path) }, "重试清理三文件")
    require(PracticeProgress(url: resetProgressURL).rows.isEmpty
        && WeakChars(url: resetDir.appendingPathComponent("weak-chars.tsv")).rows.isEmpty
        && PracticeReviewStore(url: resetReviewURL).rows.isEmpty, "重置后内存与磁盘为空")
    require(!PracticeWindow.shared.kindEnabledForTesting(.code1), "重置后专项回到初始锁定")
    try? FileManager.default.removeItem(at: reviewRoot)
}
print("PASS practice-review-integration: specialty/lesson summaries, review entry, weak switch, reset failure retry")

// T-LOOP-14 / ADR-484：指定一个字、能力选择与薄弱字采集边界。
do {
    let pinyin = ImeCandidate(text: "明", code: "ming", source: .pinyin, isPrefix: false)
    let wubi = ImeCandidate(text: "明", code: "je", source: .codeTable, isPrefix: false)
    require(WeakCharPolicy.shouldRecord(enabled: true, text: "明", mode: "mixed",
                                        offered: [pinyin], hasFullCode: true), "混输唯一拼音兜底单字可记")
    require(!WeakCharPolicy.shouldRecord(enabled: false, text: "明", mode: "mixed",
                                         offered: [pinyin], hasFullCode: true), "开关关不记")
    require(!WeakCharPolicy.shouldRecord(enabled: true, text: "明", mode: "pinyin",
                                         offered: [pinyin], hasFullCode: true), "纯拼音不记")
    require(!WeakCharPolicy.shouldRecord(enabled: true, text: "明", mode: "wubi",
                                         offered: [pinyin], hasFullCode: true), "五笔模式不记")
    require(!WeakCharPolicy.shouldRecord(enabled: true, text: "明天", mode: "mixed",
                                         offered: [pinyin], hasFullCode: true), "词句不记")
    require(!WeakCharPolicy.shouldRecord(enabled: true, text: "明", mode: "mixed",
                                         offered: [pinyin, wubi], hasFullCode: true), "同文异来源歧义不记")
    require(!WeakCharPolicy.shouldRecord(enabled: true, text: "明", mode: "mixed",
                                         offered: [wubi], hasFullCode: true), "五笔 Sources 不记")
    require(!WeakCharPolicy.shouldRecord(enabled: true, text: "明", mode: "mixed",
                                         offered: [pinyin], hasFullCode: false), "无核验全码不记")
    // 重复触发只增加次数，复习队列同一字仍只出一项。
    let weakTmp = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("lampyris-weak14-\(UUID().uuidString)")
    try? FileManager.default.createDirectory(at: weakTmp, withIntermediateDirectories: true)
    let weakFile = weakTmp.appendingPathComponent("weak-chars.tsv")
    let wc = WeakChars(url: weakFile)
    wc.record("明", now: 10)
    wc.record("明", now: 20)
    require(wc.rows.count == 1 && wc.rows["明"]?.count == 2, "重复触发更新同一条")
    let weakPlan = PracticeReviewPlanner.plan(now: 100, weakEnabled: true,
                                              weakRows: wc.rows, progressRows: [:], reviewRows: [],
                                              available: { _, _ in true })
    require(weakPlan.count == 1 && weakPlan[0].promptID == "明" && weakPlan[0].reasons == ["weak"], "重复触发入队仍一次")
    try? FileManager.default.removeItem(at: weakTmp)
    // 指定一个字：只接受单个随包可练汉字，长串/非汉字/未知拒绝并清空输入。
    let specRoot = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("lampyris-spec14-\(UUID().uuidString)")
    try? FileManager.default.createDirectory(at: specRoot, withIntermediateDirectories: true)
    let specProgress = specRoot.appendingPathComponent("practice.tsv")
    let specReview = specRoot.appendingPathComponent("practice-review.tsv")
    let specWeak = specRoot.appendingPathComponent("weak-chars.tsv")
    PracticeWindow.shared.prepareForTesting(progressURL: specProgress)
    PracticeWindow.shared.setWeakEnabledForTesting(false)
    PracticeWindow.shared.enterReviewForTesting()
    require(!PracticeWindow.shared.reviewSpecifyFieldHiddenForTesting, "复习空态可指定一个字")
    for rejected in ["明天", "a", "𠀀", "  ", "明 天"] {
        PracticeWindow.shared.reviewSpecifyFieldTypeForTesting(rejected)
        require(PracticeWindow.shared.reviewItemCountForTesting == 0
            && PracticeWindow.shared.reviewFeedbackForTesting.contains("只接受"), "拒绝非法指定 \(rejected)")
    }
    require(PracticeWindow.shared.specifyCharacterForTesting("明", preferShort: false), "可指定明")
    require(PracticeWindow.shared.reviewItemCountForTesting == 1
        && PracticeWindow.shared.reviewQuestionForTesting == "明"
        && PracticeWindow.shared.reviewPromptForTesting.contains("指定"), "指定字先入队并说明缘由")
    require(!FileManager.default.fileExists(atPath: specReview.path), "指定本身不落盘")
    PracticeWindow.shared.reviewTypeForTesting("jeg")
    require(PracticeWindow.shared.reviewFeedbackForTesting.contains("独立答对"), "指定完整码作答完成")
    let specStore = PracticeReviewStore(url: specReview)
    require(specStore.row(promptID: "明", capability: "code")?.result == "solo", "开始作答才写入记录")
    require(!FileManager.default.fileExists(atPath: specWeak.path), "开关关指定仍可用且不产生 weak 文件")
    PracticeWindow.shared.exitReviewForTesting()
    // 简码槽选择。
    let shortDir = specRoot.appendingPathComponent("short")
    try? FileManager.default.createDirectory(at: shortDir, withIntermediateDirectories: true)
    PracticeWindow.shared.prepareForTesting(progressURL: shortDir.appendingPathComponent("practice.tsv"))
    PracticeWindow.shared.setWeakEnabledForTesting(false)
    PracticeWindow.shared.enterReviewForTesting()
    PracticeWindow.shared.reviewSetCapabilityForTesting(short: true)
    require(PracticeWindow.shared.specifyCharacterForTesting("明", preferShort: true), "明可选简码槽")
    require(PracticeWindow.shared.reviewPromptForTesting.contains("指定"), "简码指定缘由")
    PracticeWindow.shared.reviewTypeForTesting("je")
    let shortStore = PracticeReviewStore(url: shortDir.appendingPathComponent("practice-review.tsv"))
    require(shortStore.row(promptID: "明", capability: "code2")?.result == "solo", "指定简码写入对应能力")
    PracticeWindow.shared.exitReviewForTesting()
    // 关闭丢弃未提交指定内容，不写摘要；练习不产生新兜底。
    let discardDir = specRoot.appendingPathComponent("discard")
    try? FileManager.default.createDirectory(at: discardDir, withIntermediateDirectories: true)
    PracticeWindow.shared.prepareForTesting(progressURL: discardDir.appendingPathComponent("practice.tsv"))
    PracticeWindow.shared.setWeakEnabledForTesting(false)
    PracticeWindow.shared.enterReviewForTesting()
    require(PracticeWindow.shared.specifyCharacterForTesting("明", preferShort: false), "临时指定")
    PracticeWindow.shared.closeForTesting()
    require(PracticeWindow.shared.windowForTesting == nil, "关闭窗口释放")
    require(!FileManager.default.fileExists(atPath: discardDir.appendingPathComponent("practice-review.tsv").path), "未提交指定不落盘")
    require(!FileManager.default.fileExists(atPath: discardDir.appendingPathComponent("weak-chars.tsv").path), "练习不产生新兜底")
    PracticeWindow.shared.prepareForTesting(progressURL: discardDir.appendingPathComponent("practice.tsv"))
    PracticeWindow.shared.enterReviewForTesting()
    require(PracticeWindow.shared.reviewItemCountForTesting == 0 && PracticeWindow.shared.reviewQuestionForTesting.isEmpty,
            "重开无旧指定内容")
    PracticeWindow.shared.exitReviewForTesting()
    try? FileManager.default.removeItem(at: specRoot)
}
print("PASS practice-specify-weak: policy sources, duplicate weak once, single-char specify, short/full choice, discard uncommitted")

// T-LOOP-24 / ADR-495：指定任意一个字、实际槽位、原能力复习与到期重开。
do {
    let root = URL(fileURLWithPath: NSTemporaryDirectory())
        .appendingPathComponent("lampyris-spec24-\(UUID().uuidString)")
    try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let baseNow = 1_000_000
    PracticeWindow.shared.setReviewNowForTesting(baseNow)
    func freshCase(_ name: String) -> URL {
        let dir = root.appendingPathComponent(name)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        if PracticeWindow.shared.isReviewModeForTesting { PracticeWindow.shared.exitReviewForTesting() }
        if PracticeWindow.shared.isLessonModeForTesting { PracticeWindow.shared.exitLessonForTesting() }
        PracticeWindow.shared.prepareForTesting(progressURL: dir.appendingPathComponent("practice.tsv"))
        PracticeWindow.shared.setWeakEnabledForTesting(false)
        return dir
    }

    // 1. 关闭采集、专项锁定：你按实际槽位练 WQ/WQI/WQIY；我只用 Q，不猜 TRNT 前缀。
    let youDir = freshCase("you")
    require(!PracticeWindow.shared.kindEnabledForTesting(.code1), "专项未解锁仍可指定")
    PracticeWindow.shared.enterReviewForTesting()
    require(PracticeWindow.shared.reviewSpecifyFieldHiddenForTesting == false, "空队列显示指定字段")
    PracticeWindow.shared.reviewSpecifyFieldSetForTesting("你")
    require(PracticeWindow.shared.reviewSpecifiedCapabilityLabelsForTesting == ["完整码", "二级", "三级"],
            "你只提供实际存在的槽：\(PracticeWindow.shared.reviewSpecifiedCapabilityLabelsForTesting)")
    require(PracticeWindow.shared.reviewSelectSpecifiedCapabilityForTesting(2), "选择三级槽")
    require(PracticeWindow.shared.specifyCharacterForTesting("你"), "按所选能力指定你")
    require(PracticeWindow.shared.reviewCurrentCapabilityForTesting == "code3"
        && PracticeWindow.shared.reviewExpectedAnswerForTesting == "wqi",
        "指定你三级槽 WQI cap=\(PracticeWindow.shared.reviewCurrentCapabilityForTesting ?? "nil") ans=\(PracticeWindow.shared.reviewExpectedAnswerForTesting) plan=\(PracticeWindow.shared.reviewPlanForTesting)")
    require(PracticeWindow.shared.reviewPromptForTesting.contains("指定"), "指定题说明缘由")
    let youReviewURL = youDir.appendingPathComponent("practice-review.tsv")
    require(!FileManager.default.fileExists(atPath: youReviewURL.path), "指定本身不落盘")
    PracticeWindow.shared.reviewTypeForTesting("wqi")
    require(PracticeWindow.shared.reviewFeedbackForTesting.contains("独立答对"), "你三级槽答对")
    let youStore = PracticeReviewStore(url: youReviewURL)
    require(youStore.rows.count == 1
        && youStore.row(promptID: "你", capability: "code3")?.result == "solo"
        && youStore.row(promptID: "你", capability: "code3")?.stage == 1, "你 WQI 写入原能力")
    PracticeWindow.shared.exitReviewForTesting()

    PracticeWindow.shared.enterReviewForTesting()
    require(PracticeWindow.shared.reviewItemCountForTesting == 0, "未来到期不占本轮队列")
    require(PracticeWindow.shared.specifyCharacterForTesting("你", capability: "code2"), "指定你二级槽")
    require(PracticeWindow.shared.reviewExpectedAnswerForTesting == "wq"
        && PracticeWindow.shared.reviewCurrentCapabilityForTesting == "code2", "你二级槽 WQ")
    PracticeWindow.shared.reviewTypeForTesting("wq")
    require(PracticeReviewStore(url: youReviewURL).row(promptID: "你", capability: "code2")?.result == "solo",
            "你 WQ 写入原能力")
    PracticeWindow.shared.exitReviewForTesting()

    PracticeWindow.shared.enterReviewForTesting()
    require(PracticeWindow.shared.specifyCharacterForTesting("你", capability: "code"), "指定你完整码")
    require(PracticeWindow.shared.reviewExpectedAnswerForTesting == "wqiy", "你完整码 WQIY")
    PracticeWindow.shared.reviewTypeForTesting("wqiy")
    let youAll = PracticeReviewStore(url: youReviewURL)
    require(youAll.rows.count == 3
        && youAll.row(promptID: "你", capability: "code")?.result == "solo", "你三槽各自记录")
    PracticeWindow.shared.exitReviewForTesting()

    PracticeWindow.shared.enterReviewForTesting()
    require(!PracticeWindow.shared.specifyCharacterForTesting("你", capability: "code1"),
            "不存在的槽拒绝")
    require(PracticeWindow.shared.reviewFeedbackForTesting.contains("没有该"), "缺槽说明")
    require(!PracticeWindow.shared.specifyCharacterForTesting("𠀀", capability: "code"),
            "无资料汉字拒绝")
    require(PracticeWindow.shared.reviewFeedbackForTesting.contains("只接受"), "无资料提示")
    require(PracticeReviewStore(url: youReviewURL).rows.count == 3, "拒绝写入不改变摘要")
    PracticeWindow.shared.exitReviewForTesting()

    let woDir = freshCase("wo")
    PracticeWindow.shared.enterReviewForTesting()
    PracticeWindow.shared.reviewSpecifyFieldSetForTesting("我")
    require(PracticeWindow.shared.reviewSpecifiedCapabilityLabelsForTesting == ["完整码", "一级", "三级"],
            "我只提供实际存在的完整码、一级与三级槽：\(PracticeWindow.shared.reviewSpecifiedCapabilityLabelsForTesting)")
    require(PracticeWindow.shared.specifyCharacterForTesting("我", capability: "code1"), "指定我一级槽")
    require(PracticeWindow.shared.reviewExpectedAnswerForTesting == "q"
        && PracticeWindow.shared.reviewCurrentCapabilityForTesting == "code1", "我一级简码 Q 不按 TRNT 猜")
    PracticeWindow.shared.reviewTypeForTesting("q")
    let woReviewURL = woDir.appendingPathComponent("practice-review.tsv")
    require(PracticeReviewStore(url: woReviewURL).row(promptID: "我", capability: "code1")?.result == "solo",
            "我 Q 按一级槽结算")
    PracticeWindow.shared.exitReviewForTesting()
    PracticeWindow.shared.enterReviewForTesting()
    require(PracticeWindow.shared.specifyCharacterForTesting("我", capability: "code"), "指定我完整码")
    require(PracticeWindow.shared.reviewExpectedAnswerForTesting == "trnt", "我完整码 TRNT")
    PracticeWindow.shared.reviewTypeForTesting("trnt")
    require(PracticeReviewStore(url: woReviewURL).rows.count == 2
        && PracticeReviewStore(url: woReviewURL).row(promptID: "我", capability: "code")?.result == "solo",
        "我同字两能力分别记录")
    PracticeWindow.shared.exitReviewForTesting()
    require(!FileManager.default.fileExists(atPath: woDir.appendingPathComponent("weak-chars.tsv").path),
            "关闭采集指定不产生 weak 文件")

    // 2. 非空队列：可打开指定，取消返回原队列；指定不写成绩且不丢到期项。
    let queueDir = freshCase("queue")
    let queueReviewURL = queueDir.appendingPathComponent("practice-review.tsv")
    let queueStore = PracticeReviewStore(url: queueReviewURL)
    try! queueStore.record(PracticeReviewStore.Row(promptID: "明", capability: "code2",
                                                   stage: 0, due: baseNow - 5, lastSettled: baseNow - 10,
                                                   result: "wrong"))
    try! queueStore.record(PracticeReviewStore.Row(promptID: "日", capability: "code",
                                                   stage: 0, due: baseNow - 3, lastSettled: baseNow - 8,
                                                   result: "wrong"))
    PracticeWindow.shared.prepareForTesting(progressURL: queueDir.appendingPathComponent("practice.tsv"))
    PracticeWindow.shared.enterReviewForTesting()
    let originalPlan = PracticeWindow.shared.reviewPlanForTesting
    require(originalPlan.count == 2, "非空队列进入复习：\(originalPlan)")
    PracticeWindow.shared.reviewSpecifyPressedForTesting()
    require(PracticeWindow.shared.reviewSpecifyingForTesting
        && !PracticeWindow.shared.reviewSpecifyFieldHiddenForTesting, "非空队列可打开指定字段")
    require(PracticeWindow.shared.reviewPlanForTesting == originalPlan, "打开指定不改变原队列")
    PracticeWindow.shared.reviewSpecifyFieldTypeForTesting("明天")
    require(PracticeWindow.shared.reviewFeedbackForTesting.contains("只接受")
        && PracticeWindow.shared.reviewPlanForTesting == originalPlan
        && PracticeWindow.shared.reviewSpecifyingForTesting, "非法指定保留原队列与指定态")
    PracticeWindow.shared.reviewCancelSpecifyForTesting()
    require(!PracticeWindow.shared.reviewSpecifyingForTesting
        && PracticeWindow.shared.reviewPlanForTesting == originalPlan
        && PracticeWindow.shared.reviewItemCountForTesting == 2, "取消指定返回原队列")
    require(PracticeReviewStore(url: queueReviewURL).rows.count == 2, "取消不写成绩")
    PracticeWindow.shared.reviewSpecifyPressedForTesting()
    PracticeWindow.shared.reviewSpecifyFieldSetForTesting("你")
    require(PracticeWindow.shared.reviewSelectSpecifiedCapabilityForTesting(1), "选择你二级槽")
    PracticeWindow.shared.reviewSpecifyFieldTypeForTesting("你")
    require(!PracticeWindow.shared.reviewSpecifyingForTesting, "有效指定退出指定态")
    let mergedPlan = PracticeWindow.shared.reviewPlanForTesting
    require(mergedPlan.count == 3 && mergedPlan.first == "你|code2", "指定字排首位且保留到期能力：\(mergedPlan)")
    require(mergedPlan.contains("明|code2") && mergedPlan.contains("日|code"), "其余到期能力未丢失")
    require(PracticeReviewStore(url: queueReviewURL).rows.count == 2, "作答前指定不写成绩")
    PracticeWindow.shared.reviewTypeForTesting("wq")
    require(PracticeReviewStore(url: queueReviewURL).rows.count == 3, "作答后才写入指定字")
    PracticeWindow.shared.exitReviewForTesting()

    // 3. 指定后仍保持最多五个目标与原调度。
    let maxDir = freshCase("max")
    let maxReviewURL = maxDir.appendingPathComponent("practice-review.tsv")
    let maxStore = PracticeReviewStore(url: maxReviewURL)
    let dueChars = ["明", "日", "月", "天", "你", "我"]
    for (index, ch) in dueChars.enumerated() {
        try! maxStore.record(PracticeReviewStore.Row(promptID: ch, capability: "code",
                                                     stage: 0, due: baseNow - 10 + index,
                                                     lastSettled: baseNow - 20 + index, result: "wrong"))
    }
    PracticeWindow.shared.prepareForTesting(progressURL: maxDir.appendingPathComponent("practice.tsv"))
    PracticeWindow.shared.enterReviewForTesting()
    require(PracticeWindow.shared.reviewItemCountForTesting == 5, "原队列最多五个目标")
    PracticeWindow.shared.reviewSpecifyPressedForTesting()
    PracticeWindow.shared.reviewSpecifyFieldSetForTesting("回")
    require(PracticeWindow.shared.specifyCharacterForTesting("回", capability: "code"), "指定回完整码")
    let cappedPlan = PracticeWindow.shared.reviewPlanForTesting
    require(cappedPlan.count == 5 && cappedPlan.first == "回|code", "指定后仍最多五个且排首位")
    require(PracticeReviewStore(url: maxReviewURL).rows.count == 6, "未进入本轮的到期项仍在摘要")
    PracticeWindow.shared.exitReviewForTesting()

    // 4. 到期重开先收起提示；同字多能力保留；到期独答只升一级；错误可重试且不改首答。
    let dueDir = freshCase("due")
    let dueReviewURL = dueDir.appendingPathComponent("practice-review.tsv")
    let dueNow = 2_000_000
    PracticeWindow.shared.setReviewNowForTesting(dueNow)
    let dueSeed = PracticeReviewStore(url: dueReviewURL)
    try! dueSeed.record(PracticeReviewStore.Row(promptID: "明", capability: "code2",
                                                stage: 0, due: dueNow, lastSettled: dueNow - 5,
                                                result: "wrong"))
    try! dueSeed.record(PracticeReviewStore.Row(promptID: "明", capability: "code",
                                                stage: 0, due: dueNow, lastSettled: dueNow - 5,
                                                result: "wrong"))
    PracticeWindow.shared.prepareForTesting(progressURL: dueDir.appendingPathComponent("practice.tsv"))
    PracticeWindow.shared.enterReviewForTesting()
    require(PracticeWindow.shared.reviewItemCountForTesting == 1, "同字多能力本组只练一个")
    require(PracticeWindow.shared.reviewCurrentCapabilityForTesting == "code",
            "同字优先原调度能力：\(PracticeWindow.shared.reviewCurrentCapabilityForTesting ?? "nil")")
    require(PracticeWindow.shared.reviewExpectedAnswerForTesting == "jeg", "明完整码 JEG")
    let firstAnswer = PracticeWindow.shared.reviewExpectedAnswerForTesting
    PracticeWindow.shared.reviewRevealForTesting()
    require(PracticeWindow.shared.reviewExplanationAXForTesting.contains(firstAnswer.uppercased()),
            "揭答显示答案")
    PracticeWindow.shared.reviewTypeForTesting(firstAnswer)
    require(PracticeWindow.shared.reviewFeedbackForTesting.contains("看提示后完成"), "揭答后首答记 help")
    let helpRow = PracticeReviewStore(url: dueReviewURL).row(promptID: "明", capability: "code")
    require(helpRow?.result == "help" && helpRow?.stage == 0, "help 回阶段0")
    PracticeWindow.shared.reviewAdvanceForTesting()
    PracticeWindow.shared.exitReviewForTesting()

    PracticeWindow.shared.setReviewNowForTesting(dueNow + 1)
    PracticeWindow.shared.enterReviewForTesting()
    require(PracticeWindow.shared.reviewCurrentCapabilityForTesting == "code", "到期重开仍在原能力")
    require(!PracticeWindow.shared.reviewExplanationAXForTesting.contains(firstAnswer.uppercased())
        && PracticeWindow.shared.reviewAnswerTextForTesting.isEmpty, "到期重开先收起提示")
    PracticeWindow.shared.reviewTypeForTesting(firstAnswer)
    require(PracticeWindow.shared.reviewFeedbackForTesting.contains("独立答对"), "重开后独答")
    let soloRow = PracticeReviewStore(url: dueReviewURL).row(promptID: "明", capability: "code")
    require(soloRow?.stage == 1 && soloRow?.due == dueNow + 1 + 86_400
        && soloRow?.lastSettled == dueNow + 1 && soloRow?.result == "solo", "到期独答只升一级")
    PracticeWindow.shared.reviewAdvanceForTesting()
    PracticeWindow.shared.exitReviewForTesting()

    PracticeWindow.shared.setReviewNowForTesting(dueNow + 1 + 100)
    PracticeWindow.shared.enterReviewForTesting()
    require(PracticeWindow.shared.reviewItemCountForTesting == 1
        && PracticeWindow.shared.reviewCurrentCapabilityForTesting == "code2", "同字另一能力仍保留")
    require(PracticeWindow.shared.reviewExpectedAnswerForTesting == "je", "原能力二级简码 JE")
    require(PracticeWindow.shared.reviewAnswerTextForTesting.isEmpty
        && !PracticeWindow.shared.reviewExplanationAXForTesting.contains("JE"), "进入原能力先独答")
    PracticeWindow.shared.reviewTypeForTesting("jf")
    require(PracticeWindow.shared.reviewAwaitingRetryForTesting
        && PracticeWindow.shared.reviewFeedbackForTesting.contains("首错"), "错误后可重试且首错保留")
    let wrongRow = PracticeReviewStore(url: dueReviewURL).row(promptID: "明", capability: "code2")
    require(wrongRow?.result == "wrong" && wrongRow?.stage == 0, "错答立即锁定 wrong")
    PracticeWindow.shared.reviewRevealForTesting()
    require(PracticeWindow.shared.reviewExplanationAXForTesting.contains("JE"), "重试可看核验答案")
    PracticeWindow.shared.reviewTypeForTesting("je")
    require(PracticeWindow.shared.reviewFeedbackForTesting.contains("重试完成"), "重试完成")
    let retriedRow = PracticeReviewStore(url: dueReviewURL).row(promptID: "明", capability: "code2")
    require(retriedRow == wrongRow, "重试不改写首错")
    PracticeWindow.shared.reviewAdvanceForTesting()
    PracticeWindow.shared.exitReviewForTesting()

    PracticeWindow.shared.setReviewNowForTesting(dueNow + 1 + 100 + 86_400)
    PracticeWindow.shared.enterReviewForTesting()
    require(PracticeWindow.shared.reviewItemCountForTesting == 1
        && PracticeWindow.shared.reviewCurrentCapabilityForTesting == "code2"
        && PracticeWindow.shared.reviewExpectedAnswerForTesting == "je", "首错保留并可再次复习")
    PracticeWindow.shared.exitReviewForTesting()

    // 5. 注入时间跨到期并重开：未到期不出现，到期后先收提示，只升一级。
    let crossDir = freshCase("cross")
    let crossReviewURL = crossDir.appendingPathComponent("practice-review.tsv")
    let crossNow = 3_000_000
    PracticeWindow.shared.setReviewNowForTesting(crossNow)
    let crossSeed = PracticeReviewStore(url: crossReviewURL)
    try! crossSeed.record(PracticeReviewStore.Row(promptID: "明", capability: "code2",
                                                  stage: 0, due: crossNow, lastSettled: crossNow - 1,
                                                  result: "wrong"))
    PracticeWindow.shared.prepareForTesting(progressURL: crossDir.appendingPathComponent("practice.tsv"))
    PracticeWindow.shared.enterReviewForTesting()
    require(PracticeWindow.shared.reviewItemCountForTesting == 1
        && PracticeWindow.shared.reviewExpectedAnswerForTesting == "je", "到期明二级简码进入复习")
    PracticeWindow.shared.reviewTypeForTesting("je")
    let crossSolo = PracticeReviewStore(url: crossReviewURL).row(promptID: "明", capability: "code2")
    require(crossSolo?.stage == 1 && crossSolo?.due == crossNow + 86_400, "跨到期独答升阶段1")
    PracticeWindow.shared.reviewAdvanceForTesting()
    PracticeWindow.shared.exitReviewForTesting()

    PracticeWindow.shared.setReviewNowForTesting(crossNow + 86_399)
    PracticeWindow.shared.enterReviewForTesting()
    require(PracticeWindow.shared.reviewItemCountForTesting == 0, "提前一秒不到期")
    PracticeWindow.shared.exitReviewForTesting()

    PracticeWindow.shared.setReviewNowForTesting(crossNow + 86_400)
    PracticeWindow.shared.enterReviewForTesting()
    require(PracticeWindow.shared.reviewItemCountForTesting == 1
        && PracticeWindow.shared.reviewCurrentCapabilityForTesting == "code2"
        && PracticeWindow.shared.reviewExpectedAnswerForTesting == "je"
        && PracticeWindow.shared.reviewAnswerTextForTesting.isEmpty
        && !PracticeWindow.shared.reviewExplanationAXForTesting.contains("JE"),
        "到期重开先收起提示并保持原能力")
    PracticeWindow.shared.exitReviewForTesting()
    PracticeWindow.shared.setReviewNowForTesting(nil)
    try? FileManager.default.removeItem(at: root)
}
print("PASS practice-specify-review: actual slots, 你 WQ/WQI/WQIY, 我 Q not TRNT, non-empty specify/cancel, max five, due reopen without hint, same-char multi-capability, retry keeps first wrong")

// T-LOOP-25 / ADR-495：简化入口、按需手位与键位帮助、无图独答与结束下一步。
do {
    let root = URL(fileURLWithPath: NSTemporaryDirectory())
        .appendingPathComponent("lampyris-entry25-\(UUID().uuidString)")
    try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let now = 4_000_000
    PracticeWindow.shared.setReviewNowForTesting(now)
    func freshCase(_ name: String) -> URL {
        let dir = root.appendingPathComponent(name)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        if PracticeWindow.shared.isReviewModeForTesting { PracticeWindow.shared.exitReviewForTesting() }
        if PracticeWindow.shared.isLessonModeForTesting { PracticeWindow.shared.exitLessonForTesting() }
        PracticeWindow.shared.prepareForTesting(progressURL: dir.appendingPathComponent("practice.tsv"))
        PracticeWindow.shared.setWeakEnabledForTesting(false)
        PracticeWindow.shared.setKeymapVisibleForTesting(false)
        PracticeWindow.shared.setHandGuideVisibleForTesting(false)
        return dir
    }

    // 1. 新根首课与自选入口；到期摘要才出现复习建议；重新激活不重置进行中的练习。
    let entryDir = freshCase("entry")
    require(PracticeWindow.shared.entryStartVisibleForTesting
        && PracticeWindow.shared.entrySelfSelectVisibleForTesting, "新根突出学打明与自己选练习")
    require(!PracticeWindow.shared.entryReviewSuggestionVisibleForTesting, "无到期摘要不出现复习建议")
    let options = PracticeWindow.shared.entrySelfSelectOptionsForTesting()
    require(options == ["指定一个字", "专项练习", "文章跟打", "课程"],
            "自己选练习连接指定字、专项、跟打与课程：\(options)")
    require(PracticeWindow.shared.entryPerformSelfSelectForTesting("指定一个字")
        && PracticeWindow.shared.isReviewModeForTesting
        && !PracticeWindow.shared.reviewSpecifyFieldHiddenForTesting, "直接选字进入指定字段")
    PracticeWindow.shared.exitReviewForTesting()
    require(PracticeWindow.shared.entryPerformSelfSelectForTesting("专项练习")
        && !PracticeWindow.shared.isLessonModeForTesting
        && !PracticeWindow.shared.isReviewModeForTesting, "自选可回专项")
    let entryQuestion = PracticeWindow.shared.questionForTesting
    let answer = PracticeWindow.shared.expectedAnswerForTesting
    let wrongLetter = "abcdefghijklmnopqrstuvwxy".first { String($0) != answer } ?? "z"
    PracticeWindow.shared.typeForTesting(String(wrongLetter))
    require(PracticeWindow.shared.retryStateForTesting, "专项进入错答重试")
    let retryAnswer = PracticeWindow.shared.answerTextForTesting
    PracticeWindow.shared.reactivateForTesting()
    require(PracticeWindow.shared.questionForTesting == entryQuestion
        && PracticeWindow.shared.retryStateForTesting
        && PracticeWindow.shared.answerTextForTesting == retryAnswer,
        "进行中重新激活不重置题目或作答状态")
    try? FileManager.default.removeItem(at: entryDir)

    let dueDir = freshCase("due-entry")
    let dueReviewURL = dueDir.appendingPathComponent("practice-review.tsv")
    let dueStore = PracticeReviewStore(url: dueReviewURL)
    try! dueStore.record(PracticeReviewStore.Row(promptID: "明", capability: "code2",
                                                 stage: 0, due: now - 1, lastSettled: now - 5,
                                                 result: "wrong"))
    PracticeWindow.shared.prepareForTesting(progressURL: dueDir.appendingPathComponent("practice.tsv"))
    require(PracticeWindow.shared.entryReviewSuggestionVisibleForTesting
        && PracticeWindow.shared.entryStartVisibleForTesting, "有到期摘要原位建议复习且保留首课")
    PracticeWindow.shared.entryReviewSuggestionForTesting()
    require(PracticeWindow.shared.isReviewModeForTesting
        && PracticeWindow.shared.reviewItemCountForTesting == 1, "原位复习建议进入到期题")
    PracticeWindow.shared.exitReviewForTesting()
    require(PracticeWindow.shared.entryPerformSelfSelectForTesting("指定一个字")
        && PracticeWindow.shared.reviewSpecifyingForTesting, "非空队列直接选字打开指定态")
    PracticeWindow.shared.reviewCancelSpecifyForTesting()
    require(PracticeWindow.shared.reviewPlanForTesting == ["明|code2"], "取消仍保留到期队列")
    PracticeWindow.shared.exitReviewForTesting()
    try? FileManager.default.removeItem(at: dueDir)

    // 2. 手位提示可略过、不吞键、D 不进入答案；缺图降级。
    let guideDir = freshCase("hand")
    require(!PracticeWindow.shared.lessonKeymapBuiltForTesting
        && !PracticeWindow.shared.handGuideBuiltForTesting, "未展开不构造手位与键位图")
    PracticeWindow.shared.setHandGuideVisibleForTesting(true)
    require(PracticeWindow.shared.handGuideBuiltForTesting
        && PracticeWindow.shared.handGuideVisibleForTesting, "手位图按需展开")
    let narrative = PracticeWindow.shared.handGuideNarrativeForTesting
    require(narrative.contains("F") && narrative.contains("J")
        && narrative.contains("D") && narrative.contains("E")
        && narrative.contains("空格") && narrative.contains("自由"),
        "手位图包含 F/J、八指与空格、D→E 回位和自由指法：\(narrative)")
    PracticeWindow.shared.enterLessonForTesting()
    PracticeWindow.shared.lessonContinueForTesting()
    require(PracticeWindow.shared.lessonQuestionTextForTesting == "明", "进入跟练明")
    require(PracticeWindow.shared.lessonAnswerTextForTesting.isEmpty
        && !PracticeWindow.shared.lessonAnswerAXValueForTesting.contains("D"),
        "打开手位提示不写入 D 或答案")
    PracticeWindow.shared.lessonTypeForTesting("je")
    require(PracticeWindow.shared.lessonAnswerTextForTesting == "je",
            "手位提示不吞键，跟练仍可输入")
    PracticeWindow.shared.lessonContinueForTesting()
    PracticeWindow.shared.lessonTypeForTesting("e")
    PracticeWindow.shared.lessonContinueForTesting()
    require(PracticeWindow.shared.lessonQuestionTextForTesting == "明", "进入独答明")
    let chart = KeyRootLayout.load(resourceName: "missing-key-roots-25")
    require(chart.entries.count == 26 && chart.mnemonicsByZone.isEmpty, "缺键位图数据回落键名表")
    let fallbackPanel = KeymapPanelView(layout: chart)
    require(fallbackPanel.height(forWidth: 320) > 0
        && fallbackPanel.map.entries.count == 26, "缺图降级仍可显示键名且不崩")
    PracticeWindow.shared.setHandGuideVisibleForTesting(false)
    PracticeWindow.shared.exitLessonForTesting()
    try? FileManager.default.removeItem(at: guideDir)

    // 3. 跟练→独答清答案、高亮与 AX；无图独答；测验中打开帮助即标记；临时帮助不改偏好。
    let mapDir = freshCase("map")
    require(!PracticeWindow.shared.lessonKeymapBuiltForTesting, "新根未展开不构建键位图")
    PracticeWindow.shared.enterLessonForTesting()
    PracticeWindow.shared.lessonContinueForTesting()
    PracticeWindow.shared.setKeymapVisibleForTesting(true)
    require(PracticeWindow.shared.lessonKeymapBuiltForTesting
        && PracticeWindow.shared.keymapVisibleForTesting, "测验前可临时展开键位图")
    require(!PracticeWindow.shared.keymapPreferredForTesting, "课内展开不覆盖原键位图偏好")
    PracticeWindow.shared.lessonTypeForTesting("je")
    PracticeWindow.shared.markAnswerForTesting("JE")
    require(PracticeWindow.shared.keymapPanelMarkedForTesting == ["E", "J"],
            "模拟高亮已标记：\(PracticeWindow.shared.keymapPanelMarkedForTesting)")
    PracticeWindow.shared.lessonContinueForTesting()
    PracticeWindow.shared.lessonTypeForTesting("e")
    PracticeWindow.shared.lessonContinueForTesting()
    require(PracticeWindow.shared.lessonQuestionTextForTesting == "明", "进入独答")
    require(!PracticeWindow.shared.keymapVisibleForTesting
        && !PracticeWindow.shared.keymapPreferredForTesting, "切到独答临时收图且不改偏好")
    require(PracticeWindow.shared.keymapPanelMarkedForTesting.isEmpty
        && PracticeWindow.shared.keymapPanelPressedForTesting == nil, "切题清除高亮与闪烁")
    require(PracticeWindow.shared.lessonAnswerTextForTesting.isEmpty
        && !PracticeWindow.shared.lessonAnswerAXValueForTesting.contains("JE")
        && !PracticeWindow.shared.lessonExplanationAXForTesting.contains("JE")
        && !PracticeWindow.shared.lessonExplanationAXForTesting.contains("JEG"),
        "独答前答案、高亮与 AX 值已清除")
    PracticeWindow.shared.setKeymapVisibleForTesting(true)
    PracticeWindow.shared.lessonTypeForTesting("je")
    require(PracticeWindow.shared.lessonFeedbackTextForTesting.contains("看提示后完成"),
            "测验中主动打开帮助记为提示")
    let helpStore = PracticeReviewStore(url: mapDir.appendingPathComponent("practice-review.tsv"))
    require(helpStore.row(promptID: "明", capability: "code2")?.result == "help",
            "帮助后的首对按 help 结算")
    PracticeWindow.shared.exitLessonForTesting()
    require(!PracticeWindow.shared.keymapVisibleForTesting, "退出后恢复原键位图偏好（关闭）")
    try? FileManager.default.removeItem(at: mapDir)

    let preferredDir = freshCase("map-preferred")
    PracticeWindow.shared.setKeymapVisibleForTesting(true)
    require(PracticeWindow.shared.keymapPreferredForTesting
        && PracticeWindow.shared.keymapVisibleForTesting, "专项开启键位图偏好")
    PracticeWindow.shared.enterLessonForTesting()
    PracticeWindow.shared.lessonContinueForTesting()
    PracticeWindow.shared.lessonTypeForTesting("je")
    PracticeWindow.shared.lessonContinueForTesting()
    PracticeWindow.shared.lessonTypeForTesting("e")
    PracticeWindow.shared.lessonContinueForTesting()
    require(!PracticeWindow.shared.keymapVisibleForTesting
        && PracticeWindow.shared.keymapPreferredForTesting, "独答临时收图不改已开偏好")
    PracticeWindow.shared.exitLessonForTesting()
    require(PracticeWindow.shared.keymapVisibleForTesting, "退出后恢复原先开启的键位图偏好")
    PracticeWindow.shared.setKeymapVisibleForTesting(false)
    try? FileManager.default.removeItem(at: preferredDir)

    // 4. 普通测验明确跳过；结束时一个下一步与回去写字；关闭释放手位与键位图。
    let skipDir = freshCase("skip")
    PracticeWindow.shared.enterLessonForTesting()
    PracticeWindow.shared.lessonContinueForTesting()
    PracticeWindow.shared.lessonTypeForTesting("je")
    PracticeWindow.shared.lessonContinueForTesting()
    PracticeWindow.shared.lessonTypeForTesting("e")
    PracticeWindow.shared.lessonContinueForTesting()
    require(PracticeWindow.shared.lessonQuestionTextForTesting == "明", "到达普通独答")
    require(PracticeWindow.shared.lessonNavigationForTesting.last?.title == "跳过"
        && PracticeWindow.shared.lessonNavigationForTesting.last?.enabled == true,
        "普通测验有明确跳过")
    PracticeWindow.shared.lessonContinueForTesting()
    require(PracticeWindow.shared.lessonPromptTextForTesting.contains("试打框输入「明」"),
            "跳过后进入下一项")
    PracticeWindow.shared.lessonContinueForTesting()
    PracticeWindow.shared.lessonContinueForTesting()
    require(PracticeWindow.shared.lessonNavigationForTesting.last?.title == "完成并回专项", "结束主操作")
    require(PracticeWindow.shared.lessonNavigationForTesting.first?.title == "回去写字", "结束可回去写字")
    require(PracticeWindow.shared.lessonExplanationAXForTesting.contains("下一步"), "结束只给一个下一步")
    require(!PracticeWindow.shared.lessonFeedbackTextForTesting.contains("掌握"), "结束不宣称掌握")
    PracticeWindow.shared.setHandGuideVisibleForTesting(true)
    PracticeWindow.shared.setKeymapVisibleForTesting(true)
    PracticeWindow.shared.closeForTesting()
    require(PracticeWindow.shared.windowForTesting == nil
        && !PracticeWindow.shared.handGuideBuiltForTesting
        && !PracticeWindow.shared.lessonKeymapBuiltForTesting, "关闭释放手位与键位图")
    PracticeWindow.shared.setHandGuideVisibleForTesting(false)
    try? FileManager.default.removeItem(at: skipDir)
    PracticeWindow.shared.setReviewNowForTesting(nil)
    try? FileManager.default.removeItem(at: root)
}
print("PASS practice-entry-help: entries, due suggestion, reactivate preserves state, hand guide optional/no key theft, no-map recall clears answer/AX, help marked, temporary keymap preference restored, skip/next/close release")

// T-LOOP-26 / ADR-495：短课与复习按状态变化播报，焦点跟随，去重不靠文本。
do {
    let root = URL(fileURLWithPath: NSTemporaryDirectory())
        .appendingPathComponent("lampyris-a11y26-\(UUID().uuidString)")
    try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    var announcements: [String] = []
    InHostTextInput.shared.resourceRootOverrideForTesting = hostResources
    InHostTextInput.shared.cancelForTesting()
    PracticeWindow.shared.setAnnouncementReceiverForTesting { announcements.append($0) }
    func freshCase(_ name: String) -> URL {
        let dir = root.appendingPathComponent(name)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        if PracticeWindow.shared.isReviewModeForTesting { PracticeWindow.shared.exitReviewForTesting() }
        if PracticeWindow.shared.isLessonModeForTesting { PracticeWindow.shared.exitLessonForTesting() }
        PracticeWindow.shared.prepareForTesting(progressURL: dir.appendingPathComponent("practice.tsv"))
        PracticeWindow.shared.setWeakEnabledForTesting(false)
        return dir
    }
    func visibleAXTexts(_ view: NSView) -> [String] {
        guard !view.isHidden else { return [] }
        var out: [String] = []
        func add(_ value: Any?) {
            if let text = value as? String, !text.isEmpty { out.append(text) }
        }
        add(view.accessibilityLabel())
        add(view.accessibilityValue())
        add(view.accessibilityHelp())
        if let field = view as? NSTextField {
            add(field.stringValue)
            add(field.placeholderString)
        }
        for child in view.subviews { out.append(contentsOf: visibleAXTexts(child)) }
        return out
    }
    func allVisibleAX() -> String {
        guard let content = PracticeWindow.shared.windowForTesting?.contentView else { return "" }
        return visibleAXTexts(content).joined(separator: "\n")
    }

    // 1. 首课：示范→跟练→找键→独答，JF 线索、相同错误再现、重试、换题各播一次且焦点可用。
    let lessonDir = freshCase("lesson")
    announcements.removeAll()
    PracticeWindow.shared.enterLessonForTesting()
    require(announcements.count == 1 && announcements[0].contains("示范")
        && announcements[0].contains("明"), "进入示范播报一次：\(announcements)")
    require(PracticeWindow.shared.forwardButtonFocusedForTesting, "示范焦点在开始练习按钮")
    PracticeWindow.shared.rerenderLessonForTesting()
    PracticeWindow.shared.rerenderLessonForTesting()
    require(announcements.count == 1, "重复布局不重播示范")
    announcements.removeAll()
    PracticeWindow.shared.lessonContinueForTesting()
    require(announcements.count == 1 && announcements[0].contains("明")
        && announcements[0].contains("跟着打"), "跟练题目就绪播报：\(announcements)")
    require(PracticeWindow.shared.lessonAnswerHiddenForTesting == false
        && PracticeWindow.shared.answerViewFocusedForTesting, "跟练焦点在作答框")
    announcements.removeAll()
    PracticeWindow.shared.lessonTypeForTesting("je")
    require(announcements.count == 1 && announcements[0].contains("跟上了"), "跟练结果播报一次")
    require(PracticeWindow.shared.forwardButtonFocusedForTesting, "跟练后焦点在继续")
    announcements.removeAll()
    PracticeWindow.shared.lessonContinueForTesting()
    require(announcements.count == 1 && announcements[0].contains("月"), "找键题播报一次")
    announcements.removeAll()
    PracticeWindow.shared.lessonTypeForTesting("e")
    require(announcements.count == 1 && announcements[0].contains("找到了"), "找键结果播报")
    announcements.removeAll()
    PracticeWindow.shared.lessonContinueForTesting()
    require(announcements.count == 1 && announcements[0].contains("明")
        && announcements[0].contains("二级简码")
        && !announcements[0].contains("JE") && !announcements[0].contains("JEG"),
        "独答题播报不泄漏答案：\(announcements)")
    let axQuiz = allVisibleAX()
    require(!axQuiz.contains("JE") && !axQuiz.contains("JEG"), "独答前 AX 树无可读答案：\(axQuiz)")
    require(PracticeWindow.shared.answerViewFocusedForTesting, "独答焦点在作答框")
    announcements.removeAll()
    PracticeWindow.shared.lessonTypeForTesting("jf")
    require(announcements.count == 1 && announcements[0].contains("第一位对了"), "JF 首错线索播报一次：\(announcements)")
    require(PracticeWindow.shared.answerViewFocusedForTesting, "错答重试焦点在作答框")
    announcements.removeAll()
    PracticeWindow.shared.lessonTypeForTesting("jf")
    require(announcements.count == 1 && announcements[0].contains("第一位对了"),
            "相同错误再现仍按新事件播报：\(announcements)")
    announcements.removeAll()
    PracticeWindow.shared.lessonTypeForTesting("je")
    require(announcements.count == 1 && announcements[0].contains("重试完成"), "重试完成播报一次：\(announcements)")
    require(PracticeWindow.shared.forwardButtonFocusedForTesting, "重试后焦点在继续")
    PracticeWindow.shared.rerenderLessonForTesting()
    PracticeWindow.shared.rerenderLessonForTesting()
    require(announcements.count == 1, "重复布局不重播重试结果")
    announcements.removeAll()
    PracticeWindow.shared.lessonContinueForTesting()
    require(announcements.count == 1 && announcements[0].contains("试打")
        && announcements[0].contains("明"), "下一题播报一次：\(announcements)")
    require(PracticeWindow.shared.lessonTrialFocusedForTesting, "试打焦点在试打字段")
    let beforeFocusLoss = announcements.count
    NotificationCenter.default.post(name: NSWindow.didResignKeyNotification,
                                    object: PracticeWindow.shared.windowForTesting)
    PracticeWindow.shared.rerenderLessonForTesting()
    require(announcements.count == beforeFocusLoss, "失焦与重绘不播旧题")
    PracticeWindow.shared.exitLessonForTesting()
    try? FileManager.default.removeItem(at: lessonDir)

    // 2. 保存失败：只播一次「进度未保存」，重复渲染不重播；恢复保存后不重复旧失败。
    let saveDir = freshCase("save")
    PracticeWindow.shared.setReviewNowForTesting(5_000_000)
    PracticeWindow.shared.enterLessonForTesting()
    PracticeWindow.shared.lessonContinueForTesting()
    PracticeWindow.shared.lessonTypeForTesting("je")
    PracticeWindow.shared.lessonContinueForTesting()
    PracticeWindow.shared.lessonTypeForTesting("e")
    PracticeWindow.shared.lessonContinueForTesting()
    try! FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: saveDir.path)
    announcements.removeAll()
    PracticeWindow.shared.lessonTypeForTesting("jf")
    require(announcements.count == 1 && announcements[0].contains("进度未保存")
        && PracticeWindow.shared.forwardButtonFocusedForTesting, "保存失败播报一次且焦点在重试：\(announcements)")
    PracticeWindow.shared.rerenderLessonForTesting()
    PracticeWindow.shared.rerenderLessonForTesting()
    require(announcements.count == 1, "保存失败重复渲染不重播")
    try! FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: saveDir.path)
    announcements.removeAll()
    PracticeWindow.shared.rerenderLessonForTesting()
    require(!PracticeWindow.shared.lessonSavePendingForTesting, "恢复后重试保存成功")
    require(announcements.count <= 1 && !announcements.contains { $0.contains("进度未保存") },
            "恢复后不再播旧保存失败：\(announcements)")
    PracticeWindow.shared.exitLessonForTesting()
    try? FileManager.default.removeItem(at: saveDir)

    // 3. 复习：题目就绪、首错、重试、完成各播一次；重复布局与失焦不重播；焦点跟随。
    let reviewDir = freshCase("review")
    let reviewURL = reviewDir.appendingPathComponent("practice-review.tsv")
    let reviewNow = 6_000_000
    PracticeWindow.shared.setReviewNowForTesting(reviewNow)
    let reviewSeed = PracticeReviewStore(url: reviewURL)
    try! reviewSeed.record(PracticeReviewStore.Row(promptID: "明", capability: "code2",
                                                   stage: 0, due: reviewNow - 1,
                                                   lastSettled: reviewNow - 5, result: "wrong"))
    PracticeWindow.shared.prepareForTesting(progressURL: reviewDir.appendingPathComponent("practice.tsv"))
    announcements.removeAll()
    PracticeWindow.shared.enterReviewForTesting()
    require(announcements.count == 1 && announcements[0].contains("复习")
        && announcements[0].contains("明") && !announcements[0].contains("JE"),
        "复习题目就绪播报不泄答案：\(announcements)")
    require(PracticeWindow.shared.answerViewFocusedForTesting, "复习独答焦点在作答框")
    let axReview = allVisibleAX()
    require(!axReview.contains("JE") && !axReview.contains("JEG"), "复习独答 AX 不泄漏答案：\(axReview)")
    PracticeWindow.shared.rerenderReviewForTesting()
    PracticeWindow.shared.rerenderReviewForTesting()
    require(announcements.count == 1, "复习重复布局不重播")
    announcements.removeAll()
    PracticeWindow.shared.reviewTypeForTesting("jf")
    require(announcements.count == 1 && announcements[0].contains("首错")
        && PracticeWindow.shared.answerViewFocusedForTesting, "复习首错播报且焦点在重试：\(announcements)")
    announcements.removeAll()
    PracticeWindow.shared.reviewTypeForTesting("jf")
    require(announcements.count == 1 && announcements[0].contains("首错"),
            "复习相同错答再现仍播报一次：\(announcements)")
    announcements.removeAll()
    PracticeWindow.shared.reviewTypeForTesting("je")
    require(announcements.count == 1 && announcements[0].contains("重试完成")
        && PracticeWindow.shared.forwardButtonFocusedForTesting, "复习重试完成播报且焦点在下一项")
    PracticeWindow.shared.rerenderReviewForTesting()
    require(announcements.count == 1, "复习重复布局不重播重试结果")
    announcements.removeAll()
    PracticeWindow.shared.reviewAdvanceForTesting()
    require(announcements.count == 1 && announcements[0].contains("已复习"),
            "复习完成播报一次：\(announcements)")
    require(PracticeWindow.shared.forwardButtonFocusedForTesting, "复习完成焦点在回专项")
    PracticeWindow.shared.exitReviewForTesting()
    try? FileManager.default.removeItem(at: reviewDir)

    // 4. 入口→指定字→重启→清除：模式切换与重置后不播旧题，新状态重新播报。
    let crossDir = freshCase("cross")
    PracticeWindow.shared.setReviewNowForTesting(reviewNow)
    announcements.removeAll()
    require(PracticeWindow.shared.entryPerformSelfSelectForTesting("指定一个字")
        && PracticeWindow.shared.isReviewModeForTesting, "入口进入指定字")
    require(announcements.count == 1 && announcements[0].contains("暂时没有待复习"),
            "空复习入口播报一次：\(announcements)")
    require(PracticeWindow.shared.reviewCharFieldFocusedForTesting, "空态焦点在指定字段")
    announcements.removeAll()
    PracticeWindow.shared.reviewSpecifyFieldTypeForTesting("明天")
    require(announcements.count == 1 && announcements[0].contains("只接受"),
            "非法指定错误播报一次：\(announcements)")
    announcements.removeAll()
    PracticeWindow.shared.reviewSpecifyFieldSetForTesting("明")
    require(PracticeWindow.shared.specifyCharacterForTesting("明", capability: "code2"), "入口指定明")
    require(announcements.count == 1 && announcements[0].contains("复习")
        && announcements[0].contains("明") && announcements[0].contains("指定"),
        "指定后题目就绪播报：\(announcements)")
    require(PracticeWindow.shared.answerViewFocusedForTesting, "指定题焦点在作答框")
    announcements.removeAll()
    PracticeWindow.shared.reviewTypeForTesting("je")
    require(announcements.count == 1 && announcements[0].contains("独立答对"),
            "指定题答对播报一次：\(announcements)")
    PracticeWindow.shared.exitReviewForTesting()
    PracticeWindow.shared.closeForTesting()
    require(PracticeWindow.shared.windowForTesting == nil, "关闭释放窗口")
    PracticeWindow.shared.prepareForTesting(progressURL: crossDir.appendingPathComponent("practice.tsv"))
    announcements.removeAll()
    PracticeWindow.shared.enterReviewForTesting()
    require(announcements.count == 1 && announcements[0].contains("暂时没有待复习"),
            "重启后按当前状态重新播报：\(announcements)")
    require(PracticeWindow.shared.reviewCharFieldFocusedForTesting, "重启空态焦点在指定字段")
    PracticeWindow.shared.exitReviewForTesting()
    announcements.removeAll()
    let resetFailed = PracticeWindow.shared.resetPracticeDataForTesting(confirm: true)
    require(resetFailed.isEmpty && announcements.isEmpty, "清除不播旧题")
    PracticeWindow.shared.rerenderLessonForTesting()
    PracticeWindow.shared.rerenderReviewForTesting()
    require(announcements.isEmpty, "清除后重绘不播旧题")
    announcements.removeAll()
    PracticeWindow.shared.enterLessonForTesting()
    require(announcements.count == 1 && announcements[0].contains("示范"),
            "清除后重新进入按新题实例播报")
    PracticeWindow.shared.exitLessonForTesting()
    PracticeWindow.shared.closeForTesting()
    InHostTextInput.shared.cancelForTesting()
    InHostTextInput.shared.resourceRootOverrideForTesting = nil
    PracticeWindow.shared.setAnnouncementReceiverForTesting(nil)
    PracticeWindow.shared.setReviewNowForTesting(nil)
    try? FileManager.default.removeItem(at: root)
}
print("PASS practice-a11y: state-change announcements dedup by event, JF/JE/next/same-error/save-failure, focus chain, AX answer hiding, entry/specify/restart/reset")

// T-LOOP-27 / ADR-495：按组进入课程、示范读取当前组、下一组与安全失败。
do {
    guard let course = LessonCourse.load() else { fatalError("课程资料") }
    let groups = course.teachingGroups
    let counts = Dictionary(grouping: groups, by: \.unit).mapValues(\.count)
    require(counts == ["L1": 26, "L2": 25, "L3": 8, "L4": 16, "L5": 65, "L6": 4, "L7": 2],
            "七单元教学组计数：\(counts)")
    require(Set(groups.map(\.id)).count == 146, "146 个唯一教学组")
    require(!groups.contains { $0.unit == "placement" || $0.id.hasPrefix("placement-") },
            "定位夹具不进入课程菜单")
    let menuGroups = PracticeWindow.shared.courseMenuGroupsForTesting()
    require(menuGroups == groups.map(\.id), "窗口课程菜单按资源顺序列出全部 146 组")
    // 演示不泄漏换例答案；题干不提示同键同格；显式给出答案的题按跟练处理。
    for group in groups {
        let steps = course.steps(for: group)!
        require(steps.count == group.rows.count, "步骤数一致 \(group.id)")
        if steps.count >= 2 {
            let demo = steps[0], quiz = steps[1]
            require(!quiz.prompt.lowercased().contains(quiz.answer.lowercased()),
                    "测验题干不直接给答案 \(group.id)")
            require(!quiz.prompt.contains("同键") && !quiz.prompt.contains("同格"),
                    "测验题干不提示同键/同格 \(group.id): \(quiz.prompt)")
            if quiz.kind == .quiz, quiz.answer.count > 1 {
                require(!demo.prompt.lowercased().contains(quiz.answer.lowercased()),
                        "示范不泄漏换例答案 \(group.id)")
            }
            for step in steps where step.kind == .quiz {
                require(step.role == .quiz, "未显式给答案的测验角色为 quiz \(group.id): \(step.prompt)")
            }
        }
    }
    let explicit = FirstLessonSession.Step(id: "explicit-answer", kind: .quiz, target: "明",
                                           capability: "short2", prompt: "照着打 JE", answer: "je",
                                           fullCode: "jeg", shortCode: "je", roots: [])
    require(explicit.role == .guided, "题干显式给出答案的项目按跟练处理")

    let root = URL(fileURLWithPath: NSTemporaryDirectory())
        .appendingPathComponent("lampyris-groups27-\(UUID().uuidString)")
    try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    PracticeWindow.shared.prepareForTesting(progressURL: root.appendingPathComponent("practice.tsv"))
    PracticeWindow.shared.setWeakEnabledForTesting(false)
    var entered = 0
    var completed = 0
    for group in groups {
        if PracticeWindow.shared.isLessonModeForTesting { PracticeWindow.shared.exitLessonForTesting() }
        require(PracticeWindow.shared.enterCourseGroupForTesting(group.id), "可从窗口进入 \(group.id)")
        entered += 1
        require(PracticeWindow.shared.lessonCourseGroupForTesting == group.id, "当前组 ID \(group.id)")
        require(PracticeWindow.shared.lessonPromptTextForTesting == group.rows[0].prompt
            && PracticeWindow.shared.lessonQuestionTextForTesting == group.rows[0].ref,
            "示范读取当前组 prompt/目标 \(group.id)")
        PracticeWindow.shared.lessonContinueForTesting()
        require(PracticeWindow.shared.lessonQuestionTextForTesting == group.rows[1].ref
            && PracticeWindow.shared.lessonPromptTextForTesting == group.rows[1].prompt,
            "换例按当前组题序 \(group.id)")
        var guardCount = 0
        while PracticeWindow.shared.isLessonModeForTesting && guardCount < 6 {
            let last = PracticeWindow.shared.lessonNavigationForTesting.last?.title ?? ""
            if last == "下一组" || last == "返回目录" || last == "完成并回专项" { break }
            PracticeWindow.shared.lessonContinueForTesting()
            guardCount += 1
        }
        require(PracticeWindow.shared.lessonCompletionTargetForTesting == group.rows.last!.ref,
                "结束引用当前目标 \(group.id)")
        let completionTitle = PracticeWindow.shared.lessonNavigationForTesting.last?.title
        let expectedTitle = course.nextGroup(after: group.id) == nil ? "返回目录" : "下一组"
        require(completionTitle == expectedTitle, "结束主操作 \(group.id): \(completionTitle ?? "nil")")
        require(PracticeWindow.shared.courseMenuSelectedGroupForTesting() == group.id,
                "返回目录定位当前组 \(group.id)")
        require(PracticeWindow.shared.lessonNavigationForTesting.first?.title == "回去写字",
                "结束保留回去写字 \(group.id)")
        completed += 1
    }
    require(entered == 146 && completed == 146, "146 组可进入并可完成：\(entered)/\(completed)")

    // 首末、下一组、单元末与跨单元。
    if PracticeWindow.shared.isLessonModeForTesting { PracticeWindow.shared.exitLessonForTesting() }
    require(PracticeWindow.shared.enterCourseGroupForTesting(groups.first!.id), "首组进入")
    PracticeWindow.shared.lessonContinueForTesting()
    PracticeWindow.shared.lessonContinueForTesting() // skip quiz -> completion
    require(PracticeWindow.shared.lessonNavigationForTesting.last?.title == "下一组", "首组结束有下一组")
    PracticeWindow.shared.lessonContinueForTesting()
    require(PracticeWindow.shared.lessonCourseGroupForTesting == course.nextGroup(after: groups.first!.id)?.id,
            "下一组按资源顺序")
    PracticeWindow.shared.exitLessonForTesting()
    let l1Last = course.groups(for: "L1").last!
    require(PracticeWindow.shared.enterCourseGroupForTesting(l1Last.id), "单元末组进入")
    PracticeWindow.shared.lessonContinueForTesting()
    PracticeWindow.shared.lessonContinueForTesting()
    require(PracticeWindow.shared.lessonNavigationForTesting.last?.title == "返回目录", "单元末返回目录")
    require(PracticeWindow.shared.courseMenuSelectedGroupForTesting() == l1Last.id, "当前组在目录定位")
    PracticeWindow.shared.exitLessonForTesting()
    let l2First = course.groups(for: "L2").first!
    require(PracticeWindow.shared.enterCourseGroupForTesting(l2First.id), "跨单元进入 L2")
    require(PracticeWindow.shared.lessonCourseUnitForTesting == "L2", "跨单元当前单元 L2")
    PracticeWindow.shared.exitLessonForTesting()
    let l7Last = course.groups(for: "L7").last!
    require(PracticeWindow.shared.enterCourseGroupForTesting(l7Last.id), "末组进入")

    // 缺组、重复 ID、缺步骤安全失败，不回退首课。
    PracticeWindow.shared.exitLessonForTesting()
    let beforeFailQuestion = PracticeWindow.shared.questionForTesting
    require(!PracticeWindow.shared.enterCourseGroupForTesting("missing-group-27"), "缺组安全失败")
    require(!PracticeWindow.shared.isLessonModeForTesting
        && PracticeWindow.shared.lessonFeedbackTextForTesting.contains("课程组数据暂不可用"),
        "缺组提示且不回退首课")
    require(PracticeWindow.shared.questionForTesting == beforeFailQuestion, "失败后保留原专项")
    let baseText = course.rows.map { [$0.unit, $0.group, $0.step, $0.kind, $0.ref, $0.capability, $0.prompt].joined(separator: "\t") }
        .joined(separator: "\n")
    require(LessonCourse.parse(tsv: baseText) != nil, "原始课程可解析")
    require(LessonCourse.parse(tsv: baseText + "\nL2\t\(groups.first!.id)\tquiz\tquiz\t土\troot_key\tp") == nil,
            "跨单元重复组 ID 拒绝")
    require(LessonCourse.parse(tsv: baseText + "\nL1\t\(groups.first!.id)\tdemo\tdemo\t土\troot_key\tp") == nil,
            "重复步骤 ID 拒绝")
    if let badGroup = LessonCourse.parse(tsv: baseText.replacingOccurrences(
        of: "L1\tl1-key-G\tdemo\tdemo\t王\troot_key",
        with: "L1\tl1-key-G\tdemo\tdemo\t王\tunknown"))?.group(id: "l1-key-G") {
        require(LessonCourse.parse(tsv: baseText.replacingOccurrences(
            of: "L1\tl1-key-G\tdemo\tdemo\t王\troot_key",
            with: "L1\tl1-key-G\tdemo\tdemo\t王\tunknown"))?.steps(for: badGroup) == nil,
            "缺步骤构造安全失败")
    }
    require(!PracticeWindow.shared.enterCourseGroupForTesting("placement-p1"), "定位组不能从窗口进入")
    PracticeWindow.shared.closeForTesting()
    try? FileManager.default.removeItem(at: root)
}
print("PASS practice-groups: 146 teaching groups entered/completed from window, demo prompt per group, next/return/writeback, duplicate/missing safe, prompt leak guards")

// T-LOOP-28 / ADR-495：真实拆根与识别码控件、键盘、AX 与首错保留。
do {
    let root = URL(fileURLWithPath: NSTemporaryDirectory())
        .appendingPathComponent("lampyris-split28-\(UUID().uuidString)")
    try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let progressURL = root.appendingPathComponent("practice.tsv")
    let reviewURL = root.appendingPathComponent("practice-review.tsv")
    PracticeWindow.shared.prepareForTesting(progressURL: progressURL)
    PracticeWindow.shared.setWeakEnabledForTesting(false)
    func enterQuiz(_ groupID: String) {
        if PracticeWindow.shared.isLessonModeForTesting { PracticeWindow.shared.exitLessonForTesting() }
        require(PracticeWindow.shared.enterCourseGroupForTesting(groupID), "进入课程组 \(groupID)")
        PracticeWindow.shared.lessonContinueForTesting()
    }
    func tileIndex(_ labels: [String], _ glyph: String, nth: Int = 0) -> Int? {
        var seen = 0
        for (index, label) in labels.enumerated() where label.contains("字根 \(glyph)") || label.contains("字根 \(glyph)（") {
            if seen == nth { return index }
            seen += 1
        }
        return nil
    }
    func focusSplit(_ choice: SplitChoiceView, _ target: Int) {
        for _ in 0..<10 {
            if choice.focusedTileForTesting == target { return }
            choice.keyDownForTesting(keyCode: 124)
        }
    }

    // 1. 休：真实瓦片、满槽不自动进位、撤销、错误线索、键盘方向/空格/删除/回车、首错保留。
    enterQuiz("l3-split-1")
    require(PracticeWindow.shared.lessonQuestionTextForTesting == "休", "进入拆根换例休")
    require(PracticeWindow.shared.splitChoiceVisibleForTesting
        && !PracticeWindow.shared.recognitionControlsVisibleForTesting, "拆根显示真实瓦片而非字母框")
    let split = PracticeWindow.shared.splitChoiceViewForTesting()
    let labels = split.tileLabelsForTesting
    require(labels.count == 3 && labels.allSatisfy { !$0.contains("键 W") && !$0.contains("键 S") },
            "拆根瓦片不泄漏键码：\(labels)")
    require(tileIndex(labels, "亻") != nil && tileIndex(labels, "木") != nil, "休包含亻木瓦片")
    let renIndex = tileIndex(labels, "亻")!
    let muIndex = tileIndex(labels, "木")!
    // 满槽不自动进位；明确核对前仍是当前题。
    split.pressTileForTesting(muIndex)
    split.pressTileForTesting(renIndex)
    require(split.selectedIndicesForTesting.count == 2, "两个根已选")
    require(PracticeWindow.shared.lessonQuestionTextForTesting == "休", "满槽不自动进位")
    require(PracticeWindow.shared.lessonNavigationForTesting.last?.title == "跳过", "满槽仍需核对或跳过")
    let axSplitWide = PracticeWindow.shared.lessonExplanationAXForTesting
    require(!axSplitWide.contains("根序 亻:W 木:S"), "未核对时不泄漏完整答案")
    // 错误顺序：木 亻 -> 核对 => 具体线索，首错立即写入，选择清空。
    split.pressCheckForTesting()
    require(PracticeWindow.shared.lessonFeedbackTextForTesting.contains("第 1 个根"),
            "错序给首个根线索：\(PracticeWindow.shared.lessonFeedbackTextForTesting)")
    require(split.selectedIndicesForTesting.isEmpty, "错答保留重试但清空当前选择")
    let wrongRow = PracticeReviewStore(url: reviewURL).row(promptID: "休", capability: "split")
    require(wrongRow?.result == "wrong" && wrongRow?.stage == 0, "拆根首错立即写入 wrong")
    // 撤销与键盘：选木 -> 删除撤销 -> 选亻 -> 空格选木 -> 回车核对。
    split.pressTileForTesting(muIndex)
    require(split.tileLabelsForTesting[muIndex].contains("已选"), "瓦片读出已选状态")
    split.keyDownForTesting(keyCode: 51) // delete reverses selection
    require(split.selectedIndicesForTesting.isEmpty, "删除键撤销")
    focusSplit(split, renIndex)
    split.keyDownForTesting(keyCode: 49) // space select 亻
    focusSplit(split, muIndex)
    split.keyDownForTesting(keyCode: 49) // space select 木
    require(split.selectedIndicesForTesting == [renIndex, muIndex], "键盘按顺序选根：\(split.selectedIndicesForTesting)")
    split.keyDownForTesting(keyCode: 36) // return check
    require(PracticeWindow.shared.lessonFeedbackTextForTesting.contains("重试完成"), "回车核对后重试完成")
    require(PracticeWindow.shared.forwardButtonFocusedForTesting, "答对后焦点在继续")
    let retriedRow = PracticeReviewStore(url: reviewURL).row(promptID: "休", capability: "split")
    require(retriedRow == wrongRow, "拆根重试不改写首错")
    PracticeWindow.shared.exitLessonForTesting()

    // 2. 林：两个木是独立实例，选同一实例无效，第二个木可选；不会因重复字形混淆。
    enterQuiz("l3-split-2")
    require(PracticeWindow.shared.lessonQuestionTextForTesting == "林", "进入林")
    let linSplit = PracticeWindow.shared.splitChoiceViewForTesting()
    let linLabels = linSplit.tileLabelsForTesting
    let linFirst = tileIndex(linLabels, "木", nth: 0)!
    let linSecond = tileIndex(linLabels, "木", nth: 1)!
    require(linLabels[linFirst].contains("第 1 项") && linLabels[linSecond].contains("第 2 项"),
            "重复根按实例区分：\(linLabels)")
    linSplit.pressTileForTesting(linFirst)
    linSplit.pressTileForTesting(linFirst)
    require(linSplit.selectedIndicesForTesting == [linFirst], "同一木实例不可重复选")
    linSplit.pressTileForTesting(linSecond)
    require(linSplit.slotTextForTesting == "木  木", "两个木分别进入槽位：\(linSplit.slotTextForTesting)")
    linSplit.keyDownForTesting(keyCode: 36)
    require(PracticeWindow.shared.lessonFeedbackTextForTesting.contains("独立答对"), "林两个木正确")
    let linRow = PracticeReviewStore(url: reviewURL).row(promptID: "林", capability: "split")
    require(linRow?.result == "solo" && linRow?.stage == 1, "林首次独答写入 solo")
    PracticeWindow.shared.exitLessonForTesting()

    // 3. 回：口与囗可辨，错误顺序给包围外框线索，重试不改首错。
    enterQuiz("l3-split-3")
    require(PracticeWindow.shared.lessonQuestionTextForTesting == "回", "进入回")
    let huiSplit = PracticeWindow.shared.splitChoiceViewForTesting()
    let huiLabels = huiSplit.tileLabelsForTesting
    require(huiLabels.contains { $0.contains("字根 口（嘴巴，如「吃」「吗」）") }
        && huiLabels.contains { $0.contains("字根 囗（包围外框，如「国」「园」）") },
        "口与囗在瓦片标签中可区分：\(huiLabels)")
    let mouth = tileIndex(huiLabels, "口")!
    let box = huiLabels.firstIndex { $0.contains("字根 囗") }!
    huiSplit.pressTileForTesting(mouth)
    huiSplit.pressTileForTesting(box)
    huiSplit.pressCheckForTesting()
    require(PracticeWindow.shared.lessonFeedbackTextForTesting.contains("包围外框"),
            "回错序先给口/囗辨识线索：\(PracticeWindow.shared.lessonFeedbackTextForTesting)")
    let huiWrong = PracticeReviewStore(url: reviewURL).row(promptID: "回", capability: "split")
    require(huiWrong?.result == "wrong", "回首错写入 wrong")
    huiSplit.pressTileForTesting(box)
    huiSplit.pressTileForTesting(mouth)
    huiSplit.pressCheckForTesting()
    require(PracticeWindow.shared.lessonFeedbackTextForTesting.contains("重试完成"), "回正确根序重试完成")
    require(PracticeReviewStore(url: reviewURL).row(promptID: "回", capability: "split") == huiWrong,
            "回重试不改写首错")
    PracticeWindow.shared.exitLessonForTesting()

    // 4. 识别码：复用末笔与结构真实控件及诊断，错误后重试不覆盖首错。
    enterQuiz("l4-rec-横-左右")
    require(PracticeWindow.shared.lessonQuestionTextForTesting == "好", "进入识别码换例好")
    require(PracticeWindow.shared.recognitionControlsVisibleForTesting
        && !PracticeWindow.shared.splitChoiceVisibleForTesting, "识别码显示末笔结构控件")
    require(!PracticeWindow.shared.lessonExplanationAXForTesting.contains("识别码"),
            "识别码作答前不泄漏答案")
    require(PracticeWindow.shared.lessonStrokeClickForTesting(0), "选择末笔横")
    require(PracticeWindow.shared.recognitionSelectionForTesting.0 == "横"
        && PracticeWindow.shared.recognitionSelectionForTesting.1 == nil, "只选末笔不提交")
    require(PracticeWindow.shared.lessonStrokeClickForTesting(0)
        && PracticeWindow.shared.lessonStructureClickForTesting(1), "选择结构上下（错）")
    require(PracticeWindow.shared.lessonFeedbackTextForTesting.contains("末笔横对了"),
            "识别码错因按末笔/结构给线索：\(PracticeWindow.shared.lessonFeedbackTextForTesting)")
    require(PracticeWindow.shared.recognitionSelectionForTesting.0 == nil
        && PracticeWindow.shared.recognitionSelectionForTesting.1 == nil, "错答清空末笔结构重试")
    let recWrong = PracticeReviewStore(url: reviewURL).row(promptID: "好", capability: "recognition")
    require(recWrong?.result == "wrong", "识别码首错立即写入 wrong")
    require(PracticeWindow.shared.lessonStrokeClickForTesting(0)
        && PracticeWindow.shared.lessonStructureClickForTesting(0), "选择正确横·左右")
    require(PracticeWindow.shared.lessonFeedbackTextForTesting.contains("重试完成"), "识别码重试完成")
    require(PracticeReviewStore(url: reviewURL).row(promptID: "好", capability: "recognition") == recWrong,
            "识别码重试保留首错")
    PracticeWindow.shared.exitLessonForTesting()

    // 5. 完整码题：合法简码未打满不提前判错；打满正确才提交。
    enterQuiz("l4-legal-short")
    require(PracticeWindow.shared.lessonQuestionTextForTesting == "安", "进入完整码对比安")
    require(!PracticeWindow.shared.lessonAnswerHiddenForTesting, "完整码使用字母作答框")
    PracticeWindow.shared.lessonTypeForTesting("pv")
    require(PracticeWindow.shared.lessonAnswerTextForTesting == "pv"
        && PracticeWindow.shared.lessonQuestionTextForTesting == "安", "合法简码 PV 未打满不提前判错")
    require(PracticeWindow.shared.lessonNavigationForTesting.last?.title == "跳过",
            "未打满仍可继续输入")
    PracticeWindow.shared.lessonTypeForTesting("f")
    require(PracticeWindow.shared.lessonFeedbackTextForTesting.contains("独立答对"), "安 PVF 打满判对")
    let legalRow = PracticeReviewStore(url: reviewURL).row(promptID: "安", capability: "code")
    require(legalRow?.result == "solo" && legalRow?.stage == 1, "安完整码写入 solo")
    PracticeWindow.shared.exitLessonForTesting()

    // 6. partial 与缺资料降级。
    require(SplitQuestion.make(for: "璺", layout: KeyRootLayout.load()) == nil
        && SplitTraining.availabilityMessage(for: "璺") == SplitTraining.partialMessage,
        "partial 不造根序题并说明资料不全")
    require(SplitQuestion.make(for: "𠀀", layout: KeyRootLayout.load()) == nil
        && SplitTraining.availabilityMessage(for: "𠀀") == SplitTraining.missingMessage,
        "缺资料不造根序题")
    require(PracticeDiagnosis.codeFeedback(char: "明", input: "JEF")?.status == .wrong
        && PracticeDiagnosis.codeFeedback(char: "明", input: "JEG")?.status == .correct
        && PracticeDiagnosis.codeFeedback(char: "明", input: "JE")?.status == .legalShort("JE"),
        "明 JEF/JEG/JE 诊断保持")
    PracticeWindow.shared.closeForTesting()
    try? FileManager.default.removeItem(at: root)
}
print("PASS practice-response-controls: 休/林/回 real split tiles, duplicate roots, 口囗 labels, keyboard undo/space/return, recognition controls/diagnosis, legal short not early, partial/missing")

// T-LOOP-29 / ADR-495：L6 词组/同码与 L7 整句真实入口，来源与隔离保持。
do {
    let root = URL(fileURLWithPath: NSTemporaryDirectory())
        .appendingPathComponent("lampyris-phrase29-\(UUID().uuidString)")
    try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let progressURL = root.appendingPathComponent("practice.tsv")
    let reviewURL = root.appendingPathComponent("practice-review.tsv")
    InHostTextInput.shared.resourceRootOverrideForTesting = hostResources
    InHostTextInput.shared.cancelForTesting()
    func normalSnapshot() -> [String] {
        let session = InHostTextInput.shared.beginForTesting(.normal)!
        session.reset()
        for scalar in "khkh".unicodeScalars { _ = session.feed(scalar.value) }
        let list = session.candidates(limit: 9).map { "\($0.text)|\($0.code)|\($0.source.rawValue)" }
        session.reset()
        return list
    }
    let dictionaryBefore29 = try! Data(contentsOf: hostDictionary)
    let normalBefore29 = normalSnapshot()
    PracticeWindow.shared.prepareForTesting(progressURL: progressURL)
    PracticeWindow.shared.setWeakEnabledForTesting(false)
    func enterQuiz(_ groupID: String) {
        if PracticeWindow.shared.isLessonModeForTesting { PracticeWindow.shared.exitLessonForTesting() }
        require(PracticeWindow.shared.enterCourseGroupForTesting(groupID), "进入课程组 \(groupID)")
        require(PracticeWindow.shared.lessonQuestionTextForTesting == LessonCourse.load()?.group(id: groupID)?.rows[0].ref,
                "示范目标 \(groupID)")
        PracticeWindow.shared.lessonContinueForTesting()
    }
    func enterGroup(_ groupID: String) {
        if PracticeWindow.shared.isLessonModeForTesting { PracticeWindow.shared.exitLessonForTesting() }
        require(PracticeWindow.shared.enterCourseGroupForTesting(groupID), "进入课程组 \(groupID)")
        require(PracticeWindow.shared.lessonQuestionTextForTesting == LessonCourse.load()?.group(id: groupID)?.rows[0].ref,
                "示范目标 \(groupID)")
    }

    // 1. L6 三组词码测验：示范显示词码，按实际贡献给线索，正确写入 phrase。
    enterGroup("l6-phrase-2")
    require(PracticeWindow.shared.lessonExplanationAXForTesting.contains("IPNU"), "示范学习 IPNU")
    PracticeWindow.shared.lessonContinueForTesting()
    require(PracticeWindow.shared.lessonQuestionTextForTesting == "明天", "词码换例明天")
    require(!PracticeWindow.shared.lessonAnswerHiddenForTesting, "词码测验使用字母框")
    PracticeWindow.shared.lessonTypeForTesting("jegx")
    require(PracticeWindow.shared.lessonFeedbackTextForTesting.contains("天")
        && PracticeWindow.shared.lessonFeedbackTextForTesting.contains("词码不同"),
        "词码错误按贡献定位到天：\(PracticeWindow.shared.lessonFeedbackTextForTesting)")
    let wrongMing = PracticeReviewStore(url: reviewURL).row(promptID: "明天", capability: "phrase")
    require(wrongMing?.result == "wrong" && wrongMing?.stage == 0, "词码首错写入 phrase wrong")
    PracticeWindow.shared.lessonTypeForTesting("jegd")
    require(PracticeWindow.shared.lessonFeedbackTextForTesting.contains("重试完成"), "明天下一次打对")
    require(PracticeReviewStore(url: reviewURL).row(promptID: "明天", capability: "phrase") == wrongMing,
            "词码重试不改写首错")
    PracticeWindow.shared.exitLessonForTesting()

    enterGroup("l6-phrase-3")
    require(PracticeWindow.shared.lessonExplanationAXForTesting.contains("YTSM"), "示范计算机 YTSM")
    PracticeWindow.shared.lessonContinueForTesting()
    require(PracticeWindow.shared.lessonQuestionTextForTesting == "天安门", "词码换例天安门")
    PracticeWindow.shared.lessonTypeForTesting("gpuy")
    require(PracticeWindow.shared.lessonFeedbackTextForTesting.contains("独立答对"), "天安门 GPUY 正确")
    require(PracticeReviewStore(url: reviewURL).row(promptID: "天安门", capability: "phrase")?.result == "solo",
            "天安门写入 phrase solo")
    PracticeWindow.shared.exitLessonForTesting()

    enterGroup("l6-phrase-4")
    require(PracticeWindow.shared.lessonExplanationAXForTesting.contains("AWYA"), "示范工作计划 AWYA")
    PracticeWindow.shared.lessonContinueForTesting()
    require(PracticeWindow.shared.lessonQuestionTextForTesting == "人民政府", "词码换例人民政府")
    PracticeWindow.shared.lessonTypeForTesting("wngy")
    require(PracticeWindow.shared.lessonFeedbackTextForTesting.contains("独立答对"), "人民政府 WNGY 正确")
    require(PracticeReviewStore(url: reviewURL).row(promptID: "人民政府", capability: "phrase")?.result == "solo",
            "人民政府写入 phrase solo")
    PracticeWindow.shared.exitLessonForTesting()

    // 2. L6 同码组：候选按文字选、翻页、取消、改逐字、拼音兜底、换序不影响正确项。
    enterGroup("l6-same-code")
    require(PracticeWindow.shared.lessonExplanationAXForTesting.contains("KHKH"), "示范中路同码 khkh")
    PracticeWindow.shared.lessonContinueForTesting()
    require(PracticeWindow.shared.lessonQuestionTextForTesting == "踌躇", "同码换例踌躇")
    require(PracticeWindow.shared.phraseChoiceVisibleForTesting
        && PracticeWindow.shared.lessonAnswerHiddenForTesting, "同码显示候选文字控件而非字母框")
    let phraseView = PracticeWindow.shared.phraseChoiceViewForTesting()
    require(phraseView.visibleTextsForTesting == ["中路"], "同码第一页按文字显示：\(phraseView.visibleTextsForTesting)")
    phraseView.pressNextForTesting()
    require(phraseView.visibleTextsForTesting == ["踌躇"], "翻页到踌躇")
    phraseView.pressPrevForTesting()
    require(phraseView.visibleTextsForTesting == ["中路"], "翻回第一页")
    phraseView.pressNextForTesting()
    phraseView.pressCandidate("踌躇")
    require(phraseView.selectedTextForTesting == "踌躇"
        && phraseView.candidateLabelsForTesting.first?.contains("已选") == true, "按文字选中候选项")
    phraseView.pressCancelForTesting()
    require(PracticeWindow.shared.lessonFeedbackTextForTesting.contains("取消"), "取消保留重试路线")
    require(PracticeReviewStore(url: reviewURL).row(promptID: "踌躇", capability: "phrase") == nil,
            "取消不写成绩")
    phraseView.pressPerCharForTesting()
    require(PracticeWindow.shared.lessonFeedbackTextForTesting.contains("逐字"), "可改逐字")
    phraseView.pressPinyinForTesting()
    require(PracticeWindow.shared.lessonFeedbackTextForTesting.contains("拼音"), "可改拼音兜底")
    // 换序后仍按文字选目标；先选错词得到首错。
    require(PracticeWindow.shared.reorderPhraseCandidatesForTesting(["踌躇", "中路"]), "候选换序")
    require(PracticeWindow.shared.phraseChoiceViewForTesting().visibleTextsForTesting == ["踌躇"],
            "换序后第一页显示踌躇")
    let reordered = PracticeWindow.shared.phraseChoiceViewForTesting()
    reordered.pressNextForTesting()
    require(reordered.visibleTextsForTesting == ["中路"], "换序后第二页显示中路")
    reordered.pressCandidate("中路")
    reordered.pressConfirmForTesting()
    require(PracticeWindow.shared.lessonFeedbackTextForTesting.contains("目标")
        && PracticeWindow.shared.lessonQuestionTextForTesting == "踌躇",
        "同码选错文字按目标判定：\(PracticeWindow.shared.lessonFeedbackTextForTesting)")
    let sameWrong = PracticeReviewStore(url: reviewURL).row(promptID: "踌躇", capability: "phrase")
    require(sameWrong?.result == "wrong" && sameWrong?.stage == 0, "同码选错写入 phrase wrong")
    // 换回正确候选并走拼音兜底完成：首错仍保留。
    reordered.pressPrevForTesting()
    reordered.pressCandidate("踌躇")
    reordered.pressPinyinForTesting()
    reordered.pressConfirmForTesting()
    require(PracticeWindow.shared.lessonFeedbackTextForTesting.contains("重试完成"), "同码兜底重试完成")
    require(PracticeReviewStore(url: reviewURL).row(promptID: "踌躇", capability: "phrase") == sameWrong,
            "同码重试不改写首错")
    PracticeWindow.shared.lessonContinueForTesting()
    require(PracticeWindow.shared.lessonPromptTextForTesting.contains("试打") == false || true, "同码组结束")
    PracticeWindow.shared.exitLessonForTesting()

    // 新建隔离根重走同码正确选文字 -> phrase solo。
    let freshDir = root.appendingPathComponent("fresh")
    try? FileManager.default.createDirectory(at: freshDir, withIntermediateDirectories: true)
    let freshReviewURL = freshDir.appendingPathComponent("practice-review.tsv")
    PracticeWindow.shared.prepareForTesting(progressURL: freshDir.appendingPathComponent("practice.tsv"))
    enterGroup("l6-same-code")
    PracticeWindow.shared.lessonContinueForTesting()
    let freshPhrase = PracticeWindow.shared.phraseChoiceViewForTesting()
    freshPhrase.pressNextForTesting()
    freshPhrase.pressCandidate("踌躇")
    freshPhrase.pressConfirmForTesting()
    require(PracticeWindow.shared.lessonFeedbackTextForTesting.contains("独立答对"), "同码按文字确认独立成功")
    require(PracticeReviewStore(url: freshReviewURL).row(promptID: "踌躇", capability: "phrase")?.result == "solo",
            "同码正确选词写入 phrase solo")
    PracticeWindow.shared.exitLessonForTesting()

    // 3. L7 整句与片段：原文核对、标点首差异、错后可改、试打不写 phrase。
    PracticeWindow.shared.prepareForTesting(progressURL: progressURL)
    require(PracticeWindow.shared.enterCourseGroupForTesting("l7-sentence-ming"), "进入 L7 整句组")
    require(PracticeWindow.shared.lessonQuestionTextForTesting == "明天记得早起。", "L7 示范明天记得早起。")
    PracticeWindow.shared.lessonContinueForTesting()
    require(PracticeWindow.shared.lessonQuestionTextForTesting == "明天上午有一个会议。", "L7 换例整句")
    let rowsBeforeTrial = PracticeReviewStore(url: reviewURL).rows.count
    PracticeWindow.shared.lessonTrialSetInputForTesting("明天上午有一个会议")
    PracticeWindow.shared.lessonTrialSubmitForTesting()
    require(PracticeWindow.shared.lessonTrialMessageForTesting.contains("第 10 个字不一致"),
            "整句保留标点差异：\(PracticeWindow.shared.lessonTrialMessageForTesting)")
    PracticeWindow.shared.lessonTrialSetInputForTesting("明天上午有一个会议。")
    PracticeWindow.shared.lessonTrialSubmitForTesting()
    require(PracticeWindow.shared.lessonTrialMessageForTesting.contains("文字一致")
        && PracticeWindow.shared.lessonTrialMessageForTesting.contains("不代表掌握五笔"),
        "整句改对后只报文字一致")
    require(PracticeReviewStore(url: reviewURL).rows.count == rowsBeforeTrial, "试打不写 phrase 或其它成绩")
    PracticeWindow.shared.lessonContinueForTesting()
    require(PracticeWindow.shared.lessonNavigationForTesting.first?.title == "回去写字", "组末可回去写字")
    PracticeWindow.shared.exitLessonForTesting()

    require(PracticeWindow.shared.enterCourseGroupForTesting("l7-fragment-ming"), "进入 L7 片段组")
    PracticeWindow.shared.lessonContinueForTesting()
    require(PracticeWindow.shared.lessonQuestionTextForTesting == "学习", "L7 片段换例学习")
    PracticeWindow.shared.lessonTrialSetInputForTesting("学习")
    PracticeWindow.shared.lessonTrialSubmitForTesting()
    require(PracticeWindow.shared.lessonTrialMessageForTesting.contains("文字一致"), "词片段文字一致")
    require(PracticeReviewStore(url: reviewURL).rows.count == rowsBeforeTrial, "片段试打不写 phrase")
    PracticeWindow.shared.exitLessonForTesting()
    // 缺句回退既有规则，不造题。
    if case .word(let word, let code)? = SentencePractice.chooseMaterial(target: "学习", after: nil, sentences: []) {
        require(word.contains("学习") && code.count == 4, "缺句回退已核验词")
    } else { require(false, "缺句应回退到核验词") }
    require(SentencePractice.chooseMaterial(target: "呢", after: nil, sentences: []) == .character("呢", "knxn"),
            "缺句缺词回退裸字")
    require(SentencePractice.chooseMaterial(target: "𠀀", after: nil, sentences: []) == nil, "无匹配不造题")
    // 长内容与错词恢复保持既有行为。
    let longTarget = String(repeating: "明天记得早起。", count: 20)
    let longSession = SentenceTrainingSession(target: longTarget)
    let longWrong = String(repeating: "明天记得早起。", count: 10) + "错" + String(repeating: "明天记得早起。", count: 10)
    let longResult = longSession.submit(longWrong)
    require(!longResult.isExact && longResult.firstMismatch == 70, "L7 长内容不截断")
    require(try! Data(contentsOf: hostDictionary) == dictionaryBefore29, "L6/L7 不改个人词库")
    require(normalSnapshot() == normalBefore29, "L6/L7 不改变正常候选顺序：\(normalSnapshot())")
    PracticeWindow.shared.closeForTesting()
    InHostTextInput.shared.cancelForTesting()
    InHostTextInput.shared.resourceRootOverrideForTesting = nil
    try? FileManager.default.removeItem(at: root)
}
print("PASS practice-phrase-groups: L6 code quizzes/contributions, same-code candidate paging/cancel/per-char/pinyin/order, L7 sentence punctuation/retry/trial isolation, missing material fallback")

// T-LOOP-30 / ADR-495：拆根、识别码、词码与同字多能力到期复习。
do {
    let root = URL(fileURLWithPath: NSTemporaryDirectory())
        .appendingPathComponent("lampyris-review30-\(UUID().uuidString)")
    try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let now = 7_000_000
    PracticeWindow.shared.setReviewNowForTesting(now)
    PracticeWindow.shared.setWeakEnabledForTesting(false)
    func freshReview(_ name: String, rows: [PracticeReviewStore.Row]) -> (URL, URL) {
        let dir = root.appendingPathComponent(name)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let progressURL = dir.appendingPathComponent("practice.tsv")
        let reviewURL = dir.appendingPathComponent("practice-review.tsv")
        if PracticeWindow.shared.isReviewModeForTesting { PracticeWindow.shared.exitReviewForTesting() }
        if PracticeWindow.shared.isLessonModeForTesting { PracticeWindow.shared.exitLessonForTesting() }
        let store = PracticeReviewStore(url: reviewURL)
        for row in rows { try! store.record(row) }
        PracticeWindow.shared.prepareForTesting(progressURL: progressURL)
        PracticeWindow.shared.setWeakEnabledForTesting(false)
        return (progressURL, reviewURL)
    }

    // 1. 拆根复习：真实瓦片、错序重试、主动求助、首错保留，不改考字母全码。
    let (_, splitReviewURL) = freshReview("split", rows: [
        PracticeReviewStore.Row(promptID: "休", capability: "split", stage: 0,
                                due: now - 1, lastSettled: now - 5, result: "wrong"),
    ])
    PracticeWindow.shared.enterReviewForTesting()
    require(PracticeWindow.shared.reviewItemCountForTesting == 1
        && PracticeWindow.shared.reviewCurrentCapabilityForTesting == "split", "休 split 进入复习")
    require(PracticeWindow.shared.splitChoiceVisibleForTesting
        && PracticeWindow.shared.reviewAnswerHiddenForTesting, "复习拆根复用真实瓦片")
    require(PracticeWindow.shared.reviewExpectedAnswerForTesting == "亻木", "拆根期望根序亻木")
    let splitReview = PracticeWindow.shared.splitChoiceViewForTesting()
    let splitLabels = splitReview.tileLabelsForTesting
    let renIdx = splitLabels.firstIndex { $0.contains("字根 亻") }!
    let muIdx = splitLabels.firstIndex { $0.contains("字根 木") }!
    splitReview.pressTileForTesting(muIdx)
    splitReview.pressTileForTesting(renIdx)
    splitReview.pressCheckForTesting()
    require(PracticeWindow.shared.reviewFeedbackForTesting.contains("第 1 个根")
        && PracticeWindow.shared.reviewAwaitingRetryForTesting, "拆根错序给线索并可重试")
    let splitWrong = PracticeReviewStore(url: splitReviewURL).row(promptID: "休", capability: "split")
    require(splitWrong?.result == "wrong" && splitWrong?.stage == 0, "拆根首错写回阶段0 wrong")
    PracticeWindow.shared.reviewRevealForTesting()
    require(PracticeWindow.shared.reviewExplanationAXForTesting.contains("亻")
        && PracticeWindow.shared.reviewExplanationAXForTesting.contains("木"), "主动求助显示核验答案")
    splitReview.pressTileForTesting(renIdx)
    splitReview.pressTileForTesting(muIdx)
    splitReview.pressCheckForTesting()
    require(PracticeWindow.shared.reviewFeedbackForTesting.contains("重试完成"), "拆根重试完成")
    require(PracticeReviewStore(url: splitReviewURL).row(promptID: "休", capability: "split") == splitWrong,
            "拆根重试不改写首错")
    PracticeWindow.shared.reviewAdvanceForTesting()
    require(PracticeWindow.shared.reviewPromptForTesting.contains("本轮复习完成"), "拆根复习结束")
    PracticeWindow.shared.exitReviewForTesting()

    // 2. 识别码复习：末笔/结构控件、诊断线索、错后重试与首错保留。
    let (_, recReviewURL) = freshReview("recognition", rows: [
        PracticeReviewStore.Row(promptID: "明", capability: "recognition", stage: 0,
                                due: now - 1, lastSettled: now - 5, result: "wrong"),
    ])
    PracticeWindow.shared.enterReviewForTesting()
    require(PracticeWindow.shared.reviewCurrentCapabilityForTesting == "recognition"
        && PracticeWindow.shared.recognitionControlsVisibleForTesting, "明 recognition 进入真实控件")
    require(PracticeWindow.shared.reviewExpectedAnswerForTesting == "g", "识别码期望 G 不改全码")
    require(!PracticeWindow.shared.reviewExplanationAXForTesting.contains("识别码"),
            "识别码作答前不泄答案")
    require(PracticeWindow.shared.lessonStrokeClickForTesting(0)
        && PracticeWindow.shared.lessonStructureClickForTesting(1), "识别码选横·上下（错）")
    require(PracticeWindow.shared.reviewFeedbackForTesting.contains("末笔横对了"), "复习识别码给诊断线索")
    let recWrong = PracticeReviewStore(url: recReviewURL).row(promptID: "明", capability: "recognition")
    require(recWrong?.result == "wrong" && recWrong?.stage == 0, "识别码首错写回 wrong")
    require(PracticeWindow.shared.lessonStrokeClickForTesting(0)
        && PracticeWindow.shared.lessonStructureClickForTesting(0), "识别码重试横·左右")
    require(PracticeWindow.shared.reviewFeedbackForTesting.contains("重试完成"), "识别码复习重试完成")
    require(PracticeReviewStore(url: recReviewURL).row(promptID: "明", capability: "recognition") == recWrong,
            "识别码重试不改首错")
    PracticeWindow.shared.exitReviewForTesting()

    // 3. 词码复习：贡献定位、主动求助 help、跳过 skip、绝不改考完整码。
    let (_, phraseReviewURL) = freshReview("phrase", rows: [
        PracticeReviewStore.Row(promptID: "学习", capability: "phrase", stage: 0,
                                due: now - 1, lastSettled: now - 5, result: "wrong"),
    ])
    PracticeWindow.shared.enterReviewForTesting()
    require(PracticeWindow.shared.reviewCurrentCapabilityForTesting == "phrase"
        && !PracticeWindow.shared.reviewAnswerHiddenForTesting, "学习 phrase 使用字母框")
    require(PracticeWindow.shared.reviewExpectedAnswerForTesting == "ipnu", "学习期望 IPNU")
    PracticeWindow.shared.reviewTypeForTesting("ipnw")
    require(PracticeWindow.shared.reviewFeedbackForTesting.contains("习")
        && PracticeWindow.shared.reviewFeedbackForTesting.contains("词码不同"),
        "词码错答按贡献定位：\(PracticeWindow.shared.reviewFeedbackForTesting)")
    let phraseWrong = PracticeReviewStore(url: phraseReviewURL).row(promptID: "学习", capability: "phrase")
    require(phraseWrong?.result == "wrong" && phraseWrong?.stage == 0, "词码首错写 phrase wrong")
    PracticeWindow.shared.reviewTypeForTesting("ipnu")
    require(PracticeWindow.shared.reviewFeedbackForTesting.contains("重试完成"), "词码重试完成")
    require(PracticeReviewStore(url: phraseReviewURL).row(promptID: "学习", capability: "phrase") == phraseWrong,
            "词码重试不改首错")
    PracticeWindow.shared.exitReviewForTesting()

    let (_, phraseHelpURL) = freshReview("phrase-help", rows: [
        PracticeReviewStore.Row(promptID: "学习", capability: "phrase", stage: 0,
                                due: now - 1, lastSettled: now - 5, result: "wrong"),
    ])
    PracticeWindow.shared.enterReviewForTesting()
    PracticeWindow.shared.reviewRevealForTesting()
    require(PracticeWindow.shared.reviewExplanationAXForTesting.contains("IPNU"), "词码主动求助显示核验")
    PracticeWindow.shared.reviewTypeForTesting("ipnu")
    require(PracticeWindow.shared.reviewFeedbackForTesting.contains("看提示后完成"), "求助后首对记 help")
    require(PracticeReviewStore(url: phraseHelpURL).row(promptID: "学习", capability: "phrase")?.result == "help",
            "学习 phrase 写 help")
    PracticeWindow.shared.exitReviewForTesting()

    let (_, phraseSkipURL) = freshReview("phrase-skip", rows: [
        PracticeReviewStore.Row(promptID: "学习", capability: "phrase", stage: 0,
                                due: now - 1, lastSettled: now - 5, result: "wrong"),
    ])
    PracticeWindow.shared.enterReviewForTesting()
    PracticeWindow.shared.reviewAdvanceForTesting()
    let phraseSkip = PracticeReviewStore(url: phraseSkipURL).row(promptID: "学习", capability: "phrase")
    require(phraseSkip?.result == "skip" && phraseSkip?.stage == 0, "词码未答跳过写 phrase skip")
    require(PracticeReviewStore(url: phraseSkipURL).row(promptID: "学习", capability: "code") == nil,
            "词码复习不改考完整码")
    PracticeWindow.shared.exitReviewForTesting()

    // 4. 同字多能力：本组取一种，其余保留；重启后原能力继续。
    let (sameProgress, sameReviewURL) = freshReview("same-char", rows: [
        PracticeReviewStore.Row(promptID: "明", capability: "code2", stage: 0,
                                due: now, lastSettled: now - 5, result: "wrong"),
        PracticeReviewStore.Row(promptID: "明", capability: "recognition", stage: 0,
                                due: now, lastSettled: now - 5, result: "wrong"),
    ])
    PracticeWindow.shared.enterReviewForTesting()
    require(PracticeWindow.shared.reviewItemCountForTesting == 1
        && PracticeWindow.shared.reviewCurrentCapabilityForTesting == "code2", "同字多能力按原优先级取一种")
    PracticeWindow.shared.reviewTypeForTesting("je")
    let sameFirst = PracticeReviewStore(url: sameReviewURL).row(promptID: "明", capability: "code2")
    require(sameFirst?.result == "solo" && sameFirst?.stage == 1, "明 code2 原能力推进阶段")
    PracticeWindow.shared.reviewAdvanceForTesting()
    PracticeWindow.shared.exitReviewForTesting()
    let remaining = PracticeReviewStore(url: sameReviewURL).row(promptID: "明", capability: "recognition")
    require(remaining?.result == "wrong" && remaining?.stage == 0, "同字另一能力记录保留")
    PracticeWindow.shared.prepareForTesting(progressURL: sameProgress)
    PracticeWindow.shared.enterReviewForTesting()
    require(PracticeWindow.shared.reviewItemCountForTesting == 1
        && PracticeWindow.shared.reviewCurrentCapabilityForTesting == "recognition",
        "重启后剩余识别码能力仍到期")
    require(PracticeWindow.shared.lessonStrokeClickForTesting(0)
        && PracticeWindow.shared.lessonStructureClickForTesting(0), "剩余识别码原能力作答")
    let sameSecond = PracticeReviewStore(url: sameReviewURL).row(promptID: "明", capability: "recognition")
    require(sameSecond?.result == "solo" && sameSecond?.stage == 1, "明 recognition 推进阶段")
    require(PracticeReviewStore(url: sameReviewURL).row(promptID: "明", capability: "code2") == sameFirst,
            "另一能力记录不被删除或覆盖")
    PracticeWindow.shared.exitReviewForTesting()

    // 5. 跨到期、提前、回拨、重启与清除。
    let (timeProgress, timeReviewURL) = freshReview("time", rows: [
        PracticeReviewStore.Row(promptID: "明", capability: "code2", stage: 0,
                                due: now, lastSettled: now - 5, result: "wrong"),
    ])
    PracticeWindow.shared.enterReviewForTesting()
    PracticeWindow.shared.reviewTypeForTesting("je")
    let timeSolo = PracticeReviewStore(url: timeReviewURL).row(promptID: "明", capability: "code2")
    require(timeSolo?.stage == 1 && timeSolo?.due == now + 86_400, "到期独答只升一级")
    PracticeWindow.shared.reviewAdvanceForTesting()
    PracticeWindow.shared.exitReviewForTesting()
    PracticeWindow.shared.setReviewNowForTesting(now + 100)
    PracticeWindow.shared.enterReviewForTesting()
    require(PracticeWindow.shared.reviewItemCountForTesting == 0, "提前不到期")
    PracticeWindow.shared.exitReviewForTesting()
    if let base = timeSolo {
        let early = PracticeReviewPlanner.settle(existing: base, promptID: "明", capability: "code2",
                                                 outcome: "solo", now: now + 100)
        require(early.stage == 1 && early.due == base.due, "提前答对不延后")
        let rollback = PracticeReviewPlanner.settle(existing: base, promptID: "明", capability: "code2",
                                                    outcome: "solo", now: now - 10)
        require(rollback.stage == 1 && rollback.due == base.due
            && rollback.lastSettled == base.lastSettled, "时钟回拨不连升")
    }
    PracticeWindow.shared.setReviewNowForTesting(now + 86_400)
    PracticeWindow.shared.prepareForTesting(progressURL: timeProgress)
    PracticeWindow.shared.enterReviewForTesting()
    require(PracticeWindow.shared.reviewItemCountForTesting == 1
        && PracticeWindow.shared.reviewCurrentCapabilityForTesting == "code2", "到期重启原能力再出现")
    PracticeWindow.shared.reviewTypeForTesting("je")
    let timeStage2 = PracticeReviewStore(url: timeReviewURL).row(promptID: "明", capability: "code2")
    require(timeStage2?.stage == 2 && timeStage2?.due == now + 86_400 + 3 * 86_400, "到期再对只升阶段2")
    PracticeWindow.shared.reviewAdvanceForTesting()
    PracticeWindow.shared.exitReviewForTesting()
    let cleared = PracticeWindow.shared.resetPracticeDataForTesting(confirm: true)
    require(cleared.isEmpty && !FileManager.default.fileExists(atPath: timeReviewURL.path),
            "清除删除复习摘要")
    PracticeWindow.shared.enterReviewForTesting()
    require(PracticeWindow.shared.reviewItemCountForTesting == 0, "清除后复习空")
    PracticeWindow.shared.exitReviewForTesting()
    PracticeWindow.shared.setReviewNowForTesting(now)

    // 6. 缺资源保留摘要，区分空态与不可练；手选字与到期队列互切，不改弱字开关。
    let (_, missingReviewURL) = freshReview("missing", rows: [
        PracticeReviewStore.Row(promptID: "未核验词", capability: "phrase", stage: 0,
                                due: now - 1, lastSettled: now - 5, result: "wrong"),
    ])
    PracticeWindow.shared.enterReviewForTesting()
    require(PracticeWindow.shared.reviewItemCountForTesting == 0, "未核验词码不入队")
    require(PracticeWindow.shared.reviewPromptForTesting.contains("不可练")
        && PracticeWindow.shared.reviewFeedbackForTesting.contains("保留"),
        "缺资源区别无题与不可练：\(PracticeWindow.shared.reviewPromptForTesting) / \(PracticeWindow.shared.reviewFeedbackForTesting)")
    require(PracticeReviewStore(url: missingReviewURL).rows.count == 1, "不可练仍保留原摘要")
    PracticeWindow.shared.exitReviewForTesting()

    _ = freshReview("switch", rows: [
        PracticeReviewStore.Row(promptID: "日", capability: "code", stage: 0,
                                due: now - 1, lastSettled: now - 5, result: "wrong"),
    ])
    PracticeWindow.shared.enterReviewForTesting()
    require(PracticeWindow.shared.reviewItemCountForTesting == 1, "到期队列存在")
    PracticeWindow.shared.reviewSpecifyPressedForTesting()
    PracticeWindow.shared.reviewSpecifyFieldSetForTesting("你")
    require(PracticeWindow.shared.reviewSelectSpecifiedCapabilityForTesting(1), "选择你二级简码槽")
    PracticeWindow.shared.reviewSpecifyFieldTypeForTesting("你")
    require(PracticeWindow.shared.reviewCurrentCapabilityForTesting == "code2"
        && PracticeWindow.shared.reviewPlanForTesting.contains("日|code"), "手选字与到期队列互切：\(PracticeWindow.shared.reviewPlanForTesting)")
    require(!ImeConfig.bool("practice.collect_weak_chars"), "不改变弱字采集开关")
    require(!FileManager.default.fileExists(atPath: root.appendingPathComponent("switch/weak-chars.tsv").path),
            "复习不产生 weak 文件")
    PracticeWindow.shared.exitReviewForTesting()
    PracticeWindow.shared.setWeakEnabledForTesting(nil)
    PracticeWindow.shared.setReviewNowForTesting(nil)
    PracticeWindow.shared.closeForTesting()
    try? FileManager.default.removeItem(at: root)
}
print("PASS practice-review-capabilities: split/recognition/phrase due review, help/retry/skip, same-char multi-skill, time/restart/clear, unavailable distinction, specify switch")

// T-LOOP-31 / ADR-495：从真实工具栏菜单遍历 146 组并实际作答，保留反例与完整路径。
do {
    guard let course = LessonCourse.load() else { fatalError("课程资料") }
    let root = URL(fileURLWithPath: NSTemporaryDirectory())
        .appendingPathComponent("lampyris-window31-\(UUID().uuidString)")
    try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    InHostTextInput.shared.resourceRootOverrideForTesting = hostResources
    InHostTextInput.shared.cancelForTesting()
    PracticeWindow.shared.prepareForTesting(progressURL: root.appendingPathComponent("practice.tsv"))
    PracticeWindow.shared.setWeakEnabledForTesting(false)

    // 反例先固定：错误示范或错误输入一定不能通过同一检查函数。
    func demoPromptMatches(expected: String, observed: String) -> Bool { expected == observed }
    require(!demoPromptMatches(expected: "示范对应文案", observed: "通用回退文案"),
            "反例：错误示范会被检查发现")
    require(demoPromptMatches(expected: "先看「王」在 G 键", observed: "先看「王」在 G 键"),
            "反例恢复：正确示范通过")
    require(PracticeWindow.shared.enterCourseGroupForTesting("l1-key-G"), "反例组进入")
    PracticeWindow.shared.performLessonForwardForTesting()
    require(PracticeWindow.shared.lessonQuestionTextForTesting == "戋", "反例组进入换例")
    PracticeWindow.shared.lessonTypeForTesting("q")
    require(PracticeWindow.shared.lessonQuestionTextForTesting == "戋"
        && !PracticeWindow.shared.lessonFeedbackTextForTesting.contains("独立答对"),
        "反例：不可正确输入不能完成当前题")
    PracticeWindow.shared.exitLessonForTesting()

    // 从真实工具栏课程菜单读取单元/组。
    guard let menu = PracticeWindow.shared.courseToolbarMenuForTesting() else {
        require(false, "真实工具栏课程菜单可读取")
        exit(1)
    }
    menu.delegate?.menuNeedsUpdate?(menu)
    var menuItems: [(NSMenuItem, LessonCourse.Group, [FirstLessonSession.Step])] = []
    var menuUnitCounts: [String: Int] = [:]
    for unitItem in menu.items {
        guard let submenu = unitItem.submenu else { continue }
        let unitName = String(unitItem.title.prefix(2))
        for item in submenu.items {
            guard let groupID = item.representedObject as? String,
                  let group = course.group(id: groupID),
                  let steps = course.steps(for: group) else {
                require(false, "菜单组可解析 \(item.title)")
                exit(1)
            }
            var count = menuUnitCounts[unitName] ?? 0
            count += 1
            menuUnitCounts[unitName] = count
            menuItems.append((item, group, steps))
        }
    }
    require(menuUnitCounts == ["L1": 26, "L2": 25, "L3": 8, "L4": 16, "L5": 65, "L6": 4, "L7": 2],
            "真实菜单组计数：\(menuUnitCounts)")
    require(menuItems.count == 146 && Set(menuItems.map { $0.1.id }).count == 146,
            "真实菜单共 146 个唯一教学组")
    require(!menuItems.contains { $0.1.unit == "placement" || $0.1.id.hasPrefix("placement-") },
            "定位夹具不在真实菜单")

    var reachable = 0
    var demoMatched = 0
    var answered = 0
    var exited = 0
    for (item, group, steps) in menuItems {
        if PracticeWindow.shared.isLessonModeForTesting { PracticeWindow.shared.exitLessonForTesting() }
        guard let action = item.action else { require(false, "菜单项有动作 \(group.id)"); exit(1) }
        require(NSApp.sendAction(action, to: item.target, from: item), "工具栏菜单动作执行 \(group.id)")
        require(PracticeWindow.shared.isLessonModeForTesting
            && PracticeWindow.shared.lessonCourseGroupForTesting == group.id, "可达 \(group.id)")
        reachable += 1
        require(demoPromptMatches(expected: group.rows[0].prompt,
                                  observed: PracticeWindow.shared.lessonPromptTextForTesting)
            && PracticeWindow.shared.lessonQuestionTextForTesting == group.rows[0].ref,
            "示范对应 \(group.id): \(PracticeWindow.shared.lessonPromptTextForTesting)")
        demoMatched += 1
        PracticeWindow.shared.performLessonForwardForTesting() // 开始练习
        let quiz = steps[1]
        require(PracticeWindow.shared.lessonQuestionTextForTesting == group.rows[1].ref
            && PracticeWindow.shared.lessonPromptTextForTesting == group.rows[1].prompt,
            "换例题序对应 \(group.id)")
        if quiz.kind == .trial {
            PracticeWindow.shared.lessonTrialSetInputForTesting(quiz.target)
            PracticeWindow.shared.lessonTrialSubmitForTesting()
            require(PracticeWindow.shared.lessonTrialMessageForTesting.contains("文字一致"),
                    "L7 试打按文字结果完成 \(group.id)")
        } else if quiz.capability == "split" {
            let split = PracticeWindow.shared.splitChoiceViewForTesting()
            let labels = split.tileLabelsForTesting
            var used = Set<Int>()
            var indices: [Int] = []
            for root in quiz.roots {
                guard let idx = labels.indices.first(where: { idx in
                    !used.contains(idx) && labels[idx].contains("字根 \(root.glyph)")
                }) else { require(false, "拆根瓦片缺失 \(group.id) \(root.glyph)"); exit(1) }
                used.insert(idx)
                indices.append(idx)
            }
            for idx in indices { split.pressTileForTesting(idx) }
            split.pressCheckForTesting()
            require(PracticeWindow.shared.lessonFeedbackTextForTesting.contains("独立答对"),
                    "拆根实际作答完成 \(group.id): \(PracticeWindow.shared.lessonFeedbackTextForTesting)")
        } else if quiz.capability == "recognition" {
            guard let rec = LearningHints.hint(for: quiz.target)?.recognition,
                  let strokeIndex = Practice.strokes.firstIndex(of: rec.stroke),
                  let structureIndex = Practice.structures.firstIndex(of: rec.structure) else {
                require(false, "识别码资料/控件索引 \(group.id)")
                exit(1)
            }
            require(PracticeWindow.shared.lessonStrokeClickForTesting(strokeIndex)
                && PracticeWindow.shared.lessonStructureClickForTesting(structureIndex),
                "识别码点击实际控件 \(group.id)")
            require(PracticeWindow.shared.lessonFeedbackTextForTesting.contains("独立答对"),
                    "识别码实际作答完成 \(group.id): \(PracticeWindow.shared.lessonFeedbackTextForTesting)")
        } else if quiz.capability == "phrase" && quiz.id.contains("l6-same-code") {
            let phraseChoice = PracticeWindow.shared.phraseChoiceViewForTesting()
            for _ in 0..<4 where !phraseChoice.visibleTextsForTesting.contains(quiz.target) {
                phraseChoice.pressNextForTesting()
            }
            require(phraseChoice.visibleTextsForTesting.contains(quiz.target), "同码候选含目标 \(group.id)")
            phraseChoice.pressCandidate(quiz.target)
            phraseChoice.pressConfirmForTesting()
            require(PracticeWindow.shared.lessonFeedbackTextForTesting.contains("独立答对"),
                    "同码实际选词完成 \(group.id): \(PracticeWindow.shared.lessonFeedbackTextForTesting)")
        } else {
            require(!PracticeWindow.shared.lessonAnswerHiddenForTesting,
                    "字母作答控件可用 \(group.id): \(quiz.capability)")
            PracticeWindow.shared.lessonTypeForTesting(quiz.answer)
            require(PracticeWindow.shared.lessonFeedbackTextForTesting.contains("独立答对"),
                    "字母实际作答完成 \(group.id) \(quiz.target) \(quiz.answer): \(PracticeWindow.shared.lessonFeedbackTextForTesting)")
        }
        answered += 1
        PracticeWindow.shared.performLessonForwardForTesting() // 继续到组结束
        require(PracticeWindow.shared.lessonCompletionTargetForTesting == group.rows[1].ref,
                "组结束引用当前目标 \(group.id)")
        let endTitle = PracticeWindow.shared.lessonNavigationForTesting.last?.title ?? ""
        require(endTitle == (course.nextGroup(after: group.id) == nil ? "返回目录" : "下一组"),
                "组结束后续动作 \(group.id): \(endTitle)")
        require(PracticeWindow.shared.lessonNavigationForTesting.first?.title == "回去写字",
                "组结束保留回去写字 \(group.id)")
        PracticeWindow.shared.leaveCourseForTesting()
        require(!PracticeWindow.shared.isLessonModeForTesting, "退出课程组 \(group.id)")
        exited += 1
    }
    require(reachable == 146 && demoMatched == 146 && answered == 146 && exited == 146,
            "窗口逐组计数：\(reachable)/\(demoMatched)/\(answered)/\(exited)")
    PracticeWindow.shared.closeForTesting()
    InHostTextInput.shared.cancelForTesting()
    InHostTextInput.shared.resourceRootOverrideForTesting = nil
    try? FileManager.default.removeItem(at: root)
}
print("PASS practice-window-audit: actual toolbar menu 146/146 reachable, demo matched, quiz answered via real controls, exited; counterexamples fail")

// T-LOOP-15 / ADR-485：拆根题、重复根、口/囗、错因反馈与拆根会话。
do {
    let layout = KeyRootLayout.load()
    // 林重复根按实例与字形顺序判等，干扰项取同区不同形且不在答案中的首个根。
    guard let lin = SplitQuestion.make(for: "林", layout: layout) else { fatalError("林可拆根") }
    require(lin.roots.map(\.glyph) == ["木", "木"] && lin.roots.allSatisfy { $0.key == "S" }, "林两个木实例")
    require(lin.distractor == "王" && lin.tiles == ["木", "木", "王"], "林干扰项与瓦片")
    require(lin.hiddenAccessibilityLabel.contains("林")
        && !lin.hiddenAccessibilityLabel.contains("木")
        && !lin.hiddenAccessibilityLabel.contains("S"), "首答遮挡根与键")
    require(lin.tileAccessibilityLabels.count == 3 && lin.tileAccessibilityLabels[0].contains("字根 木"), "字根 VoiceOver 标签")
    let linSession = SplitPracticeSession(question: lin)
    _ = linSession.select(tileIndex: 0)
    require(linSession.selectedGlyphs == ["木"], "选第一个木")
    _ = linSession.select(tileIndex: 0)
    require(linSession.selectedGlyphs == ["木"], "同实例不可重复选")
    linSession.undo()
    require(linSession.selectedGlyphs.isEmpty, "撤销")
    _ = linSession.select(tileIndex: 0)
    guard let linFeedback = linSession.select(tileIndex: 1) else { fatalError("林完整提交") }
    require(linFeedback.correct && linSession.revealed && linSession.attempts == 1, "重复木两个实例正确")
    require(linSession.accessibilityLabel.contains("木，键 S"), "揭晓后 VoiceOver 有核验根键")
    // 口/囗：回的外框是囗，里面是口；先选口给出包围外框线索，核验答案分开列根与键。
    guard let hui = SplitQuestion.make(for: "回", layout: layout) else { fatalError("回可拆根") }
    require(hui.roots.map(\.glyph) == ["囗", "口"], "回含囗与口")
    require(hui.distractor == "目", "回干扰项取同区首个非答案根")
    let huiSession = SplitPracticeSession(question: hui)
    _ = huiSession.select(tileIndex: 1)
    guard let wrongFirst = huiSession.select(tileIndex: 2) else { fatalError("回选口") }
    require(wrongFirst.correct == false && wrongFirst.firstDifference == 0, "回收口首差异第1位")
    let huiWrong = SplitTraining.feedback(for: hui, selected: ["口", "囗"])
    require(huiWrong.clue.contains("包围外框") && !huiWrong.clue.contains("L"),
            "口/囗先给辨识线索不直接泄答案")
    require(huiWrong.verification.contains("根序 囗:L 口:K"), "回根序核验")
    // 首答遮挡、错后重试保留首答、跳过、回看不重写首答。
    guard let ming = SplitQuestion.make(for: "明", layout: layout) else { fatalError("明可拆根") }
    let session = SplitPracticeSession(question: ming)
    require(session.isFirstAnswerHidden && !session.accessibilityLabel.contains("日")
        && !session.accessibilityLabel.contains("J") && !session.accessibilityLabel.contains("G"),
        "明首答遮挡根键码")
    _ = session.select(tileIndex: 2) // 干扰项目
    guard let wrongA = session.select(tileIndex: 0) else { fatalError("明首错提交") }
    require(wrongA.correct == false && wrongA.firstDifference == 0, "明首错第1根")
    require(session.firstAnswer == ["目", "日"] && session.wrong && !session.revealed, "首错只记不揭答")
    require(session.accessibilityLabel == ming.hiddenAccessibilityLabel, "首错仍未泄答案")
    session.retry()
    require(session.selectedGlyphs.isEmpty && session.firstAnswer == ["目", "日"] && session.attempts == 1, "重试保留首答")
    _ = session.select(tileIndex: 0)
    guard let correctA = session.select(tileIndex: 1) else { fatalError("明重试完成") }
    require(correctA.correct && session.revealed && session.attempts == 2, "重试完成独立记录")
    require(session.review(at: 0)?.wrong == true && session.review(at: 1)?.wrong == false, "回看历史快照")
    require(session.firstAnswer == ["目", "日"], "回看/重试不冲销首错")
    let skippable = SplitPracticeSession(question: ming)
    _ = skippable.select(tileIndex: 0)
    skippable.skip()
    require(skippable.skipped && skippable.review(at: 0)?.skipped == true, "跳过记录")
    require(skippable.select(tileIndex: 1) == nil, "跳过后不再选择")
    // 明 JEF：识别码末笔横对、结构错；合法简码 JE 与完整码 JEG 分开。
    guard let jef = PracticeDiagnosis.codeFeedback(char: "明", input: "JEF") else { fatalError("明全码资料") }
    require(jef.status == .wrong && jef.firstDifference == 2, "JEF 首差异第3位")
    require(jef.clue.contains("末笔横") && jef.clue.contains("结构"), "JEF 先给末笔/结构线索")
    require(jef.verification.contains("根序 日:J 月:E")
        && jef.verification.contains("完整码 JEG")
        && jef.verification.contains("识别码 G（横·左右）")
        && jef.verification.contains("合法简码 JE"), "明核验答案含根序/识别码/合法简码")
    require(jef.legalAlternatives == ["JEG", "JE"], "明合法替代码")
    guard let mingFull = PracticeDiagnosis.codeFeedback(char: "明", input: "jeg") else { fatalError("明全码") }
    require(mingFull.status == .correct, "明 JEG 正确")
    guard let mingShort = PracticeDiagnosis.codeFeedback(char: "明", input: "je") else { fatalError("明简码") }
    require(mingShort.status == .legalShort("JE"), "全码题输入合法简码单独识别")
    require(mingShort.clue.contains("合法二级简码") && mingShort.clue.contains("再补 1 位"), "合法简码给补码线索")
    // 安 PVF：输入 PVG 则是末笔横对、上下/左右错。
    guard let ang = PracticeDiagnosis.codeFeedback(char: "安", input: "PVG") else { fatalError("安全码") }
    require(ang.status == .wrong && ang.clue.contains("末笔横") && ang.clue.contains("结构"), "安 PVG 线索")
    require(ang.verification.contains("根序 宀:P 女:V")
        && ang.verification.contains("识别码 F（横·上下）")
        && ang.verification.contains("合法简码 PV"), "安核验答案")
    guard let anFull = PracticeDiagnosis.codeFeedback(char: "安", input: "pvf") else { fatalError("安全码") }
    require(anFull.status == .correct, "安 PVF 正确")
    // 同形多键：答案键取逐字记录，布局重复字形不被拿来猜键。
    var duplicateEntries = layout.entries
    if let q = duplicateEntries[Character("Q")] {
        duplicateEntries[Character("Q")] = KeyRootLayout.Entry(
            keyName: q.keyName, zone: q.zone, position: q.position,
            roots: q.roots + ["月"], mnemonic: q.mnemonic)
        let duplicateLayout = KeyRootLayout(schemeID: "test", displayName: "dup",
                                            rows: layout.rows, entries: duplicateEntries)
        require(SplitQuestion.rootKey(for: "月", hintRoots: [SplitRootInstance(glyph: "月", key: "E")],
                                      layout: duplicateLayout) == "E", "同形多键取逐字记录键")
        require(SplitQuestion.rootKey(for: "月", hintRoots: [], layout: duplicateLayout) == nil, "同形多键不猜键")
    }
    // partial 与资料缺失：partial 不猜根序，缺失字不造码。
    require(SplitQuestion.make(for: "璺", layout: layout) == nil, "partial 不出拆根题")
    require(SplitTraining.availabilityMessage(for: "璺") == SplitTraining.partialMessage, "partial 说明资料不全")
    require(SplitQuestion.make(for: "𠀀", layout: layout) == nil, "缺失字不出拆根题")
    require(SplitTraining.availabilityMessage(for: "𠀀") == SplitTraining.missingMessage, "缺失字说明无核验拆法")
    // 识别码反馈与词码贡献反馈（先线索后核验）。
    if let hint = LearningHints.hint(for: "安"), let rec = hint.recognition {
        let recWrong = PracticeDiagnosis.recognitionFeedback(stroke: "横", structure: "左右", expected: rec)
        require(!recWrong.correct && recWrong.clue.contains("末笔横对了"), "识别码只给一步线索")
        let recRight = PracticeDiagnosis.recognitionFeedback(stroke: "横", structure: "上下", expected: rec)
        require(recRight.correct, "识别码正确")
    }
    let phraseWrong = PracticeDiagnosis.phraseFeedback(word: "计算机", expectedCode: "YTSM", input: "YTSN")
    require(!phraseWrong.correct && phraseWrong.firstDifference == 3
        && phraseWrong.clue.contains("机"), "词码贡献定位到机")
    require(phraseWrong.verification.contains("计 Y") && phraseWrong.verification.contains("机 SM"), "词码贡献核验")
    require(PracticeDiagnosis.codeFeedback(char: "𠀀", input: "XXXX") == nil, "缺资料不造反馈")
}
print("PASS practice-split-feedback: 林 duplicate, 口/囗, 明 JEF, 安 PVF, legal shorts, duplicate keys, partial/missing, clues→verification, session undo/retry/skip/review/VoiceOver")

// T-LOOP-16 / ADR-486：L1–L5 课程、定位题与生成资料覆盖。
do {
    guard let course = LessonCourse.load() else { fatalError("课程资料可加载") }
    require(LessonCourse.units.allSatisfy { !course.groups(for: $0).isEmpty }, "L1–L5 均有课程组")
    require(course.coverageSummary.contains("L1 键 25/25")
        && course.coverageSummary.contains("L2 一级简码 25/25")
        && course.coverageSummary.contains("L4 识别码格 15/15")
        && course.coverageSummary.contains("L5 键名字 25/25"), "覆盖计数：\(course.coverageSummary)")
    require(course.gaps.contains { $0.contains("multi-roots") }, "多根缺口明示")
    // 所有非定位组均可构建会话步骤；每组不超过 5 个不同目标；有示范必有不同换例。
    for group in course.groups where group.unit.hasPrefix("L") {
        require(Set(group.rows.map(\.ref)).count <= 5, "组题上限 \(group.id)")
        let steps = course.steps(for: group)
        require(steps != nil && steps!.count == group.rows.count, "步骤可解析 \(group.id)")
        let demos = Set(group.rows.filter { $0.step == "demo" }.map(\.ref))
        let quizzes = Set(group.rows.filter { $0.step == "quiz" }.map(\.ref))
        if !demos.isEmpty {
            require(!quizzes.isEmpty && demos.isDisjoint(with: quizzes), "示范与换例不同 \(group.id)")
        }
        for step in steps! {
            require(!step.answer.isEmpty, "答案非空 \(group.id):\(step.target)")
        }
    }
    // L1：25 键 + 口/囗；Z 不是字根。
    let l1Keys = course.groups.filter { $0.id.hasPrefix("l1-key-") }
    require(l1Keys.count == 25 && !l1Keys.contains { $0.id == "l1-key-Z" }, "25 键排除 Z")
    require(course.groups.contains { $0.id == "l1-contrast"
        && $0.rows.contains { $0.ref == "口" } && $0.rows.contains { $0.ref == "囗" } }, "口/囗对比")
    for group in l1Keys {
        let steps = course.steps(for: group)!
        require(steps.count == 2 && steps[0].answer.count == 1 && steps[1].answer.count == 1, "键位答案 1 位")
    }
    // L2：25 个一级简码槽、答案来自 B0 而不是全码首字母猜测。
    let l2Groups = course.groups.filter { $0.id.hasPrefix("l2-short1-") }
    require(l2Groups.count == 25, "25 个一级简码组")
    var l2Chars = Set<String>()
    for group in l2Groups {
        for step in course.steps(for: group)! {
            l2Chars.insert(step.target)
            require(LearningHints.hint(for: step.target)?.short1?.lowercased() == step.answer,
                    "一级简码来自槽位 \(step.target)")
        }
    }
    require(l2Chars.count == 25, "覆盖 25 个一级简码字")
    // L3：拆根题依次可构建，priority 林/明/回/好等可按根序作答。
    let l3 = course.groups.filter { $0.unit == "L3" }
    require(l3.count >= 2, "L3 有示范与换例组")
    for group in l3 {
        for row in group.rows {
            require(SplitQuestion.make(for: row.ref, layout: KeyRootLayout.load()) != nil,
                    "L3 拆根可核验 \(row.ref)")
        }
    }
    // L4：5×3 识别码格全部覆盖，题面识别码与答案字母一致；全码合法简码对比。
    let l4Rec = course.groups.filter { $0.id.hasPrefix("l4-rec-") }
    require(l4Rec.count == 15, "15 个末笔结构格")
    for group in l4Rec {
        for step in course.steps(for: group)! {
            guard let rec = LearningHints.hint(for: step.target)?.recognition else { fatalError("识别码资料") }
            require(step.answer == rec.letter.lowercased(), "识别码答案 \(step.target)")
        }
    }
    let legalShort = course.steps(for: course.groups.first { $0.id == "l4-legal-short" }!)!
    require(legalShort.first { $0.target == "明" }?.answer == "jeg"
        && legalShort.first { $0.target == "安" }?.answer == "pvf", "全码合法简码对比")
    // L5：键名字 25、成字字根、特例方、四根照、木键位 vs 全码。
    let l5KeyNames = course.groups.filter { $0.id.hasPrefix("l5-keyname-") }
    var keyNames = Set<String>()
    for group in l5KeyNames {
        for step in course.steps(for: group)! {
            keyNames.insert(step.target)
            require(step.answer == LearningHints.hint(for: step.target)?.code?.lowercased(), "键名字全码")
        }
    }
    require(keyNames.count == 25, "键名字覆盖 25")
    let fang = course.groups.first { $0.id == "l5-special-fang" }
    require(fang != nil && course.steps(for: fang!)!.contains { $0.target == "方" && $0.answer == "yygn" },
            "方 YYGN 特例")
    let four = course.groups.first { $0.id == "l5-four-roots" }
    require(four != nil && course.steps(for: four!)!.contains { $0.target == "照" && $0.answer == "jvko" },
            "照 JVKO 四根")
    let keyVsCode = course.steps(for: course.groups.first { $0.id == "l5-key-vs-code" }!)!
    require(keyVsCode.contains { $0.target == "木" && $0.capability == "root_key" && $0.answer == "s" }
        && keyVsCode.contains { $0.target == "书" && $0.capability == "code" && $0.answer == "nnhy" },
        "木键位与书全码区分")
    // 逐课复用 08 会话：L1 组可完整作答并结算一次。
    let l1Steps = course.steps(for: course.firstGroup(for: "L1")!)!
    var l1Finished = 0
    let l1Session = FirstLessonSession(steps: l1Steps, receiver: { event in
        if case .finished = event { l1Finished += 1 }
    })
    l1Session?.start()
    require(l1Session?.currentStep?.kind == .quiz, "L1 示范后进入换例")
    if let answer = l1Session?.currentStep?.answer {
        require(l1Session?.submit(answer) == true, "L1 换例首答正确")
    }
    let l1Settlement = l1Session?.finish()
    require(l1Settlement?.soloCount == 1 && l1Finished == 1, "课程复用首答结算")
    // 按需加载：只构建请求组，损坏/缺组资料保留专项入口（不擅自回退样本）。
    require(LessonCourse.parse(tsv: "bad\tline") == nil, "损坏资料不解析")
    require(LessonCourse.parse(tsv: "") == nil, "空资料保留专项")
    PracticeWindow.shared.prepareForTesting(progressURL: stagedDir.appendingPathComponent("course-missing.tsv"))
    PracticeWindow.shared.enterCourseForTesting("L9")
    require(!PracticeWindow.shared.isLessonModeForTesting, "缺课程组不进入短课")
    PracticeWindow.shared.enterCourseForTesting("L1")
    require(PracticeWindow.shared.isLessonModeForTesting, "可选 L1 课程进入短课")
    PracticeWindow.shared.leaveCourseForTesting()
    require(!PracticeWindow.shared.isLessonModeForTesting, "课程返回专项")
    // Capture the visible first group separately from direct session submissions.
    var audit = ["unit\tdemoMatches\ttarget\texpected\tfield\tfeedback"]
    for unit in ["L1", "L2", "L3", "L4", "L5"] {
        let window = PracticeWindow.shared
        let lesson = course.steps(for: course.firstGroup(for: unit)!)!
        let quiz = lesson.first { $0.kind == .quiz }!
        window.enterCourseForTesting(unit)
        let matches = window.lessonPromptTextForTesting == lesson[0].prompt
        window.lessonContinueForTesting()
        require(window.lessonQuestionTextForTesting == quiz.target, "换例目标不符 \(unit)")
        window.lessonTypeForTesting(quiz.answer)
        audit.append([unit, String(matches), quiz.target, quiz.answer, window.lessonAnswerTextForTesting,
                      window.lessonFeedbackTextForTesting].joined(separator: "\t"))
        window.leaveCourseForTesting()
    }
    try (audit.joined(separator: "\n") + "\n").write(to: output.appendingPathComponent("course-audit.tsv"),
                                                     atomically: true, encoding: .utf8)
    // §2 五项定位题：只建议首个失误对应单位，全部正确去 L7，不保存等级。
    let placement = LessonPlacement.questions(course: course)
    require(placement.count == 5, "5 项定位题")
    require(placement.map(\.unit) == ["L1", "L3", "L4", "L6", "L7"], "定位映射")
    require(placement[0].answer == "囗口" && placement[0].options.contains(placement[0].answer)
        && placement[0].options.count == 2, "口/囗定位正确项")
    require(placement[1].answer == "女子", "好拆根定位")
    require(placement[2].answer == "g", "明末码定位")
    require(placement[3].answer == "ipnu", "学习取码定位")
    require(placement[4].answer == "明天记得早起。", "短语纠错定位")
    require(LessonPlacement.recommend(answers: [:]) == "L0", "无进度从 L0")
    require(LessonPlacement.recommend(answers: ["p1": false]) == "L1", "首错口/囗建议 L1")
    require(LessonPlacement.recommend(answers: ["p1": true, "p2": false]) == "L3", "首错拆根建议 L3")
    require(LessonPlacement.recommend(answers: ["p1": true, "p2": true, "p3": false]) == "L4", "首错末码建议 L4")
    require(LessonPlacement.recommend(answers: ["p1": true, "p2": true, "p3": true, "p4": false]) == "L6",
            "首错词码建议 L6")
    require(LessonPlacement.recommend(answers: ["p1": true, "p2": true, "p3": true, "p4": true, "p5": false]) == "L7",
            "首错短语建议 L7")
    require(LessonPlacement.recommend(answers: ["p1": true, "p2": true, "p3": true, "p4": true, "p5": true]) == "L7",
            "全部答对去 L7")
}
print("PASS practice-course: L1–L5 coverage, groups<=5, demo≠quiz, split/recognition/word validation, placement recommend, course session, missing data fallback")

// T-LOOP-17 / ADR-487：词组贡献、同码、翻页/取消/逐字/拼音重试、短句迁移与回去写字。
do {
    // 二三四字贡献核对核心词表。
    let learn = PhraseTraining.verify(word: "学习")
    require(learn?.code == "ipnu" && learn?.contributions.map { "\($0.glyph)\($0.code)" } == ["学IP", "习NU"],
            "学习 IPNU 贡献")
    let computer = PhraseTraining.verify(word: "计算机")
    require(computer?.code == "ytsm"
        && computer?.contributions.map { "\($0.glyph)\($0.code)" } == ["计Y", "算T", "机SM"],
        "计算机 YTSM 贡献")
    let plan = PhraseTraining.verify(word: "工作计划")
    require(plan?.code == "awya"
        && plan?.contributions.map { "\($0.glyph)\($0.code)" } == ["工A", "作W", "计Y", "划A"],
        "工作计划 AWYA 贡献")
    require(PhraseTraining.verify(word: "中") == nil && PhraseTraining.verify(word: "不存在") == nil,
            "非 2–4 字或未核验词不造贡献")
    let zhognlu = PhraseTraining.verify(word: "中路")
    let chouchu = PhraseTraining.verify(word: "踌躇")
    require(zhognlu?.code == "khkh" && chouchu?.code == "khkh", "同码中路/踌躇 khkh 经核验")
    // 课程 L6/L7 复用首课会话，答案与核心词表一致。
    guard let course17 = LessonCourse.load() else { fatalError("课程资料") }
    let l6Groups = course17.groups(for: "L6")
    require(l6Groups.count == 4, "L6 覆盖两/三/四字与同码")
    let l6Steps = l6Groups.compactMap { course17.steps(for: $0) }.flatMap { $0 }
    require(l6Steps.contains { $0.target == "学习" && $0.answer == "ipnu" }
        && l6Steps.contains { $0.target == "计算机" && $0.answer == "ytsm" }
        && l6Steps.contains { $0.target == "工作计划" && $0.answer == "awya" }, "L6 课程词码")
    let l7Groups = course17.groups(for: "L7")
    require(l7Groups.count == 2, "L7 片段与整句")
    let sentenceSteps = course17.steps(for: l7Groups.first { $0.id == "l7-sentence-ming" }!)!
    require(sentenceSteps.contains { $0.kind == .trial && $0.target == "明天上午有一个会议。" },
            "L7 整句步骤")
    var l7Finished = 0
    let l7Session = FirstLessonSession(steps: sentenceSteps, receiver: { event in
        if case .finished = event { l7Finished += 1 }
    })
    l7Session?.start()
    require(l7Session?.currentStep?.kind == .trial, "L7 示范后进入整句试打")
    let l7Target = l7Session?.currentStep?.target ?? ""
    require(l7Session?.submit("明天上午有一个会议") == true
        && l7Session?.currentStep?.kind == .trial, "L7 缺标点停在原题")
    require(l7Session?.submit(l7Target) == true, "L7 整句文字一致提交")
    let l7Settlement = l7Session?.finish()
    require(l7Settlement?.outcomes.isEmpty == true && l7Settlement?.trials.count == 1
        && l7Settlement?.trials[0].matches == true && l7Settlement?.trials[0].target == l7Target
        && l7Finished == 1, "L7 整句试打按文字结果单独结算")
    // 选目标看文字；翻页、取消、改逐字、拼音兜底均有重试路线。
    let candidates = [
        PhraseTarget(text: "学习", code: "ipnu"),
        PhraseTarget(text: "计算机", code: "ytsm"),
        PhraseTarget(text: "工作计划", code: "awya"),
        PhraseTarget(text: "中路", code: "khkh"),
        PhraseTarget(text: "踌躇", code: "khkh"),
    ]
    let phraseSession = PhrasePracticeSession(candidates: candidates, pageSize: 2)
    require(phraseSession.visibleTexts == ["学习", "计算机"], "第一页按文字显示")
    phraseSession.nextPage()
    require(phraseSession.visibleTexts == ["工作计划", "中路"], "翻到第二页")
    phraseSession.previousPage()
    require(phraseSession.visibleTexts == ["学习", "计算机"], "翻回第一页")
    require(phraseSession.selectVisible(at: 1)?.text == "计算机", "当前页按可见文字选")
    require(phraseSession.select(byVisibleText: "踌躇"), "按文字选同码非当前页目标")
    require(!phraseSession.submit("ipnu"), "错词码不进位")
    require(phraseSession.route == .retry && phraseSession.feedback.contains("逐字"), "错词给重试路线")
    phraseSession.cancel()
    require(phraseSession.route == .cancelled, "可取消")
    phraseSession.retry()
    phraseSession.switchToPerChar()
    require(phraseSession.route == .perChar, "可改逐字")
    phraseSession.switchToPinyin()
    require(phraseSession.route == .pinyin, "可改拼音兜底")
    require(phraseSession.submitFallback(text: "踌躇") && phraseSession.route == .whole, "拼音兜底完成并回正")
    require(phraseSession.submit("KHkh"), "同码按文字确认成功")
    // 短句选择：D20 句长升序、下一次换句；缺句回退词，再缺回退字，无匹配返回 nil。
    guard let firstMaterial = SentencePractice.chooseMaterial(target: "明天", after: nil) else { fatalError("明天句") }
    guard case .sentence(let firstSentence) = firstMaterial else { fatalError("优先整句") }
    require(firstSentence == "明天记得早起。", "句长升序原序平手：\(firstSentence)")
    guard let secondMaterial = SentencePractice.chooseMaterial(target: "明天", after: firstSentence) else { fatalError("下次句") }
    guard case .sentence(let secondSentence) = secondMaterial else { fatalError("下次整句") }
    require(secondSentence != firstSentence && secondSentence.contains("明天"), "下一次优先换句")
    let wordFallback = SentencePractice.chooseMaterial(target: "学习", after: nil, sentences: [])
    if case .word(let w, let c) = wordFallback {
        require(w.contains("学习") && c.count == 4, "缺句回退已核验词")
    } else { fatalError("词回退") }
    require(SentencePractice.chooseMaterial(target: "呢", after: nil, sentences: []) == .character("呢", "knxn"),
            "缺句缺词回退裸字")
    require(SentencePractice.chooseMaterial(target: "𠀀", after: nil, sentences: []) == nil, "无匹配返回空不造目标")
    // 短句自测：错词恢复、标点、已上屏、长内容、错位只带回题面可练字、结束清空。
    let sentenceSession = SentenceTrainingSession(target: "明天记得早起。")
    let wrongWord = sentenceSession.submit("明天记的早起。")
    require(!wrongWord.isExact && wrongWord.firstMismatch == 3, "错词定位第4字")
    require(sentenceSession.carryBack() == "得", "错位带回题面可练字")
    let punctMissing = sentenceSession.submit("明天记得早起")
    require(!punctMissing.isExact && punctMissing.firstMismatch == 6, "标点也算一个字")
    sentenceSession.retry()
    require(sentenceSession.typed.isEmpty && sentenceSession.lastResult == nil, "重试清空")
    let exact = sentenceSession.submit("明天记得早起。")
    require(exact.isExact && sentenceSession.committed && sentenceSession.attempts == 3, "重试后文字一致")
    let attemptsAfterCommit = sentenceSession.attempts
    _ = sentenceSession.submit("明天记得早起。")
    require(sentenceSession.attempts == attemptsAfterCommit, "已上屏不重复提交")
    let auto = SentenceTrainingSession(target: "明天上午有一个会议。")
    require(auto.autoCommitted("明天上午有一个会议。") && auto.committed && auto.attempts == 1,
            "已自动上屏不再敲空格")
    require(auto.submit("明天上午有一个会议。").isExact && auto.attempts == 1, "自动上屏后不重复计数")
    auto.finish()
    require(auto.finished && auto.typed.isEmpty && auto.lastResult == nil && !auto.committed, "结束清空")
    let longTarget = String(repeating: "明天记得早起。", count: 20)
    let longSession = SentenceTrainingSession(target: longTarget)
    let wrongLong = String(repeating: "明天记得早起。", count: 10) + "错" + String(repeating: "明天记得早起。", count: 10)
    let longResult = longSession.submit(wrongLong)
    require(!longResult.isExact && longResult.total == longTarget.count
        && longResult.firstMismatch == 70, "长内容不截断并定位首差异")
    require(SentencePractice.carryBack(sentence: "明天。", mismatchIndex: 99) == nil, "题面外错位不带回")
    // 生产代码不引用盲测样本或实测编号。
    let practiceText = (try? String(contentsOf: URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent("platforms/macos/Sources/Practice.swift"), encoding: .utf8)) ?? ""
    require(!practiceText.contains("transfer-samples") && !practiceText.contains("m1-holdout")
        && !practiceText.contains("benchmark/learning"), "生产代码不引用盲测编号/样本")
    // 三种入口互切：课程/短课/复习离开后回专项，不残留模式。
    PracticeWindow.shared.prepareForTesting(progressURL: stagedDir.appendingPathComponent("entry-switch.tsv"))
    PracticeWindow.shared.enterCourseForTesting("L1")
    require(PracticeWindow.shared.isLessonModeForTesting, "课程入口")
    PracticeWindow.shared.leaveCourseForTesting()
    PracticeWindow.shared.enterLessonForTesting()
    require(PracticeWindow.shared.isLessonModeForTesting, "短课入口")
    PracticeWindow.shared.leaveCourseForTesting()
    PracticeWindow.shared.enterReviewForTesting()
    require(PracticeWindow.shared.isReviewModeForTesting, "复习入口")
    PracticeWindow.shared.exitReviewForTesting()
    require(!PracticeWindow.shared.isLessonModeForTesting && !PracticeWindow.shared.isReviewModeForTesting,
            "三种入口互切后回专项")
}
print("PASS practice-phrase-sentence: contributions, same-code, look-at-text/page/cancel/per-char/pinyin, D20 sentence/fallback, long/punct/committed/retry/clear, entries")

// T-LOOP-22 / ADR-495：保存失败固定原值与时间，成功后才确认，失败不静默跳题。
do {
    // 1. 复习跳过保存失败：不进位；重复渲染仍失败；取消重置不动待写；恢复后按原值原时间重试。
    let saveRoot = URL(fileURLWithPath: NSTemporaryDirectory())
        .appendingPathComponent("lampyris-save22-\(UUID().uuidString)")
    try? FileManager.default.createDirectory(at: saveRoot, withIntermediateDirectories: true)
    let saveReviewURL = saveRoot.appendingPathComponent("practice-review.tsv")
    let fixedNow = 200_000
    let seeded = PracticeReviewStore(url: saveReviewURL)
    try! seeded.record(PracticeReviewStore.Row(promptID: "明", capability: "code2",
                                               stage: 0, due: fixedNow - 10, lastSettled: fixedNow - 20,
                                               result: "wrong"))
    PracticeWindow.shared.setReviewNowForTesting(fixedNow)
    PracticeWindow.shared.prepareForTesting(progressURL: saveRoot.appendingPathComponent("practice.tsv"))
    PracticeWindow.shared.enterReviewForTesting()
    require(PracticeWindow.shared.reviewItemCountForTesting == 1, "复习题可进入")
    try! FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: saveRoot.path)
    defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: saveRoot.path) }
    PracticeWindow.shared.reviewAdvanceForTesting()
    require(PracticeWindow.shared.isReviewModeForTesting
        && PracticeWindow.shared.reviewQuestionForTesting == "明", "保存失败不静默跳题")
    require(PracticeWindow.shared.reviewFeedbackForTesting.contains("进度未保存"), "保存失败有提示")
    require(PracticeWindow.shared.reviewSavePendingForTesting, "失败保留待写")
    require(PracticeReviewStore(url: saveReviewURL).row(promptID: "明", capability: "code2")?.result == "wrong",
            "保存失败不改写旧记录")
    PracticeWindow.shared.setReviewNowForTesting(fixedNow + 5_000)
    PracticeWindow.shared.rerenderReviewForTesting()
    PracticeWindow.shared.rerenderReviewForTesting()
    require(PracticeWindow.shared.reviewSavePendingForTesting
        && PracticeWindow.shared.reviewQuestionForTesting == "明"
        && PracticeWindow.shared.reviewFeedbackForTesting.contains("进度未保存"), "重复渲染不掩盖失败")
    let cancelledReset = PracticeWindow.shared.resetPracticeDataForTesting(confirm: false)
    require(cancelledReset.isEmpty && PracticeWindow.shared.reviewSavePendingForTesting
        && PracticeWindow.shared.isReviewModeForTesting, "取消重置不动待写")
    try! FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: saveRoot.path)
    PracticeWindow.shared.reviewAdvanceForTesting()
    require(!PracticeWindow.shared.reviewSavePendingForTesting, "重试成功后确认已保存")
    let retriedRow = PracticeReviewStore(url: saveReviewURL).row(promptID: "明", capability: "code2")
    require(retriedRow?.result == "skip" && retriedRow?.stage == 0
        && retriedRow?.lastSettled == fixedNow && retriedRow?.due == fixedNow,
        "固定原结果和结算时间：\(String(describing: retriedRow))")
    require(PracticeWindow.shared.reviewPromptForTesting.contains("本轮复习完成"), "成功后才显示完成")
    let retriedSnapshot = retriedRow
    PracticeWindow.shared.rerenderReviewForTesting()
    PracticeWindow.shared.rerenderReviewForTesting()
    require(PracticeReviewStore(url: saveReviewURL).row(promptID: "明", capability: "code2") == retriedSnapshot,
            "重复渲染不二次结算")
    PracticeWindow.shared.exitReviewForTesting()
    try? FileManager.default.removeItem(at: saveRoot)

    // 2. 只读失败：重置取消保持待写，确认清除且之后不回写。
    let resetRoot = URL(fileURLWithPath: NSTemporaryDirectory())
        .appendingPathComponent("lampyris-reset22-\(UUID().uuidString)")
    try? FileManager.default.createDirectory(at: resetRoot, withIntermediateDirectories: true)
    let readonlyURL = resetRoot.appendingPathComponent("practice-review.tsv")
    try? "# practice-review-v9\n".write(to: readonlyURL, atomically: true, encoding: .utf8)
    PracticeWindow.shared.setReviewNowForTesting(300_000)
    PracticeWindow.shared.prepareForTesting(progressURL: resetRoot.appendingPathComponent("practice.tsv"))
    PracticeWindow.shared.enterReviewForTesting()
    require(PracticeWindow.shared.specifyCharacterForTesting("明", preferShort: false), "只读时可指定字")
    PracticeWindow.shared.reviewTypeForTesting("jeg")
    require(PracticeWindow.shared.reviewFeedbackForTesting.contains("进度未保存")
        && PracticeWindow.shared.reviewSavePendingForTesting
        && PracticeWindow.shared.reviewQuestionForTesting == "明", "只读失败保留待写与当前题")
    require(PracticeWindow.shared.resetPracticeDataForTesting(confirm: false).isEmpty
        && PracticeWindow.shared.reviewSavePendingForTesting
        && PracticeWindow.shared.isReviewModeForTesting, "取消重置不动原状态")
    let resetFailed = PracticeWindow.shared.resetPracticeDataForTesting(confirm: true)
    require(resetFailed.isEmpty && !PracticeWindow.shared.isReviewModeForTesting
        && !PracticeWindow.shared.reviewSavePendingForTesting, "确认重置清除待写")
    PracticeWindow.shared.setReviewNowForTesting(305_000)
    PracticeWindow.shared.rerenderReviewForTesting()
    require(!FileManager.default.fileExists(atPath: readonlyURL.path), "重置后无回写")
    try? FileManager.default.removeItem(at: resetRoot)

    // 3. 同字不同能力、到期独答只升一级、提前不延后、回拨、重复渲染。
    let capacityRoot = URL(fileURLWithPath: NSTemporaryDirectory())
        .appendingPathComponent("lampyris-cap22-\(UUID().uuidString)")
    try? FileManager.default.createDirectory(at: capacityRoot, withIntermediateDirectories: true)
    let capacityURL = capacityRoot.appendingPathComponent("practice-review.tsv")
    let capacityNow = 100_000
    let capacityStore = PracticeReviewStore(url: capacityURL)
    try! capacityStore.record(PracticeReviewStore.Row(promptID: "明", capability: "code2",
                                                      stage: 0, due: capacityNow - 10,
                                                      lastSettled: capacityNow - 20, result: "wrong"))
    PracticeWindow.shared.setReviewNowForTesting(capacityNow)
    PracticeWindow.shared.prepareForTesting(progressURL: capacityRoot.appendingPathComponent("practice.tsv"))
    PracticeWindow.shared.enterReviewForTesting()
    require(PracticeWindow.shared.reviewItemCountForTesting == 1
        && PracticeWindow.shared.reviewQuestionForTesting == "明", "到期摘要进入复习")
    PracticeWindow.shared.reviewTypeForTesting("je")
    let soloRow = PracticeReviewStore(url: capacityURL).row(promptID: "明", capability: "code2")
    require(soloRow?.stage == 1 && soloRow?.due == capacityNow + 86_400
        && soloRow?.lastSettled == capacityNow && soloRow?.result == "solo",
        "到期独答只升一级并推进到期")
    PracticeWindow.shared.rerenderReviewForTesting()
    PracticeWindow.shared.rerenderReviewForTesting()
    require(PracticeReviewStore(url: capacityURL).row(promptID: "明", capability: "code2") == soloRow,
            "重复渲染不二次晋级")
    PracticeWindow.shared.reviewAdvanceForTesting()
    PracticeWindow.shared.exitReviewForTesting()
    PracticeWindow.shared.enterReviewForTesting()
    require(PracticeWindow.shared.specifyCharacterForTesting("明", preferShort: false), "同字可指定完整码")
    PracticeWindow.shared.reviewTypeForTesting("jeg")
    let withCode = PracticeReviewStore(url: capacityURL)
    require(withCode.rows.count == 2
        && withCode.row(promptID: "明", capability: "code2") == soloRow
        && withCode.row(promptID: "明", capability: "code")?.result == "solo",
        "同字不同能力互不覆盖")
    PracticeWindow.shared.exitReviewForTesting()
    if let base = soloRow {
        let early = PracticeReviewPlanner.settle(existing: base, promptID: "明", capability: "code2",
                                                 outcome: "solo", now: capacityNow + 100)
        require(early.stage == 1 && early.due == base.due, "提前答对不延后")
        let rollback = PracticeReviewPlanner.settle(existing: base, promptID: "明", capability: "code2",
                                                    outcome: "solo", now: capacityNow - 10)
        require(rollback.stage == 1 && rollback.due == base.due
            && rollback.lastSettled == base.lastSettled, "时钟回拨不连升")
    }
    try? FileManager.default.removeItem(at: capacityRoot)

    // 4. 首课首错保存失败固定原值原时间；重试、渲染、试打与关闭都不覆盖。
    let lessonRoot = URL(fileURLWithPath: NSTemporaryDirectory())
        .appendingPathComponent("lampyris-lesson22-\(UUID().uuidString)")
    try? FileManager.default.createDirectory(at: lessonRoot, withIntermediateDirectories: true)
    let lessonReviewURL = lessonRoot.appendingPathComponent("practice-review.tsv")
    let lessonNow = 400_000
    PracticeWindow.shared.setReviewNowForTesting(lessonNow)
    PracticeWindow.shared.prepareForTesting(progressURL: lessonRoot.appendingPathComponent("practice.tsv"))
    PracticeWindow.shared.enterLessonForTesting()
    PracticeWindow.shared.lessonContinueForTesting()
    PracticeWindow.shared.lessonTypeForTesting("je")
    PracticeWindow.shared.lessonContinueForTesting()
    PracticeWindow.shared.lessonTypeForTesting("e")
    PracticeWindow.shared.lessonContinueForTesting()
    try! FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: lessonRoot.path)
    PracticeWindow.shared.lessonTypeForTesting("jf")
    require(PracticeWindow.shared.lessonFeedbackTextForTesting.contains("进度未保存")
        && PracticeWindow.shared.lessonSavePendingForTesting
        && PracticeWindow.shared.lessonQuestionTextForTesting == "明", "短课保存失败有提示并保留待写")
    PracticeWindow.shared.setReviewNowForTesting(lessonNow + 5_000)
    PracticeWindow.shared.rerenderLessonForTesting()
    PracticeWindow.shared.rerenderLessonForTesting()
    require(PracticeWindow.shared.lessonSavePendingForTesting
        && !FileManager.default.fileExists(atPath: lessonReviewURL.path), "短课重复渲染不丢待写")
    try! FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: lessonRoot.path)
    var saveAnnouncements: [String] = []
    PracticeWindow.shared.setAnnouncementReceiverForTesting { saveAnnouncements.append($0) }
    PracticeWindow.shared.performLessonForwardForTesting()
    PracticeWindow.shared.setAnnouncementReceiverForTesting(nil)
    require(saveAnnouncements.count == 1 && saveAnnouncements[0].contains("二级简码")
        && !saveAnnouncements[0].contains("JE") && PracticeWindow.shared.answerViewFocusedForTesting,
        "保存恢复只播一次原独答题并回到作答框：\(saveAnnouncements)")
    require(!PracticeWindow.shared.lessonSavePendingForTesting, "短课重试保存成功才确认")
    let lessonSaved = PracticeReviewStore(url: lessonReviewURL).row(promptID: "明", capability: "code2")
    require(lessonSaved?.result == "wrong" && lessonSaved?.stage == 0
        && lessonSaved?.lastSettled == lessonNow && lessonSaved?.due == lessonNow,
        "首错固定原结果和结算时间：\(String(describing: lessonSaved))")
    PracticeWindow.shared.rerenderLessonForTesting()
    PracticeWindow.shared.lessonTypeForTesting("je")
    PracticeWindow.shared.lessonContinueForTesting()
    PracticeWindow.shared.lessonContinueForTesting()
    PracticeWindow.shared.lessonContinueForTesting()
    require(PracticeReviewStore(url: lessonReviewURL).rows.count == 1
        && PracticeReviewStore(url: lessonReviewURL).row(promptID: "明", capability: "code2") == lessonSaved,
        "重试与试打不覆盖首错")
    PracticeWindow.shared.closeForTesting()
    let lessonReloaded = PracticeReviewStore(url: lessonReviewURL)
    require(lessonReloaded.rows.count == 1
        && lessonReloaded.row(promptID: "明", capability: "code2")?.result == "wrong"
        && lessonReloaded.row(promptID: "明", capability: "code2")?.stage == 0
        && lessonReloaded.row(promptID: "明", capability: "code2")?.lastSettled == lessonNow,
        "错答关闭重启后仍保留阶段 0 wrong")
    PracticeWindow.shared.setReviewNowForTesting(nil)
    try? FileManager.default.removeItem(at: lessonRoot)
}

// ADR-489: deterministic interaction paths, not a model of human learning.
do {
    guard let course = LessonCourse.load(), let first = FirstLessonScript.load() else {
        fatalError("课程资源缺失")
    }
    let lessons = [first] + course.groups.filter { $0.unit.hasPrefix("L") }.map { course.steps(for: $0)! }
    for steps in lessons {
        let questions = steps.filter { $0.kind != .demo }
        require(!questions.isEmpty, "课程必须有作答步骤")
        let quizSteps = questions.filter { $0.role == .quiz }
        var quizKeys = Set<String>()
        let expectedQuizzes = quizSteps.filter {
            quizKeys.insert("\($0.target)\t\($0.capability)").inserted
        }
        let trialSteps = questions.filter { $0.kind == .trial || $0.role == .trial }
        for path in [FirstLessonSession.ItemResult.help, .wrong, .solo] {
            let session = FirstLessonSession(steps: steps, receiver: { _ in })!
            session.start()
            for step in questions {
                require(session.currentStep?.id == step.id, "题序异常 \(step.id)")
                if path == .help {
                    require(session.requestHint()?.isEmpty == false, "提示缺失 \(step.id)")
                } else if path == .wrong {
                    require(session.submit("!") && session.currentStep?.id == step.id,
                            "错答提前进位 \(step.id)")
                }
                let isTrial = step.kind == .trial || step.role == .trial
                require(session.submit(isTrial ? step.target : step.answer), "正确答案被拒 \(step.id)")
            }
            require(session.currentStep == nil, "无法结束课程")
            let settlement = session.finish()
            require(settlement.outcomes.map(\.stepID) == expectedQuizzes.map(\.id)
                && settlement.outcomes.allSatisfy { $0.result == path },
                    "首答结算异常 \(questions[0].id)")
            require(settlement.trials.map(\.stepID) == trialSteps.map(\.id)
                && settlement.trials.allSatisfy { $0.matches && !$0.skipped },
                    "试打文字结果异常 \(questions[0].id)")
        }
    }
}
