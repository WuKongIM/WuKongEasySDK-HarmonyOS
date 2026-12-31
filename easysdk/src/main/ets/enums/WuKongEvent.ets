/**
 * Event names emitted by WuKongEasySDK.
 */
export enum WuKongEvent {
  /** Connection established and authenticated */
  CONNECT = 'connect',
  /** Connection closed (manual, transport loss, heartbeat timeout, or server disconnect) */
  DISCONNECT = 'disconnect',
  /** Incoming message received (automatically acknowledged with recvack) */
  MESSAGE = 'message',
  /** Best-effort online custom event notification (no recvack, no offline replay) */
  CUSTOM_EVENT = 'customevent',
  /** Operational, transport, protocol, or authentication error */
  ERROR = 'error',
  /** Send acknowledgment notification */
  SEND_ACK = 'sendack',
  /** Reconnection attempt scheduled */
  RECONNECTING = 'reconnecting'
}

export const ALL_WUKONG_EVENTS: Array<WuKongEvent> = [
  WuKongEvent.CONNECT,
  WuKongEvent.DISCONNECT,
  WuKongEvent.MESSAGE,
  WuKongEvent.CUSTOM_EVENT,
  WuKongEvent.ERROR,
  WuKongEvent.SEND_ACK,
  WuKongEvent.RECONNECTING
];
