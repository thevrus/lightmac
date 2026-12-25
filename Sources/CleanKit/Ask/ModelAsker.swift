// Apple's on-device model (Foundation Models framework, macOS 26+). It runs on this Mac: the
// question, the scan and the answer never leave it. The model gets five tools, each a thin
// wrapper over `AskTools.run`, which only reads the snapshot. It returns a kind and paths,
// never words: `AskEngine.answer` writes the answer.
#if canImport(FoundationModels)
    import Foundation
    import FoundationModels

    @available(macOS 26.0, *)
    public struct ModelAsker: Asker {
        public var context: AskContext

        public init(context: AskContext) { self.context = context }

        public var availability: AskAvailability {
            switch SystemLanguageModel.default.availability {
            case .available: .available
            case .unavailable(.deviceNotEligible): .unavailable("this Mac does not support Apple Intelligence")
            case .unavailable(.appleIntelligenceNotEnabled): .unavailable("Apple Intelligence is turned off in System Settings")
            case .unavailable(.modelNotReady): .unavailable("the model is not downloaded yet")
            case .unavailable: .unavailable("Apple Intelligence is not available")
            }
        }

        static let instructions = """
            You sort questions for the Ask feature of a Mac cleaning app. You never write the answer: the app writes it.
            First decide: is the question about files, folders, caches or disk space on this Mac? If not (weather, news, \
            jokes, code, other topics), kind is other and paths is empty. The list of items is only there for questions about files.
            You return two things.
            kind, one of:
            - safe: what can be cleaned, deleted or freed
            - overview: what uses the space, why the disk is full
            - grew: what changed or grew since the scan before
            - fresh: leftovers, the fresh Mac score
            - explain: what one item is, or whether one item is safe
            - hello: a greeting or thanks
            - about: a question about you or how you work
            - other: anything that is not about files or disk space on this Mac
            paths: up to 8 paths of the items the question is about, copied exactly from the list or from a tool result. \
            Leave it empty for a general question. Use the tools to find items the question mentions.
            """

        /// All the model may return. There is no field for words: nothing it writes is shown.
        @Generable(description: "The kind of question and the items it is about")
        struct Pick {
            @Guide(
                description: "The kind of question; other when it is not about files or disk space",
                .anyOf(["safe", "overview", "grew", "fresh", "explain", "hello", "about", "other"]))
            var kind: String
            @Guide(description: "Paths of the items the question is about, copied exactly", .maximumCount(8))
            var paths: [String]
        }

        /// The tools the session gets. Their names are exactly `AskToolCall.names`.
        static func tools(_ tools: AskTools) -> [any Tool] {
            [
                ListItems(tools: tools), ExplainItem(tools: tools), DescribeRule(tools: tools), WhatGrew(tools: tools),
                FreshScoreTool(tools: tools),
            ]
        }

        public func ask(_ question: String) async -> AskAnswer {
            guard case .available = availability else {
                if case .unavailable(let why) = availability { return await RuleAsker(context: context, reason: why).ask(question) }
                return await RuleAsker(context: context).ask(question)
            }
            if let talk = RuleAsker.smallTalk(question) { return RuleAsker(context: context).say(talk) }
            // Live facts, a named tool and "I cannot answer that" are decided by the words, before the model.
            if let early = await AskEngine.preanswer(question, context: context) { return early }
            // One read of the fresh score serves the tools and the answer.
            var context = context
            let fresh = context.fresh.map(FreshOnce.init)
            if let fresh { context.fresh = { await fresh.get() } }
            let tools = AskTools(context)
            guard context.report != nil else { return await RuleAsker(context: context).answer(question) }
            let prompt = """
                \(tools.overview())
                Biggest items:
                \(tools.biggest(.all, limit: 6).map(tools.line).joined(separator: "\n"))

                Question: \(AskTools.clip(question, 500))
                """
            do {
                let session = LanguageModelSession(tools: Self.tools(tools), instructions: Self.instructions)
                let pick = try await session.respond(
                    to: prompt, generating: Pick.self, options: GenerationOptions(temperature: 0.2, maximumResponseTokens: 400)
                ).content
                return await AskEngine.answer(kind: pick.kind, paths: pick.paths, question: question, context: context)
            } catch {
                var answer = await RuleAsker(context: context).answer(question)
                answer.note = "Answered by LightMac, not the AI."
                return answer
            }
        }

        // MARK: Tools (read-only)

        struct ListItems: Tool {
            let tools: AskTools
            let name = "listItems"
            let description = "Lists the biggest items of the last scan in one group, with path, size, tier and reason."

            @Generable
            struct Arguments {
                @Guide(description: "Which items", .anyOf(["safe", "needsDecision", "inUse", "protected", "all"]))
                var group: String
                @Guide(description: "How many items", .range(1...10))
                var limit: Int
            }

            func call(arguments: Arguments) async throws -> String {
                await tools.run(.listItems(group: AskGroup(rawValue: arguments.group) ?? .all, limit: arguments.limit))
            }
        }

        struct ExplainItem: Tool {
            let tools: AskTools
            let name = "explainItem"
            let description = "Explains one item of the last scan: what it is, its tier, why, and how to get it back."

            @Generable
            struct Arguments {
                @Guide(description: "A path or a name, for example ~/Library/Caches/Homebrew or Xcode")
                var query: String
            }

            func call(arguments: Arguments) async throws -> String { await tools.run(.explainItem(query: arguments.query)) }
        }

        struct DescribeRule: Tool {
            let tools: AskTools
            let name = "describeRule"
            let description = "Describes a kind of file the app knows (a cache, a build folder), whether or not this Mac has it."

            @Generable
            struct Arguments {
                @Guide(description: "A name, for example DerivedData or npm")
                var query: String
            }

            func call(arguments: Arguments) async throws -> String { await tools.run(.describeRule(query: arguments.query)) }
        }

        struct WhatGrew: Tool {
            let tools: AskTools
            let name = "whatGrew"
            let description = "Lists what is new or bigger than in the scan before."

            @Generable
            struct Arguments {
                @Guide(description: "How many items", .range(1...10))
                var limit: Int
            }

            func call(arguments: Arguments) async throws -> String { await tools.run(.whatGrew(limit: arguments.limit)) }
        }

        struct FreshScoreTool: Tool {
            let tools: AskTools
            let name = "freshScore"
            let description = "How far this Mac is from a fresh install: leftovers that no installed app or tool owns."

            @Generable
            struct Arguments {
                @Guide(description: "How many of the biggest leftovers to list", .range(0...5))
                var limit: Int
            }

            func call(arguments: Arguments) async throws -> String { await tools.run(.freshScore(limit: arguments.limit)) }
        }
    }
#endif
