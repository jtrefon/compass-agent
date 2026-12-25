# MVP Scope

Goal: a usable local-first agent in one window — ask a question about a workspace, let the model read/edit files and run approved commands, see every action and its result, and never lose a conversation.

## In scope (MVP = Phases 1–3)

| Phase | Deliverable | Exit criteria |
|---|---|---|
| **1. Vertical slice** | Single SwiftUI window, one pinned local MLX model streaming replies, `read` tool executes once | `./Scripts/test.sh` green; app launches on macOS 27 and streams tokens with no weights pre-bundled |
| **2. Core tool loop** | `AgentLoop` (single loop, cap 12), `MLXGuidedGeneration` tool calls, tools: `read`, `write`, `edit`, `search` (`rg`), `bash` | Weight-free `MLXScriptedLM` test drives a 3-tool turn and asserts final files on disk |
| **3. Permissions & persistence** | 3 permission tiers, approval UI, `sandbox-exec` for `bash`, JSONL conversation history, Stop/cancel | A rejected `bash` call never executes; Stop terminates child process; history survives relaunch |

## Explicitly out of scope (do not implement "just in case")

- RAG, embeddings, vector store, FAISS, CoreML, codebase symbol index
- Code editor, syntax highlighting, tabs, minimap, file tree, inline/FIM completion
- Terminal emulator UI, problems panel, status bar, command palette, plugin/extension registry
- Multi-conversation tabs, conversation archive, project switching UI (single workspace chosen at launch or via Open dialog)
- Multiple providers, provider marketplace, API key management, remote models (interface exists; implementation deferred)
- MCP, parallel agents, subagents, task plans, working memory, "mission control", prompt tuning frameworks
- Legacy macOS / Intel support, legacy session migration, tool aliases, custom tool-call text parsers
- Web search / web fetch tools (add after MVP if needed)

## Quality bar

- Strict Swift 6 concurrency, zero warnings.
- All engine tests run without downloading weights or hitting the network.
- Every tool has unit tests covering: valid input, invalid schema, path escape, timeout, cancellation.
- No `.ide/` or other state written into the user's workspace.
- One `AppContainer`, no singletons, no global event bus.
