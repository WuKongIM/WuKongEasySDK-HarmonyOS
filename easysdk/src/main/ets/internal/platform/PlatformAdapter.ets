/**
 * Transport close details normalized across platform WebSocket implementations.
 */
export interface TransportCloseEvent {
  code: number;
  reason: string;
}

/**
 * Abstract WebSocket transport implemented by HarmonyOS `@kit.NetworkKit` in production
 * and by Node/Mock transports in automated test suites.
 */
export interface IWebSocketTransport {
  onOpen(callback: () => void): void;
  onMessage(callback: (data: string) => void): void;
  onError(callback: (message: string) => void): void;
  onClose(callback: (event: TransportCloseEvent) => void): void;
  connect(url: string): void;
  send(data: string): void;
  close(code: number, reason: string): void;
  destroy(): void;
}

export interface IWebSocketFactory {
  create(): IWebSocketTransport;
}

/**
 * UTF-8, Base64, and UUID primitives abstracted from `@kit.ArkTS`.
 */
export interface ICodecAdapter {
  utf8Encode(text: string): Uint8Array;
  utf8Decode(bytes: Uint8Array): string;
  base64Encode(bytes: Uint8Array): string;
  base64Decode(base64: string): Uint8Array;
  randomUUID(): string;
}

/**
 * Timer and clock primitives abstracted so tests can drive heartbeats and reconnects deterministically.
 */
export interface ITimerAdapter {
  setTimeout(callback: () => void, delayMs: number): number;
  clearTimeout(timerId: number): void;
  setInterval(callback: () => void, intervalMs: number): number;
  clearInterval(timerId: number): void;
  now(): number;
  random(): number;
}

/**
 * Operational log sink. Receives only pre-sanitized metadata when debugLogging is enabled.
 */
export interface ILogSink {
  debug(tag: string, message: string): void;
  warn(tag: string, message: string): void;
  error(tag: string, message: string): void;
}

/**
 * Complete platform runtime bundle injected into WuKongClient.
 */
export interface PlatformRuntime {
  webSocketFactory: IWebSocketFactory;
  codec: ICodecAdapter;
  timer: ITimerAdapter;
  logSink: ILogSink;
}
