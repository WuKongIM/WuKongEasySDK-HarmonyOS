# WuKongEasySDK for HarmonyOS (`@wukongim/easysdk`)

[中文文档](./README_zh.md)

Lightweight HarmonyOS NEXT (API 12+) ArkTS HAR library for [WuKongIM](https://github.com/WuKongIM/WuKongIM) real-time messaging over WebSocket JSON-RPC 2.0.

## Features

- **Strict ArkTS (API 12+)**: Built on `@kit.NetworkKit`, `@kit.ArkTS`, and `@kit.PerformanceAnalysisKit` with zero third-party runtime dependencies and single root export (`@wukongim/easysdk`).
- **Singleton & Independent Peers**: Use `WuKongEasySDK.getInstance()` for a shared connection or `WuKongEasySDK.createInstance()` for isolated connections.
- **Durable AI Streaming Ready**: Typed `SendOptions` + `MessageSetting({ stream: true })`, optional WuKongIM v3 `AgentRouting`, and online `EventNotification` (`onCustomEvent`) decoding without sending `recvack`.
- **Resilient Transport**: Generation-fenced WebSocket lifecycle, full-phase connection timeout, heartbeat keepalive (close code `4000` on pong timeout), bounded in-flight backpressure, and exponential backoff reconnection with jitter.
- **Safe Logging by Default**: Diagnostic logging is disabled by default (`debugLogging: false`). Enabled logs emit sanitized operational metadata only; all public models redact sensitive fields in `toString()`.

## Requirements

- HarmonyOS NEXT (API 12+ / `5.0.0(12)`)
- Permissions in `module.json5`:
  ```json5
  "requestPermissions": [
    { "name": "ohos.permission.INTERNET" },
    { "name": "ohos.permission.GET_NETWORK_INFO" }
  ]
  ```

## Installation

```bash
ohpm install @wukongim/easysdk@1.0.0
```

## Quick Start

Credentials (`uid`, short-lived `token`, and `websocketUrl`) must come from your **trusted application backend**. Never expose the WuKongIM HTTP API directly to client apps. Default `deviceFlag` is `WuKongDeviceFlag.APP` (`0`).

```arkts
import {
  ConnectResult,
  DisconnectInfo,
  EventListenerToken,
  Message,
  MessagePayload,
  WuKongChannelType,
  WuKongConfig,
  WuKongEasySDK,
  WuKongError
} from '@wukongim/easysdk';

const sdk = WuKongEasySDK.createInstance();
sdk.init(
  WuKongConfig.builder()
    .serverUrl(bootstrap.websocketUrl)
    .uid(bootstrap.uid)
    .token(bootstrap.token)
    .connectionTimeout(15000)
    .requestTimeout(15000)
    .maxReconnectAttempts(5)
    .debugLogging(false)
    .build()
);

const tokens: Array<EventListenerToken> = [
  sdk.onConnect((_result: ConnectResult) => {
    // Connected and authenticated
  }),
  sdk.onMessage((message: Message) => {
    const body = message.payloadAsRecord();
    // Deduplicate by message.messageId before updating UI
  }),
  sdk.onDisconnect((_info: DisconnectInfo) => {
    // Connection closed
  }),
  sdk.onError((_error: WuKongError) => {
    // Inspect error.code / error.reasonCode
  })
];

await sdk.connect();

const ack = await sdk.send(
  'bob',
  WuKongChannelType.PERSON,
  MessagePayload.text('Hello from HarmonyOS EasySDK')
);

// Teardown
for (let i = 0; i < tokens.length; i++) {
  sdk.removeListener(tokens[i]);
}
sdk.destroy();
```

## Streaming Replies (`SendOptions` + `onCustomEvent`)

```arkts
import { MessageSetting, SendOptions, WuKongChannelType, MessagePayload } from '@wukongim/easysdk';

const ack = await producer.send(
  'room-42',
  WuKongChannelType.GROUP,
  MessagePayload.text(''),
  new SendOptions({
    clientMsgNo: 'reply-42',
    setting: new MessageSetting({ stream: true })
  })
);
```

See `entry/src/main/ets/pages/StreamingChatPage.ets` and `entry/src/main/ets/stream/StreamTimeline.ets` for bounded UTF-8 byte-offset delta merging and `/channel/messagesync` (`event_summary_mode: "full"`) recovery.

## Building & Testing

```bash
# HarmonyOS HAR & Demo HAP
ohpm install --all
hvigorw assembleHar --mode module -p module=easysdk@default -p product=default
hvigorw assembleHap --mode module -p module=entry@default -p product=default

# Cross-environment CI checks (ArkTS static rules, unit tests, and live WuKongIM E2E)
cd tools/node-verify
npm ci
npm run typecheck
npm run lint:arkts
npm test
```

## License

Apache-2.0
