# WuKongEasySDK 鸿蒙版 (`@wukongim/easysdk`)

[English Documentation](./README.md)

面向 **HarmonyOS NEXT（API 12+）** 的轻量级 [WuKongIM](https://github.com/WuKongIM/WuKongIM) ArkTS HAR 库，基于 WebSocket JSON-RPC 2.0 协议实现实时在线消息收发与 AI 流式事件接入。

## 核心特性

- **严格 ArkTS（API 12+）**：基于 `@kit.NetworkKit`、`@kit.ArkTS`、`@kit.PerformanceAnalysisKit` 实现，零第三方运行时依赖，根入口 `@wukongim/easysdk` 一站导出全部公开类型。
- **共享单例与独立实例**：支持 `WuKongEasySDK.getInstance()` 进程单例，也支持 `WuKongEasySDK.createInstance()` 创建相互独立的连接实例。
- **原生流式回复支持**：提供强类型 `SendOptions`、`MessageSetting({ stream: true })`、可选 v3 `AgentRouting`，以及自动解码 JSON 字符串且绝不发 `recvack` 的 `onCustomEvent`。
- **健壮连接生命周期**：连接代际隔离（generation fence）、握手+鉴权全阶段超时、心跳保活（超时关闭码 `4000`）、有界在途请求背压与指数退避重连。
- **默认安全脱敏**：`debugLogging` 默认关闭；开启后也仅记录脱敏操作元数据，绝不打印 Token、UID、URL、Payload 或原始帧；全部公开模型 `toString()` 均已脱敏。

## 环境与权限要求

- HarmonyOS NEXT（API 12+ / `5.0.0(12)`）
- 在 `entry/src/main/module.json5` 中声明网络权限：
  ```json5
  "requestPermissions": [
    { "name": "ohos.permission.INTERNET" },
    { "name": "ohos.permission.GET_NETWORK_INFO" }
  ]
  ```

## 安装

```bash
ohpm install @wukongim/easysdk@1.0.0
```

## 快速接入

连接材料（`uid`、短期 `token`、`websocketUrl`）必须由**受信业务后端**下发，客户端切勿直连 WuKongIM HTTP API。默认设备类别为 `WuKongDeviceFlag.APP`（`0`）。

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
    // 连接并认证成功
  }),
  sdk.onMessage((message: Message) => {
    const body = message.payloadAsRecord();
    // 按 message.messageId 去重后再更新界面
  }),
  sdk.onDisconnect((_info: DisconnectInfo) => {
    // 连接已断开
  }),
  sdk.onError((_error: WuKongError) => {
    // 根据 error.code / error.reasonCode 处理错误
  })
];

await sdk.connect();

const ack = await sdk.send(
  'bob',
  WuKongChannelType.PERSON,
  MessagePayload.text('你好，来自 HarmonyOS EasySDK')
);

// 页面或账号退出时清理资源
for (let i = 0; i < tokens.length; i++) {
  sdk.removeListener(tokens[i]);
}
sdk.destroy();
```

## 流式消息与 Demo

示例工程 `entry/` 内置：
- **基础收发 Demo**（`BasicChatPage.ets`）：单聊收发与一键同屏 Alice ↔ Bob 双向验证；
- **AI 流式聊天 Demo**（`StreamingChatPage.ets` + `StreamTimeline.ets`）：双独立实例演示 `SendOptions` + `MessageSetting({ stream: true })`、UTF-8 字节偏移增量合并、取消/失败终态保护及 `/channel/messagesync` (`event_summary_mode: "full"`) 历史恢复。

## 构建与验收

```bash
# 构建 HarmonyOS HAR 与示例 HAP
ohpm install --all
hvigorw assembleHar --mode module -p module=easysdk@default -p product=default
hvigorw assembleHap --mode module -p module=entry@default -p product=default

# 运行跨平台离线协议/脱敏/状态机测试
cd tools/node-verify
npm ci
npm run typecheck
npm run lint:arkts
npm test
```

## 开源协议

Apache-2.0
