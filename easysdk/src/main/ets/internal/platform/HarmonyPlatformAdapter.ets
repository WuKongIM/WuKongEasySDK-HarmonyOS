import { webSocket } from '@kit.NetworkKit';
import { util } from '@kit.ArkTS';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { BusinessError } from '@kit.BasicServicesKit';
import {
  ICodecAdapter,
  ILogSink,
  ITimerAdapter,
  IWebSocketFactory,
  IWebSocketTransport,
  PlatformRuntime,
  TransportCloseEvent
} from './PlatformAdapter';

const HILOG_DOMAIN: number = 0x574B;

class HarmonyCodecAdapter implements ICodecAdapter {
  private readonly base64Helper: util.Base64Helper = new util.Base64Helper();
  private readonly textEncoder: util.TextEncoder = util.TextEncoder.create('utf-8');

  public utf8Encode(text: string): Uint8Array {
    return this.textEncoder.encodeInto(text);
  }

  public utf8Decode(bytes: Uint8Array): string {
    const decoderOptions: util.TextDecoderOptions = { ignoreBOM: true };
    const decoder: util.TextDecoder = util.TextDecoder.create('utf-8', decoderOptions);
    const decodeOptions: util.DecodeToStringOptions = { stream: false };
    return decoder.decodeToString(bytes, decodeOptions);
  }

  public base64Encode(bytes: Uint8Array): string {
    return this.base64Helper.encodeToStringSync(bytes);
  }

  public base64Decode(base64: string): Uint8Array {
    return this.base64Helper.decodeSync(base64);
  }

  public randomUUID(): string {
    const generated = util.generateRandomUUID(true);
    if (typeof generated === 'string' && generated.length > 0) {
      return generated;
    }
    return `wk-${Date.now()}-${Math.floor(Math.random() * 1000000000)}`;
  }
}

class HarmonyWebSocketTransport implements IWebSocketTransport {
  private ws: webSocket.WebSocket | null = null;
  private readonly codec: ICodecAdapter;
  private openCallback: (() => void) | null = null;
  private messageCallback: ((data: string) => void) | null = null;
  private errorCallback: ((message: string) => void) | null = null;
  private closeCallback: ((event: TransportCloseEvent) => void) | null = null;
  private destroyed: boolean = false;

  constructor(codec: ICodecAdapter) {
    this.codec = codec;
  }

  public onOpen(callback: () => void): void {
    this.openCallback = callback;
  }

  public onMessage(callback: (data: string) => void): void {
    this.messageCallback = callback;
  }

  public onError(callback: (message: string) => void): void {
    this.errorCallback = callback;
  }

  public onClose(callback: (event: TransportCloseEvent) => void): void {
    this.closeCallback = callback;
  }

  public connect(url: string): void {
    if (this.destroyed) {
      return;
    }
    const socket: webSocket.WebSocket = webSocket.createWebSocket();
    this.ws = socket;

    // Register all lifecycle listeners before calling connect() per HarmonyOS NetworkKit contract.
    socket.on('open', (err: BusinessError, _value: Object) => {
      if (this.destroyed) {
        return;
      }
      if (err) {
        this.notifyError(`WebSocket open failed (code=${err.code})`);
        return;
      }
      if (this.openCallback !== null) {
        this.openCallback();
      }
    });

    socket.on('message', (err: BusinessError, value: string | ArrayBuffer) => {
      if (this.destroyed) {
        return;
      }
      if (err) {
        this.notifyError(`WebSocket message error (code=${err.code})`);
        return;
      }
      if (this.messageCallback === null) {
        return;
      }
      if (typeof value === 'string') {
        this.messageCallback(value);
      } else {
        const text = this.codec.utf8Decode(new Uint8Array(value));
        this.messageCallback(text);
      }
    });

    socket.on('error', (err: BusinessError) => {
      if (this.destroyed) {
        return;
      }
      this.notifyError(`WebSocket transport error (code=${err.code})`);
    });

    socket.on('close', (err: BusinessError, value: webSocket.CloseResult) => {
      if (this.destroyed) {
        return;
      }
      if (err) {
        const fallbackEvent: TransportCloseEvent = { code: 1006, reason: 'WebSocket close error' };
        if (this.closeCallback !== null) {
          this.closeCallback(fallbackEvent);
        }
        return;
      }
      const closeEvent: TransportCloseEvent = {
        code: value !== undefined && value !== null ? value.code : 1000,
        reason: value !== undefined && value !== null && value.reason !== undefined ? value.reason : ''
      };
      if (this.closeCallback !== null) {
        this.closeCallback(closeEvent);
      }
    });

    socket.connect(url, (err: BusinessError, success: boolean) => {
      if (this.destroyed) {
        return;
      }
      if (err || !success) {
        const code = err ? err.code : -1;
        this.notifyError(`WebSocket connect invocation failed (code=${code})`);
      }
    });
  }

