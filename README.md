# agentsii

تطبيق iOS أصلي (SwiftUI) لوكلاء الذكاء الاصطناعي: محادثة ببث مباشر، وكلاء وفرق بمشرف، أدوات ومهارات، و MCP عن بعد، وكل مستخدم يحط مفاتيحه (BYOK) وتنحفظ في Keychain.

A native SwiftUI AI-agents workspace: streaming chat, agents and supervised teams, tools, skills and remote MCP — bring your own provider keys (stored in the iOS Keychain).

## Build
GitHub Actions (`.github/workflows/build.yml`) on `macos-26`:
1. `xcodegen generate`
2. Unit tests (Swift Testing)
3. Simulator screenshots + a live end-to-end check (streaming + tool calls + MCP)
4. Unsigned IPA (`CODE_SIGNING_ALLOWED=NO`) → artifact + GitHub Release

Sign on device with ESign (or any sideloading tool). No secrets live in this repo.

## Providers
OpenAI · Anthropic · Google Gemini · OpenRouter · Venice · any OpenAI-compatible URL (Groq, DeepSeek, Ollama, LM Studio…).

Fonts: IBM Plex Sans Arabic (SIL OFL, see `Agentsii/Resources/Fonts/OFL.txt`).
