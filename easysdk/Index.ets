// Public entry point for @wukongim/easysdk (HarmonyOS NEXT API 12+)

export { WuKongEasySDK } from './src/main/ets/WuKongEasySDK';
export {
  WuKongConfig,
  WuKongConfigBuilder,
  WuKongConfigOptions,
  DEFAULT_CONNECTION_TIMEOUT_MS,
  DEFAULT_REQUEST_TIMEOUT_MS,
  DEFAULT_PING_INTERVAL_MS,
  DEFAULT_PONG_TIMEOUT_MS,
  DEFAULT_MAX_RECONNECT_ATTEMPTS,
  DEFAULT_INITIAL_RECONNECT_DELAY_MS,
  DEFAULT_MAX_RECONNECT_DELAY_MS,
  DEFAULT_MAX_IN_FLIGHT,
  DEFAULT_MAX_MESSAGE_SIZE
} from './src/main/ets/WuKongConfig';

export { WuKongChannelType } from './src/main/ets/enums/WuKongChannelType';
export { WuKongDeviceFlag } from './src/main/ets/enums/WuKongDeviceFlag';
export { WuKongEvent, ALL_WUKONG_EVENTS } from './src/main/ets/enums/WuKongEvent';
export { WuKongErrorCode } from './src/main/ets/enums/WuKongErrorCode';
export { WuKongReasonCode } from './src/main/ets/enums/WuKongReasonCode';

export {
  WuKongError,
  WuKongConfigurationError,
  WuKongAuthenticationError,
  WuKongNetworkError,
  WuKongNotConnectedError,
  WuKongConnectionTimeoutError,
  WuKongProtocolError,
  WuKongServerError,
  WuKongInvalidChannelError,
  WuKongMessageTooLargeError,
  WuKongBackpressureError
} from './src/main/ets/errors/WuKongError';

export { Header, HeaderOptions } from './src/main/ets/models/Header';
export { MessageSetting, MessageSettingOptions } from './src/main/ets/models/MessageSetting';
export { AgentRouting, AgentRoutingOptions } from './src/main/ets/models/AgentRouting';
export { SendOptions, SendOptionsInit } from './src/main/ets/models/SendOptions';
export { MessagePayload, WKPayloadInput } from './src/main/ets/models/MessagePayload';
export { ConnectResult, ConnectResultInit } from './src/main/ets/models/ConnectResult';
export { SendResult, SendResultInit } from './src/main/ets/models/SendResult';
export { Message, MessageInit } from './src/main/ets/models/Message';
export { EventNotification, EventNotificationInit, EventDataValue } from './src/main/ets/models/EventNotification';
export { DisconnectInfo, DisconnectInfoInit } from './src/main/ets/models/DisconnectInfo';
export { ReconnectingInfo } from './src/main/ets/models/ReconnectingInfo';

export {
  EventListenerToken,
  ConnectListener,
  DisconnectListener,
  MessageListener,
  CustomEventListener,
  ErrorListener,
  SendAckListener,
  ReconnectingListener
} from './src/main/ets/listener/EventListener';
