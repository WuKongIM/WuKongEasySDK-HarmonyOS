import { WuKongDeviceFlag } from './enums/WuKongDeviceFlag';
import { WuKongConfigurationError } from './errors/WuKongError';

export const DEFAULT_CONNECTION_TIMEOUT_MS: number = 10000;
export const DEFAULT_REQUEST_TIMEOUT_MS: number = 15000;
export const DEFAULT_PING_INTERVAL_MS: number = 25000;
export const DEFAULT_PONG_TIMEOUT_MS: number = 10000;
export const DEFAULT_MAX_RECONNECT_ATTEMPTS: number = 5;
export const DEFAULT_INITIAL_RECONNECT_DELAY_MS: number = 1000;
export const DEFAULT_MAX_RECONNECT_DELAY_MS: number = 30000;
export const DEFAULT_MAX_IN_FLIGHT: number = 256;
export const DEFAULT_MAX_MESSAGE_SIZE: number = 1024 * 1024;

/**
 * Plain configuration options for direct construction of `WuKongConfig`.
 */
export interface WuKongConfigOptions {
  /** WebSocket server URL (must start with `ws://` or `wss://`) */
  serverUrl: string;
  /** User ID supplied by your trusted backend */
  uid: string;
  /** Short-lived authentication token supplied by your trusted backend */
  token: string;
  /** Optional stable device identifier; auto-generated per config if omitted */
  deviceId?: string;
  /** Device category flag; defaults to `WuKongDeviceFlag.APP` (0) */
  deviceFlag?: WuKongDeviceFlag;
  /** Full WebSocket + CONNECT auth timeout in milliseconds (default: 10000) */
  connectionTimeoutMs?: number;
  /** JSON-RPC request timeout in milliseconds (default: 15000) */
  requestTimeoutMs?: number;
  /** Heartbeat ping interval in milliseconds (default: 25000) */
  pingIntervalMs?: number;
  /** Heartbeat pong deadline in milliseconds (default: 10000) */
  pongTimeoutMs?: number;
  /** Max automatic reconnect attempts after established connection drops; 0 disables reconnect (default: 5) */
  maxReconnectAttempts?: number;
  /** Initial exponential backoff delay in milliseconds (default: 1000) */
  initialReconnectDelayMs?: number;
  /** Maximum exponential backoff delay in milliseconds (default: 30000) */
  maxReconnectDelayMs?: number;
  /** Maximum concurrent in-flight JSON-RPC requests (default: 256) */
  maxInFlight?: number;
  /** Maximum outgoing/incoming JSON-RPC frame size in bytes (default: 1 MiB) */
  maxMessageSize?: number;
  /** Enable sanitized operational debug logs (default: false) */
  debugLogging?: boolean;
}

function generateFallbackDeviceId(): string {
  const ts = Date.now().toString(16);
  const randA = Math.floor(Math.random() * 0x100000000).toString(16).padStart(8, '0');
  const randB = Math.floor(Math.random() * 0x100000000).toString(16).padStart(8, '0');
  return `harmony_${ts}_${randA}${randB}`.substring(0, 32);
}

/**
 * Immutable SDK configuration.
 * Create via `new WuKongConfig(options)` or `WuKongConfig.builder()...build()`.
 */
export class WuKongConfig {
  public readonly serverUrl: string;
  public readonly uid: string;
  public readonly token: string;
  public readonly deviceId: string;
  public readonly deviceFlag: WuKongDeviceFlag;
  public readonly connectionTimeoutMs: number;
  public readonly requestTimeoutMs: number;
  public readonly pingIntervalMs: number;
  public readonly pongTimeoutMs: number;
  public readonly maxReconnectAttempts: number;
  public readonly initialReconnectDelayMs: number;
  public readonly maxReconnectDelayMs: number;
  public readonly maxInFlight: number;
  public readonly maxMessageSize: number;
  public readonly debugLogging: boolean;

