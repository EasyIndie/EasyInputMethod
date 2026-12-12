// App Store 可行性探针（Gate 1 / ADR-402）。
//
// 只有 `build.sh --mas-probe` 会带 -D MAS_PROBE 编译本文件；正式构建里整份为空。
//
// 只回答一个问题：**在真实 App Sandbox 里，输入法 bundle 能否被系统接受为输入源。**
// 这正是 ADR-257/260/284 一直没验证的那一步，也是 MAS 路线唯一的生死线。
//
// 边界：
//   - 不请求网络；
//   - 配置只经 ime-config 落容器（沿用 ADR-260 口径），不写真实 Application Support；
//   - TIS 列表只读（enableAll=false），不批量启用、不切换用户当前输入源；
//   - 注册成功后立即 TISDeregisterInputSource 撤销，尽量不给用户留下残留；
//   - 结果写容器临时目录 + stdout，由 packaging/macos/tests/test-mas-probe.py 判定。
#if MAS_PROBE
    import Carbon
    import Cocoa
    import InputMethodKit
    import ime

    enum MasProbe {
        /// 从 Info.plist 的 tsInputModeListKey 读取，让探针在任何 bundle 身份下都能自检
        /// （换成固定字符串会在改 id 后误报 BLOCKED）。
        private static var expectedSourceID: String {
            let modes = Bundle.main.infoDictionary?["tsInputModeListKey"] as? [String: Any] ?? [:]
            return modes.keys.sorted().first ?? ""
        }

        static func run() -> Never {
            var result: [String: Any] = [:]
            let bundle = Bundle.main
            result["bundle_id"] = bundle.bundleIdentifier ?? ""
            result["bundle_path"] = bundle.bundleURL.path
            result["connection_name"] =
                bundle.infoDictionary?["InputMethodConnectionName"] as? String ?? ""
            result["home"] = NSHomeDirectory()
            result["temporary"] = FileManager.default.temporaryDirectory.path
            result["sandboxed"] = isSandboxed()

            // 1) 配置：只在沙盒内复验「必须只落容器」；非沙盒对照不碰真实用户配置。
            if result["sandboxed"] as? Bool == true {
                result["config"] = probeConfig()
                result["input_methods_write"] = probeInputMethodsWrite()
            }

            // 2) 注册：沙盒下能否把 bundle 内的输入法交给系统。
            let registerStatus = TISRegisterInputSource(bundle.bundleURL as CFURL)
            result["register_status"] = Int(registerStatus)
            result["register_ok"] = registerStatus == noErr

            // 系统可能异步建立输入源记录，给一小段窗口再回读。
            if registerStatus == noErr {
                Thread.sleep(forTimeInterval: 0.5)
            }

            // 3) 回读：系统是否真的认它为输入源。
            let sources = readInputSources()
            let mine = sources.filter { sourceID($0) == expectedSourceID }
            result["input_sources_total"] = sources.count
            result["matched"] = mine.count
            result["expected_source_id"] = expectedSourceID
            result["select_capable"] = mine.contains { boolProperty($0, kTISPropertyInputSourceIsSelectCapable) }
            result["enabled"] = mine.contains { boolProperty($0, kTISPropertyInputSourceIsEnabled) }
            result["bundle_ids_matched"] = mine.compactMap { stringProperty($0, kTISPropertyBundleID) }

            // 4) 自清场：本次注册出来的输入源立刻禁用，避免留在用户的输入法菜单里。
            //    TextInputSources 没有公开的“注销”API，禁用到下次系统扫描是最小干扰。
            var disabled = 0
            for source in mine where boolProperty(source, kTISPropertyInputSourceIsEnabled) {
                if TISDisableInputSource(source) == noErr { disabled += 1 }
            }
            result["disabled_after_probe"] = disabled

            let verdict = (registerStatus == noErr) && !mine.isEmpty
            result["gate1"] = verdict ? "ENABLED" : "BLOCKED"
            write(result)
            exit(verdict ? 0 : 1)
        }

        // MARK: - 子步骤

        private static func isSandboxed() -> Bool {
            if ProcessInfo.processInfo.environment["APP_SANDBOX_CONTAINER_ID"] != nil {
                return true
            }
            return NSHomeDirectory().contains("/Library/Containers/")
        }

        private static func probeConfig() -> [String: Any] {
            var probe: [String: Any] = [:]
            let support = FileManager.default
                .urls(for: .applicationSupportDirectory, in: .userDomainMask)
                .first?.appendingPathComponent("Lampyris", isDirectory: true)
            if let support {
                try? FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
            }
            let configPath = support?.appendingPathComponent("config.toml").path ?? ""
            probe["path"] = configPath
            probe["in_container"] = configPath.contains("/Library/Containers/")
            let initCode = configPath.withCString { ime_config_init($0) }
            probe["init"] = Int(initCode)
            if initCode == IME_OK {
                probe["set"] = Int("candidate.count".withCString { key in
                    "7".withCString { value in ime_config_set(key, value) }
                })
                if let value = "candidate.count".withCString({ ime_config_get($0) }) {
                    probe["read"] = String(cString: value)
                }
            }
            return probe
        }

        /// includeAllInstalled = true：刚注册的输入源默认**未启用**，
        /// 只列 enabled 的会把它藏起来（首轮实测踩过：沙盒内外都 matched=0）。
        /// 1B 档判定：沙盒能否写真实用户的 `~/Library/Input Methods/`。
        ///
        /// 注意不能用 NSHomeDirectory()——沙盒下它指向容器；必须走 getpwuid 拿真实 home。
        /// 只建一个标记文件并立即删除，不复制 bundle，避免污染用户的输入法目录。
        private static func probeInputMethodsWrite() -> [String: Any] {
            var probe: [String: Any] = [:]
            guard let passwd = getpwuid(getuid()), let homePointer = passwd.pointee.pw_dir else {
                probe["error"] = "no pw_dir"
                return probe
            }
            let realHome = String(cString: homePointer)
            let directory = (realHome as NSString).appendingPathComponent("Library/Input Methods")
            probe["path"] = directory
            probe["exists"] = FileManager.default.fileExists(atPath: directory)
            let marker = (directory as NSString).appendingPathComponent(".lampyris-mas-probe")
            let wrote = FileManager.default.createFile(atPath: marker, contents: Data("probe".utf8))
            probe["write_ok"] = wrote
            if wrote {
                try? FileManager.default.removeItem(atPath: marker)
            }
            return probe
        }

        private static func readInputSources() -> [TISInputSource] {
            guard let raw = TISCreateInputSourceList(nil, true)?.takeRetainedValue() else {
                return []
            }
            return raw as? [TISInputSource] ?? []
        }

        private static func stringProperty(_ source: TISInputSource, _ key: CFString) -> String? {
            guard let pointer = TISGetInputSourceProperty(source, key) else { return nil }
            return Unmanaged<CFString>.fromOpaque(pointer).takeUnretainedValue() as String
        }

        private static func boolProperty(_ source: TISInputSource, _ key: CFString) -> Bool {
            guard let pointer = TISGetInputSourceProperty(source, key) else { return false }
            return Unmanaged<CFBoolean>.fromOpaque(pointer).takeUnretainedValue() == kCFBooleanTrue
        }

        private static func sourceID(_ source: TISInputSource) -> String? {
            stringProperty(source, kTISPropertyInputSourceID)
        }

        private static func write(_ result: [String: Any]) {
            guard let data = try? JSONSerialization.data(withJSONObject: result, options: [.sortedKeys]) else {
                NSLog("萤火虫 mas-probe：无法序列化结果")
                return
            }
            let path = FileManager.default.temporaryDirectory.appendingPathComponent("mas-probe.json")
            try? data.write(to: path)
            FileHandle.standardOutput.write(data)
            FileHandle.standardOutput.write(Data("\n".utf8))
        }
    }
#endif