  public send(data: string): void {
    if (this.destroyed || this.ws === null) {
      throw new Error('WebSocket is not open');
    }
    this.ws.send(data, (err: BusinessError, success: boolean) => {
      if (this.destroyed) {
        return;
      }
      if (err || !success) {
        const code = err ? err.code : -1;
        this.notifyError(`WebSocket send failed (code=${code})`);
      }
    });
  }

  public close(code: number, reason: string): void {
    if (this.ws === null) {
      return;
    }
    const closeOptions: webSocket.WebSocketCloseOptions = {
      code: code,
      reason: reason.length > 123 ? reason.substring(0, 123) : reason
    };
    const socket = this.ws;
    socket.close(closeOptions, (_err: BusinessError, _success: boolean) => {
      // Close status is reported through the close lifecycle callback when active.
    });
  }

  public destroy(): void {
    this.destroyed = true;
    this.openCallback = null;
    this.messageCallback = null;
    this.errorCallback = null;
    this.closeCallback = null;
    if (this.ws !== null) {
      const socket = this.ws;
      this.ws = null;
      try {
        socket.off('open');
        socket.off('message');
        socket.off('error');
        socket.off('close');
      } catch (_err) {
        // Ignore listener cleanup errors on already-closed sockets.
      }
    }
  }

  private notifyError(message: string): void {
    if (this.errorCallback !== null) {
      this.errorCallback(message);
    }
  }
}

class HarmonyWebSocketFactory implements IWebSocketFactory {
  private readonly codec: ICodecAdapter;

  constructor(codec: ICodecAdapter) {
    this.codec = codec;
  }

  public create(): IWebSocketTransport {
    return new HarmonyWebSocketTransport(this.codec);
  }
}

class HarmonyTimerAdapter implements ITimerAdapter {
  public setTimeout(callback: () => void, delayMs: number): number {
    return setTimeout(callback, delayMs);
  }

  public clearTimeout(timerId: number): void {
    clearTimeout(timerId);
  }

  public setInterval(callback: () => void, intervalMs: number): number {
    return setInterval(callback, intervalMs);
  }

  public clearInterval(timerId: number): void {
    clearInterval(timerId);
  }

  public now(): number {
    return Date.now();
  }

  public random(): number {
    return Math.random();
  }
}

class HarmonyLogSink implements ILogSink {
  public debug(tag: string, message: string): void {
    hilog.debug(HILOG_DOMAIN, tag, '%{public}s', message);
  }

  public warn(tag: string, message: string): void {
    hilog.warn(HILOG_DOMAIN, tag, '%{public}s', message);
  }

  public error(tag: string, message: string): void {
    hilog.error(HILOG_DOMAIN, tag, '%{public}s', message);
  }
}

/**
 * Creates the production HarmonyOS NEXT API 12+ platform runtime.
 */
export function createHarmonyPlatformRuntime(): PlatformRuntime {
  const codec: ICodecAdapter = new HarmonyCodecAdapter();
  const runtime: PlatformRuntime = {
    webSocketFactory: new HarmonyWebSocketFactory(codec),
    codec: codec,
    timer: new HarmonyTimerAdapter(),
    logSink: new HarmonyLogSink()
  };
  return runtime;
}