  constructor(options: WuKongConfigOptions) {
    const serverUrl = options.serverUrl !== undefined ? options.serverUrl.trim() : '';
    const uid = options.uid !== undefined ? options.uid.trim() : '';
    const token = options.token !== undefined ? options.token.trim() : '';
    const deviceId =
      options.deviceId !== undefined && options.deviceId.trim().length > 0
        ? options.deviceId.trim()
        : generateFallbackDeviceId();
    const deviceFlag = options.deviceFlag !== undefined ? options.deviceFlag : WuKongDeviceFlag.APP;
    const connectionTimeoutMs =
      options.connectionTimeoutMs !== undefined ? options.connectionTimeoutMs : DEFAULT_CONNECTION_TIMEOUT_MS;
    const requestTimeoutMs =
      options.requestTimeoutMs !== undefined ? options.requestTimeoutMs : DEFAULT_REQUEST_TIMEOUT_MS;
    const pingIntervalMs =
      options.pingIntervalMs !== undefined ? options.pingIntervalMs : DEFAULT_PING_INTERVAL_MS;
    const pongTimeoutMs =
      options.pongTimeoutMs !== undefined ? options.pongTimeoutMs : DEFAULT_PONG_TIMEOUT_MS;
    const maxReconnectAttempts =
      options.maxReconnectAttempts !== undefined ? options.maxReconnectAttempts : DEFAULT_MAX_RECONNECT_ATTEMPTS;
    const initialReconnectDelayMs =
      options.initialReconnectDelayMs !== undefined
        ? options.initialReconnectDelayMs
        : DEFAULT_INITIAL_RECONNECT_DELAY_MS;
    const maxReconnectDelayMs =
      options.maxReconnectDelayMs !== undefined
        ? options.maxReconnectDelayMs
        : Math.max(DEFAULT_MAX_RECONNECT_DELAY_MS, initialReconnectDelayMs);
    const maxInFlight =
      options.maxInFlight !== undefined ? options.maxInFlight : DEFAULT_MAX_IN_FLIGHT;
    const maxMessageSize =
      options.maxMessageSize !== undefined ? options.maxMessageSize : DEFAULT_MAX_MESSAGE_SIZE;

    if (!serverUrl.startsWith('ws://') && !serverUrl.startsWith('wss://')) {
      throw new WuKongConfigurationError('Server URL must start with ws:// or wss://');
    }
    if (uid.length === 0) {
      throw new WuKongConfigurationError('User ID cannot be empty');
    }
    if (token.length === 0) {
      throw new WuKongConfigurationError('Token cannot be empty');
    }
    if (!Number.isFinite(connectionTimeoutMs) || connectionTimeoutMs <= 0) {
      throw new WuKongConfigurationError('Connection timeout must be positive');
    }
    if (!Number.isFinite(requestTimeoutMs) || requestTimeoutMs <= 0) {
      throw new WuKongConfigurationError('Request timeout must be positive');
    }
    if (!Number.isFinite(pingIntervalMs) || pingIntervalMs <= 0) {
      throw new WuKongConfigurationError('Ping interval must be positive');
    }
    if (!Number.isFinite(pongTimeoutMs) || pongTimeoutMs <= 0) {
      throw new WuKongConfigurationError('Pong timeout must be positive');
    }
    if (!Number.isInteger(maxReconnectAttempts) || maxReconnectAttempts < 0 || maxReconnectAttempts > 100) {
      throw new WuKongConfigurationError('Max reconnect attempts must be an integer between 0 and 100');
    }
    if (!Number.isFinite(initialReconnectDelayMs) || initialReconnectDelayMs <= 0) {
      throw new WuKongConfigurationError('Initial reconnect delay must be positive');
    }
    if (!Number.isFinite(maxReconnectDelayMs) || maxReconnectDelayMs < initialReconnectDelayMs) {
      throw new WuKongConfigurationError('Max reconnect delay must be >= initial reconnect delay');
    }
    if (!Number.isInteger(maxInFlight) || maxInFlight < 1 || maxInFlight > 65536) {
      throw new WuKongConfigurationError('maxInFlight must be between 1 and 65536');
    }
    if (!Number.isInteger(maxMessageSize) || maxMessageSize < 256 || maxMessageSize > 64 * 1024 * 1024) {
      throw new WuKongConfigurationError('maxMessageSize must be between 256 bytes and 64 MiB');
    }

    this.serverUrl = serverUrl;
    this.uid = uid;
    this.token = token;
    this.deviceId = deviceId;
    this.deviceFlag = deviceFlag;
    this.connectionTimeoutMs = connectionTimeoutMs;
    this.requestTimeoutMs = requestTimeoutMs;
    this.pingIntervalMs = pingIntervalMs;
    this.pongTimeoutMs = pongTimeoutMs;
    this.maxReconnectAttempts = maxReconnectAttempts;
    this.initialReconnectDelayMs = initialReconnectDelayMs;
    this.maxReconnectDelayMs = maxReconnectDelayMs;
    this.maxInFlight = maxInFlight;
    this.maxMessageSize = maxMessageSize;
    this.debugLogging = options.debugLogging === true;
  }

  /**
   * Returns a fluent builder matching Android / iOS EasySDK ergonomics.
   */
  public static builder(): WuKongConfigBuilder {
    return new WuKongConfigBuilder();
  }

