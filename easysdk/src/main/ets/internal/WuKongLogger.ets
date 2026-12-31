import { ILogSink } from './platform/PlatformAdapter';

const DEFAULT_TAG: string = 'WuKongEasySDK';

const KNOWN_PROTOCOL_METHODS: Set<string> = new Set<string>([
  'connect',
  'send',
  'recv',
  'recvack',
  'ping',
  'pong',
  'disconnect',
  'event',
  'sendack'
]);

/**
 * Sanitized diagnostic logger.
 * Disabled by default. Never logs credentials, UIDs, URLs, request IDs, payloads, or raw frames.
 */
export class WuKongLogger {
  private readonly enabled: boolean;
  private readonly sink: ILogSink;

  constructor(enabled: boolean, sink: ILogSink) {
    this.enabled = enabled;
    this.sink = sink;
  }

  public isEnabled(): boolean {
    return this.enabled;
  }

  public debug(message: string): void {
    if (this.enabled) {
      this.sink.debug(DEFAULT_TAG, message);
    }
  }

  public warn(message: string): void {
    if (this.enabled) {
      this.sink.warn(DEFAULT_TAG, message);
    }
  }

  public error(message: string): void {
    if (this.enabled) {
      this.sink.error(DEFAULT_TAG, message);
    }
  }

  public static diagnosticMethod(method: string): string {
    return KNOWN_PROTOCOL_METHODS.has(method) ? method : 'unknown';
  }
}
