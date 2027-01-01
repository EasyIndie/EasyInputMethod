import Cocoa

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
var postCount = 0
let practice = PracticeWindow.shared
practice.show()
func respond(_ value: String) {
    print(value)
    fflush(stdout)
}
Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
    if (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool == true {
        exit(3)
    }
}
DispatchQueue.global().async {
    while let action = readLine() {
        DispatchQueue.main.sync {
            postCount = 0
            guard app.isActive, practice.windowForTesting?.isKeyWindow == true else {
                respond("INACTIVE")
                return
            }
            switch action {
            case "ready": break
            case "demo": practice.entryStartLessonForTesting()
            case "guided", "month", "quiz", "save", "trial": practice.performLessonForwardForTesting()
            case "wrong", "fail": practice.lessonTypeForTesting("jf")
            case "key": practice.lessonTypeForTesting("e")
            case "copy", "retry": practice.lessonTypeForTesting("je")
            default: exit(2)
            }
            let prompt = practice.lessonPromptTextForTesting
            let feedback = practice.lessonFeedbackTextForTesting
            let hidden = !prompt.contains("JE") && !practice.lessonExplanationAXForTesting.contains("JE")
            let ok: Bool
            switch action {
            case "ready": ok = practice.windowForTesting?.isVisible == true
            case "demo": ok = feedback.contains("示范")
            case "guided": ok = prompt.contains("JE")
            case "copy": ok = feedback.contains("跟上了")
            case "month": ok = prompt.contains("月")
            case "key": ok = feedback.contains("找到了")
            case "quiz": ok = hidden && practice.lessonQuestionTextForTesting == "明"
            case "wrong": ok = feedback.contains("第一位对了")
            case "fail": ok = feedback.contains("进度未保存")
            case "save":
                ok = hidden && !practice.lessonSavePendingForTesting
                    && practice.answerViewFocusedForTesting
                    && practice.lessonQuestionTextForTesting == "明"
                    && !feedback.contains("进度未保存")
            case "retry": ok = feedback.contains("重试完成")
            default: ok = prompt.contains("试打框输入「明」")
            }
            respond(ok ? "OK \(postCount)" : "FAIL")
        }
    }
    exit(0)
}
app.run()

func probeTrace(_ phase: String) {
    if phase == "post" { postCount += 1 }
    let responder = NSApp.keyWindow?.firstResponder.map { String(describing: type(of: $0)) } ?? "nil"
    let stamp = ProcessInfo.processInfo.systemUptime
    FileHandle.standardError.write(Data("trace \(stamp) \(phase) \(responder)\n".utf8))
}