  /**
   * Checks whether two configs represent the same connection identity and limits.
   */
  public equals(other: WuKongConfig): boolean {
    return (
      this.serverUrl === other.serverUrl &&
      this.uid === other.uid &&
      this.token === other.token &&
      this.deviceId === other.deviceId &&
      this.deviceFlag === other.deviceFlag &&
      this.connectionTimeoutMs === other.connectionTimeoutMs &&
      this.requestTimeoutMs === other.requestTimeoutMs &&
      this.pingIntervalMs === other.pingIntervalMs &&
      this.pongTimeoutMs === other.pongTimeoutMs &&
      this.maxReconnectAttempts === other.maxReconnectAttempts &&
      this.initialReconnectDelayMs === other.initialReconnectDelayMs &&
      this.maxReconnectDelayMs === other.maxReconnectDelayMs &&
      this.maxInFlight === other.maxInFlight &&
      this.maxMessageSize === other.maxMessageSize &&
      this.debugLogging === other.debugLogging
    );
  }

  public toString(): string {
    return `WuKongConfig(serverUrl=[redacted], uid=[redacted], token=[redacted], deviceId=[redacted], deviceFlag=${this.deviceFlag}, debugLogging=${this.debugLogging})`;
  }
}

/**
 * Fluent builder for `WuKongConfig`.
 */
export class WuKongConfigBuilder {
  private _serverUrl: string = '';
  private _uid: string = '';
  private _token: string = '';
  private _deviceId?: string;
  private _deviceFlag: WuKongDeviceFlag = WuKongDeviceFlag.APP;
  private _connectionTimeoutMs: number = DEFAULT_CONNECTION_TIMEOUT_MS;
  private _requestTimeoutMs: number = DEFAULT_REQUEST_TIMEOUT_MS;
  private _pingIntervalMs: number = DEFAULT_PING_INTERVAL_MS;
  private _pongTimeoutMs: number = DEFAULT_PONG_TIMEOUT_MS;
  private _maxReconnectAttempts: number = DEFAULT_MAX_RECONNECT_ATTEMPTS;
  private _initialReconnectDelayMs: number = DEFAULT_INITIAL_RECONNECT_DELAY_MS;
  private _maxReconnectDelayMs?: number;
  private _maxInFlight: number = DEFAULT_MAX_IN_FLIGHT;
  private _maxMessageSize: number = DEFAULT_MAX_MESSAGE_SIZE;
  private _debugLogging: boolean = false;

  public serverUrl(url: string): WuKongConfigBuilder {
    this._serverUrl = url;
    return this;
  }

  public uid(uid: string): WuKongConfigBuilder {
    this._uid = uid;
    return this;
  }

  public token(token: string): WuKongConfigBuilder {
    this._token = token;
    return this;
  }

  public deviceId(deviceId: string): WuKongConfigBuilder {
    this._deviceId = deviceId;
    return this;
  }

  public deviceFlag(flag: WuKongDeviceFlag): WuKongConfigBuilder {
    this._deviceFlag = flag;
    return this;
  }

  public connectionTimeout(timeoutMs: number): WuKongConfigBuilder {
    this._connectionTimeoutMs = timeoutMs;
    return this;
  }

  public requestTimeout(timeoutMs: number): WuKongConfigBuilder {
    this._requestTimeoutMs = timeoutMs;
    return this;
  }

  public pingInterval(intervalMs: number): WuKongConfigBuilder {
    this._pingIntervalMs = intervalMs;
    return this;
  }

  public pongTimeout(timeoutMs: number): WuKongConfigBuilder {
    this._pongTimeoutMs = timeoutMs;
    return this;
  }

  public maxReconnectAttempts(attempts: number): WuKongConfigBuilder {
    this._maxReconnectAttempts = attempts;
    return this;
  }

  public initialReconnectDelay(delayMs: number): WuKongConfigBuilder {
    this._initialReconnectDelayMs = delayMs;
    return this;
  }

  public maxReconnectDelay(delayMs: number): WuKongConfigBuilder {
    this._maxReconnectDelayMs = delayMs;
    return this;
  }

  public maxInFlight(limit: number): WuKongConfigBuilder {
    this._maxInFlight = limit;
    return this;
  }

  public maxMessageSize(bytes: number): WuKongConfigBuilder {
    this._maxMessageSize = bytes;
    return this;
  }

  public debugLogging(enabled: boolean): WuKongConfigBuilder {
    this._debugLogging = enabled;
    return this;
  }

  public build(): WuKongConfig {
    const opts: WuKongConfigOptions = {
      serverUrl: this._serverUrl,
      uid: this._uid,
      token: this._token,
      deviceId: this._deviceId,
      deviceFlag: this._deviceFlag,
      connectionTimeoutMs: this._connectionTimeoutMs,
      requestTimeoutMs: this._requestTimeoutMs,
      pingIntervalMs: this._pingIntervalMs,
      pongTimeoutMs: this._pongTimeoutMs,
      maxReconnectAttempts: this._maxReconnectAttempts,
      initialReconnectDelayMs: this._initialReconnectDelayMs,
      maxReconnectDelayMs: this._maxReconnectDelayMs,
      maxInFlight: this._maxInFlight,
      maxMessageSize: this._maxMessageSize,
      debugLogging: this._debugLogging
    };
    return new WuKongConfig(opts);
  }
}
