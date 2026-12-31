import { randomUUID } from 'node:crypto';
import WebSocket from 'ws';
import type {
  ICodecAdapter,
  ILogSink,
  ITimerAdapter,
  IWebSocketFactory,
  IWebSocketTransport,
  PlatformRuntime,
  TransportCloseEvent
} from '../../easysdk/src/main/ets/internal/platform/PlatformAdapter.ets';

export class NodeCodecAdapter implements ICodecAdapter {
  private readonly encoder = new TextEncoder();
  private readonly decoder = new TextDecoder('utf-8', { fatal: true });

  public utf8Encode(text: string): Uint8Array {
    return this.encoder.encode(text);
  }

  public utf8Decode(bytes: Uint8Array): string {
    return this.decoder.decode(bytes);
  }

  public base64Encode(bytes: Uint8Array): string {
    return Buffer.from(bytes).toString('base64');
  }

  public base64Decode(base64: string): Uint8Array {
    return new Uint8Array(Buffer.from(base64, 'base64'));
  }

  public randomUUID(): string {
    return randomUUID();
  }
}

class NodeWebSocketTransport implements IWebSocketTransport {
  private ws: WebSocket | null = null;
  private openCb: (() => void) | null = null;
  private messageCb: ((data: string) => void) | null = null;
  private errorCb: ((message: string) => void) | null = null;
  private closeCb: ((event: TransportCloseEvent) => void) | null = null;
  private destroyed = false;

  public onOpen(callback: () => void): void {
    this.openCb = callback;
  }

  public onMessage(callback: (data: string) => void): void {
    this.messageCb = callback;
  }

  public onError(callback: (message: string) => void): void {
    this.errorCb = callback;
  }

  public onClose(callback: (event: TransportCloseEvent) => void): void {
    this.closeCb = callback;
  }

  public connect(url: string): void {
    if (this.destroyed) {
      return;
    }
    const socket = new WebSocket(url);
    this.ws = socket;

    socket.on('open', () => {
      if (!this.destroyed && this.openCb) {
        this.openCb();
      }
    });
    socket.on('message', (data: WebSocket.RawData) => {
      if (!this.destroyed && this.messageCb) {
        this.messageCb(typeof data === 'string' ? data : data.toString('utf8'));
      }
    });
    socket.on('error', (err: Error) => {
      if (!this.destroyed && this.errorCb) {
        this.errorCb(err.message);
      }
    });
    socket.on('close', (code: number, reasonBuf: Buffer) => {
      if (!this.destroyed && this.closeCb) {
        this.closeCb({ code, reason: reasonBuf.toString('utf8') });
      }
    });
  }

  public send(data: string): void {
    if (this.destroyed || !this.ws || this.ws.readyState !== WebSocket.OPEN) {
      throw new Error('WebSocket is not open');
    }
    this.ws.send(data);
  }

  public close(code: number, reason: string): void {
    if (!this.ws) {
      return;
    }
    if (this.ws.readyState === WebSocket.CONNECTING || this.ws.readyState === WebSocket.OPEN) {
      try {
        this.ws.close(code, reason.substring(0, 123));
      } catch {
        this.ws.terminate();
      }
    }
  }

  public destroy(): void {
    this.destroyed = true;
    this.openCb = null;
    this.messageCb = null;
    this.errorCb = null;
    this.closeCb = null;
    if (this.ws) {
      const s = this.ws;
      this.ws = null;
      s.removeAllListeners();
      s.on('error', () => {});
      if (s.readyState === WebSocket.CONNECTING || s.readyState === WebSocket.OPEN) {
        try {
          s.terminate();
        } catch {
          // ignore
        }
      }
    }
  }
}

class NodeWebSocketFactory implements IWebSocketFactory {
  public create(): IWebSocketTransport {
    return new NodeWebSocketTransport();
  }
}

class NodeTimerAdapter implements ITimerAdapter {
  private nextId = 1;
  private readonly timeouts = new Map<number, ReturnType<typeof setTimeout>>();
  private readonly intervals = new Map<number, ReturnType<typeof setInterval>>();

  public setTimeout(callback: () => void, delayMs: number): number {
    const id = this.nextId++;
    const handle = setTimeout(() => {
      this.timeouts.delete(id);
      callback();
    }, delayMs);
    this.timeouts.set(id, handle);
    return id;
  }

  public clearTimeout(timerId: number): void {
    const handle = this.timeouts.get(timerId);
    if (handle !== undefined) {
      clearTimeout(handle);
      this.timeouts.delete(timerId);
    }
  }

  public setInterval(callback: () => void, intervalMs: number): number {
    const id = this.nextId++;
    const handle = setInterval(callback, intervalMs);
    this.intervals.set(id, handle);
    return id;
  }

  public clearInterval(timerId: number): void {
    const handle = this.intervals.get(timerId);
    if (handle !== undefined) {
      clearInterval(handle);
      this.intervals.delete(timerId);
    }
  }

  public now(): number {
    return Date.now();
  }

  public random(): number {
    return Math.random();
  }
}

class NodeLogSink implements ILogSink {
  public debug(tag: string, message: string): void {
    console.debug(`[${tag}] ${message}`);
  }

  public warn(tag: string, message: string): void {
    console.warn(`[${tag}] ${message}`);
  }

  public error(tag: string, message: string): void {
    console.error(`[${tag}] ${message}`);
  }
}

export function createNodePlatformRuntime(logSink?: ILogSink): PlatformRuntime {
  return {
    webSocketFactory: new NodeWebSocketFactory(),
    codec: new NodeCodecAdapter(),
    timer: new NodeTimerAdapter(),
    logSink: logSink ?? new NodeLogSink()
  };
}
