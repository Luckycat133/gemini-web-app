## Summary

- What does this PR change and why?

## Scope & Safety Checklist

- [ ] Strictly scoped to the local reverse-engineered Gemini Web Studio ecosystem (no official Gemini/Vertex AI API keys or models added)
- [ ] Zero raw cookies, tokens, prompt/response bodies, or personal machine paths logged or committed
- [ ] `GeminiWebCoreKit` remains free of SwiftUI imports and uses injectable paths for offline tests
- [ ] `swift build` passes with `0` warnings and `swift test` passes with `0` failures and `0` leaked preference plists
- [ ] User-visible UI text is localized in both English and Simplified Chinese (`lang.text(zh:en:)`)
- [ ] Screenshots attached (for UI changes, Light & Dark modes if applicable)
