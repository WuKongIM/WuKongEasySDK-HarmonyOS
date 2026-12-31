# Changelog

All notable changes to WuKongEasySDK for HarmonyOS (`@wukongim/easysdk`) will be documented in this file.

## [1.0.0] - 2026-12-31

### Added
- Initial HarmonyOS NEXT (API 12+) ArkTS HAR library (`@wukongim/easysdk`) implementing WuKongIM WebSocket JSON-RPC 2.0 messaging.
- Process-shared singleton (`WuKongEasySDK.getInstance()`) and independently owned peers (`WuKongEasySDK.createInstance()`).
- Strongly-typed event subscription API (`onConnect`, `onDisconnect`, `onMessage`, `onCustomEvent`, `onError`, `onSendAck`, `onReconnecting`) with opaque `EventListenerToken` cleanup.
- Typed streaming base-message sending (`SendOptions` + `MessageSetting({ stream: true })`), optional v3 `AgentRouting`, and online `EventNotification` (`CustomEvent`) decoding without sending `recvack`.
- Generation-fenced WebSocket connection lifecycle, full-phase connection timeout, heartbeat keepalive (close code `4000` on pong timeout), exponential backoff reconnection with jitter, and bounded in-flight request limits.
- Default-disabled diagnostic logging with sanitized operational metadata only and redacted `toString()` on all public models and errors.
- HarmonyOS NEXT demo application (`entry` HAP) with Basic Chat and AI Streaming Chat (`StreamTimeline` UTF-8 byte-offset projection and `/channel/messagesync` recovery), plus `@ohos/hypium` and `ohosTest` acceptance suites.
