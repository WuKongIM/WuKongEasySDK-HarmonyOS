import type {
  ILogSink,
  ITimerAdapter,
  IWebSocketFactory,
  IWebSocketTransport,
  PlatformRuntime,
  TransportCloseEvent
} from '../../easysdk/src/main/ets/internal/platform/PlatformAdapter.ets';
import { NodeCodecAdapter } from './node-platform-adapter';

export class MockWebSocketTransport implements IWebSocketTransport {
  public connectedUrl: string | null = null;
  public sentFrames: Array<string> = [];
  public closedWith: TransportCloseEvent | null = null;
  public destroyed = false;
  public failOnSend: Error | null = null;

  private openCb: (() => void) | null = null;
  private messageCb: ((data: string) => void) | null = null;
  private errorCb: ((message: string) => void) | null = null;
  private closeCb: ((event: TransportCloseEvent) => void) | null = null;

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
    this.connectedUrl = url;
  }

  public send(data: string): void {
    if (this.failOnSend) {
      throw this.failOnSend;
    }
    this.sentFrames.push(data);
  }

  public close(code: number, reason: string): void {
    this.closedWith = { code, reason };
  }

  public destroy(): void {
    this.destroyed = true;
  }

  public simulateOpen(): void {
    this.openCb?.();
  }

  public simulateMessage(frame: string): void {
    this.messageCb?.(frame);
  }

  public simulateError(message: string): void {
    this.errorCb?.(message);
  }

  public simulateClose(code = 1006, reason = 'Simulated close'): void {
    this.closeCb?.({ code, reason });
  }

  public sentObjects(): Array<Record<string, Object>> {
    return this.sentFrames.map((f) => JSON.parse(f) as Record<string, Object>);
  }

  public findLastSent(method: string): Record<string, Object> | undefined {
    const list = this.sentObjects().filter((o) => o['method'] === method);
    return list.length > 0 ? list[list.length - 1] : undefined;
  }

  public simulateAuthSuccess(nodeId = 1): void {
    const req = this.findLastSent('connect');
    if (!req) {
      throw new Error('No connect request sent');
    }
    this.simulateMessage(
      JSON.stringify({
        jsonrpc: '2.0',
        id: req['id'],
        result: {
          serverKey: 'pub-key-secret',
          salt: 'salt-secret',
          timeDiff: 0,
          reasonCode: 1,
          serverVersion: 6,
          nodeId
        }
      })
    );
  }
}

export class MockPlatformHarness {
  public readonly transports: Array<MockWebSocketTransport> = [];
  public readonly logs: Array<{ level: string; tag: string; message: string }> = [];
  public readonly codec = new NodeCodecAdapter();
  public readonly runtime: PlatformRuntime;

  constructor(fixedRandom = 0) {
    const transports = this.transports;
    const logs = this.logs;

    const factory: IWebSocketFactory = {
      create(): IWebSocketTransport {
        const t = new MockWebSocketTransport();
        transports.push(t);
        return t;
      }
    };

    let nextTimerId = 1;
    const timeouts = new Map<number, ReturnType<typeof setTimeout>>();
    const intervals = new Map<number, ReturnType<typeof setInterval>>();

    const timer: ITimerAdapter = {
      setTimeout(cb: () => void, delayMs: number): number {
        const id = nextTimerId++;
        const handle = setTimeout(() => {
          timeouts.delete(id);
          cb();
        }, delayMs);
        timeouts.set(id, handle);
        return id;
      },
      clearTimeout(id: number): void {
        const h = timeouts.get(id);
        if (h !== undefined) {
          clearTimeout(h);
          timeouts.delete(id);
        }
      },
      setInterval(cb: () => void, intervalMs: number): number {
        const id = nextTimerId++;
        const handle = setInterval(cb, intervalMs);
        intervals.set(id, handle);
        return id;
      },
      clearInterval(id: number): void {
        const h = intervals.get(id);
        if (h !== undefined) {
          clearInterval(h);
          intervals.delete(id);
        }
      },
      now(): number {
        return Date.now();
      },
      random(): number {
        return fixedRandom;
      }
    };

    const logSink: ILogSink = {
      debug(tag: string, message: string): void {
        logs.push({ level: 'debug', tag, message });
      },
      warn(tag: string, message: string): void {
        logs.push({ level: 'warn', tag, message });
      },
      error(tag: string, message: string): void {
        logs.push({ level: 'error', tag, message });
      }
    };

    this.runtime = {
      webSocketFactory: factory,
      codec: this.codec,
      timer,
      logSink
    };
  }

  public latestTransport(): MockWebSocketTransport {
    const t = this.transports[this.transports.length - 1];
    if (!t) {
      throw new Error('No transport created yet');
    }
    return t;
  }
}
