/**
 * SDK error categories for diagnostics and application error handling.
 */
export enum WuKongErrorCode {
  /** Authentication rejected by server */
  AUTH_FAILED = 1001,
  /** Underlying WebSocket transport or network failure */
  NETWORK_ERROR = 1002,
  /** Channel ID or channel type is invalid */
  INVALID_CHANNEL = 1003,
  /** Outgoing or incoming JSON-RPC frame exceeds configured maxMessageSize */
  MESSAGE_TOO_LARGE = 1004,
  /** Operation requires an active authenticated connection */
  NOT_CONNECTED = 1005,
  /** Connection, handshake, heartbeat, or request timed out */
  CONNECTION_TIMEOUT = 1006,
  /** SDK configuration or method arguments are invalid */
  INVALID_CONFIG = 1007,
  /** Server rejected the RPC request with an error or non-success reasonCode */
  SERVER_ERROR = 1008,
  /** Malformed JSON-RPC frame or missing protocol field */
  PROTOCOL_ERROR = 1009,
  /** Local in-flight request limit reached */
  BACKPRESSURE = 1010,
  /** Unclassified error */
  UNKNOWN_ERROR = 9999
}
