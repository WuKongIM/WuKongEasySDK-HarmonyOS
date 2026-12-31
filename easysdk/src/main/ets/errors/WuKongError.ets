import { WuKongErrorCode } from '../enums/WuKongErrorCode';

/**
 * Base error emitted or thrown by WuKongEasySDK.
 * Error descriptions are kept operational and never embed tokens, URLs, or payloads.
 */
export class WuKongError extends Error {
  public readonly code: WuKongErrorCode;
  public readonly reasonCode?: number;

  constructor(code: WuKongErrorCode, message: string, reasonCode?: number) {
    super(message);
    this.name = 'WuKongError';
    this.code = code;
    this.reasonCode = reasonCode;
  }

  public toString(): string {
    const suffix = this.reasonCode !== undefined ? `, reasonCode=${this.reasonCode}` : '';
    return `${this.name}(code=${this.code}${suffix}, message=${this.message})`;
  }
}

export class WuKongConfigurationError extends WuKongError {
  constructor(message: string) {
    super(WuKongErrorCode.INVALID_CONFIG, message);
    this.name = 'WuKongConfigurationError';
  }
}

export class WuKongAuthenticationError extends WuKongError {
  constructor(message: string, reasonCode?: number) {
    super(WuKongErrorCode.AUTH_FAILED, message, reasonCode);
    this.name = 'WuKongAuthenticationError';
  }
}

export class WuKongNetworkError extends WuKongError {
  constructor(message: string) {
    super(WuKongErrorCode.NETWORK_ERROR, message);
    this.name = 'WuKongNetworkError';
  }
}

export class WuKongNotConnectedError extends WuKongError {
  constructor(message: string = 'Not connected to server. Call connect() first.') {
    super(WuKongErrorCode.NOT_CONNECTED, message);
    this.name = 'WuKongNotConnectedError';
  }
}

export class WuKongConnectionTimeoutError extends WuKongError {
  constructor(message: string = 'Operation timed out') {
    super(WuKongErrorCode.CONNECTION_TIMEOUT, message);
    this.name = 'WuKongConnectionTimeoutError';
  }
}

export class WuKongProtocolError extends WuKongError {
  constructor(message: string) {
    super(WuKongErrorCode.PROTOCOL_ERROR, message);
    this.name = 'WuKongProtocolError';
  }
}

export class WuKongServerError extends WuKongError {
  constructor(message: string, reasonCode?: number) {
    super(WuKongErrorCode.SERVER_ERROR, message, reasonCode);
    this.name = 'WuKongServerError';
  }
}

export class WuKongInvalidChannelError extends WuKongError {
  constructor(message: string) {
    super(WuKongErrorCode.INVALID_CHANNEL, message);
    this.name = 'WuKongInvalidChannelError';
  }
}

export class WuKongMessageTooLargeError extends WuKongError {
  constructor(message: string = 'Message exceeds configured size limit') {
    super(WuKongErrorCode.MESSAGE_TOO_LARGE, message);
    this.name = 'WuKongMessageTooLargeError';
  }
}

export class WuKongBackpressureError extends WuKongError {
  constructor(message: string = 'Too many outstanding requests in flight') {
    super(WuKongErrorCode.BACKPRESSURE, message);
    this.name = 'WuKongBackpressureError';
  }
}
