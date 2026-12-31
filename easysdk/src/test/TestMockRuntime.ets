import {
  ICodecAdapter,
  ILogSink,
  ITimerAdapter,
  IWebSocketFactory,
  IWebSocketTransport,
  PlatformRuntime,
  TransportCloseEvent
} from '../main/ets/internal/platform/PlatformAdapter';

const BASE64_ALPHABET: string = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';

/**
 * Pure-ArkTS codec for host Previewer local unit tests where native `@kit.ArkTS`
 * `util.*` modules are stubbed out by the DevEco Previewer runtime.
 */
export class HypiumCodecAdapter implements ICodecAdapter {
  private seq: number = 0;

  public utf8Encode(text: string): Uint8Array {
    const out: Array<number> = [];
    for (let i = 0; i < text.length; i++) {
      let cp = text.charCodeAt(i);
      if (cp >= 0xD800 && cp <= 0xDBFF && i + 1 < text.length) {
        const low = text.charCodeAt(i + 1);
        if (low >= 0xDC00 && low <= 0xDFFF) {
          cp = 0x10000 + ((cp - 0xD800) << 10) + (low - 0xDC00);
          i++;
        }
      }
      if (cp <= 0x7F) {
        out.push(cp);
      } else if (cp <= 0x7FF) {
        out.push(0xC0 | (cp >> 6), 0x80 | (cp & 0x3F));
      } else if (cp <= 0xFFFF) {
        out.push(0xE0 | (cp >> 12), 0x80 | ((cp >> 6) & 0x3F), 0x80 | (cp & 0x3F));
      } else {
        out.push(
          0xF0 | (cp >> 18),
          0x80 | ((cp >> 12) & 0x3F),
          0x80 | ((cp >> 6) & 0x3F),
          0x80 | (cp & 0x3F)
        );
      }
    }
    return new Uint8Array(out);
  }

  public utf8Decode(bytes: Uint8Array): string {
    let result = '';
    let i = 0;
    while (i < bytes.length) {
      const b0 = bytes[i++];
      if (b0 <= 0x7F) {
        result += String.fromCharCode(b0);
      } else if ((b0 & 0xE0) === 0xC0 && i < bytes.length) {
        const b1 = bytes[i++];
        result += String.fromCharCode(((b0 & 0x1F) << 6) | (b1 & 0x3F));
      } else if ((b0 & 0xF0) === 0xE0 && i + 1 < bytes.length) {
        const b1 = bytes[i++];
        const b2 = bytes[i++];
        result += String.fromCharCode(((b0 & 0x0F) << 12) | ((b1 & 0x3F) << 6) | (b2 & 0x3F));
      } else if ((b0 & 0xF8) === 0xF0 && i + 2 < bytes.length) {
        const b1 = bytes[i++];
        const b2 = bytes[i++];
        const b3 = bytes[i++];
        const cp = ((b0 & 0x07) << 18) | ((b1 & 0x3F) << 12) | ((b2 & 0x3F) << 6) | (b3 & 0x3F);
        const offset = cp - 0x10000;
        result += String.fromCharCode(0xD800 + (offset >> 10), 0xDC00 + (offset & 0x3FF));
      } else {
        result += '\uFFFD';
      }
    }
    return result;
  }

  public base64Encode(bytes: Uint8Array): string {
    let out = '';
    for (let i = 0; i < bytes.length; i += 3) {
      const b0 = bytes[i];
      const hasB1 = i + 1 < bytes.length;
      const hasB2 = i + 2 < bytes.length;
      const b1 = hasB1 ? bytes[i + 1] : 0;
      const b2 = hasB2 ? bytes[i + 2] : 0;
      const triplet = (b0 << 16) | (b1 << 8) | b2;
      out += BASE64_ALPHABET.charAt((triplet >> 18) & 0x3F);
      out += BASE64_ALPHABET.charAt((triplet >> 12) & 0x3F);
      out += hasB1 ? BASE64_ALPHABET.charAt((triplet >> 6) & 0x3F) : '=';
      out += hasB2 ? BASE64_ALPHABET.charAt(triplet & 0x3F) : '=';
    }
    return out;
  }

  public base64Decode(base64: string): Uint8Array {
    const clean = base64.replace(/\s+/g, '');
    const out: Array<number> = [];
    for (let i = 0; i < clean.length; i += 4) {
      const c0 = BASE64_ALPHABET.indexOf(clean.charAt(i));
      const c1 = BASE64_ALPHABET.indexOf(clean.charAt(i + 1));
      const ch2 = clean.charAt(i + 2);
      const ch3 = clean.charAt(i + 3);
      const c2 = ch2 === '=' ? 0 : BASE64_ALPHABET.indexOf(ch2);
      const c3 = ch3 === '=' ? 0 : BASE64_ALPHABET.indexOf(ch3);
      const triplet = (c0 << 18) | (c1 << 12) | (c2 << 6) | c3;
      out.push((triplet >> 16) & 0xFF);
      if (ch2 !== '' && ch2 !== '=') {
        out.push((triplet >> 8) & 0xFF);
      }
      if (ch3 !== '' && ch3 !== '=') {
        out.push(triplet & 0xFF);
      }
    }
    return new Uint8Array(out);
  }

  public randomUUID(): string {
    this.seq += 1;
    return `hypium-uuid-${this.seq}`;
  }
}

export class HypiumMockTransport implements IWebSocketTransport {
  public sentFrames: Array<string> = [];
  public closedCode: number = -1;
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

  public connect(_url: string): void {
  }

  public send(data: string): void {
    this.sentFrames.push(data);
  }

  public close(code: number, _reason: string): void {
    this.closedCode = code;
  }

  public destroy(): void {
  }

  public emitOpen(): void {
    if (this.openCb !== null) {
      this.openCb();
    }
  }

  public emitMessage(frame: string): void {
    if (this.messageCb !== null) {
      this.messageCb(frame);
    }
  }

  public emitError(msg: string): void {
    if (this.errorCb !== null) {
      this.errorCb(msg);
    }
  }

  public emitClose(code: number, reason: string): void {
    if (this.closeCb !== null) {
      const ev: TransportCloseEvent = { code: code, reason: reason };
      this.closeCb(ev);
    }
  }

  public findLastRequest(method: string): Record<string, Object> | null {
    for (let i = this.sentFrames.length - 1; i >= 0; i--) {
      const parsed = JSON.parse(this.sentFrames[i]) as Record<string, Object>;
      if (parsed['method'] === method) {
        return parsed;
      }
    }
    return null;
  }

  public authSuccess(): void {
    const req = this.findLastRequest('connect');
    if (req === null) {
      return;
    }
    const resp: Record<string, Object> = {};
    resp['jsonrpc'] = '2.0';
    resp['id'] = req['id'];
    const result: Record<string, Object> = {};
    result['reasonCode'] = 1;
    result['nodeId'] = 1;
    resp['result'] = result;
    this.emitMessage(JSON.stringify(resp));
  }
}

class HypiumMockFactory implements IWebSocketFactory {
  public readonly transports: Array<HypiumMockTransport> = [];

  public create(): IWebSocketTransport {
    const t = new HypiumMockTransport();
    this.transports.push(t);
    return t;
  }
}

interface ScheduledTimer {
  id: number;
  callback: () => void;
  fireAt: number;
  intervalMs: number;
  cancelled: boolean;
}

export class HypiumMockTimer implements ITimerAdapter {
  private nextId: number = 1;
  private nowMs: number = 1700000000000;
  private readonly timers: Array<ScheduledTimer> = [];

  public setTimeout(callback: () => void, delayMs: number): number {
    const id = this.nextId++;
    const entry: ScheduledTimer = {
      id: id,
      callback: callback,
      fireAt: this.nowMs + Math.max(0, delayMs),
      intervalMs: 0,
      cancelled: false
    };
    this.timers.push(entry);
    return id;
  }

  public clearTimeout(timerId: number): void {
    this.cancelTimer(timerId);
  }

  public setInterval(callback: () => void, intervalMs: number): number {
    const id = this.nextId++;
    const step = Math.max(1, intervalMs);
    const entry: ScheduledTimer = {
      id: id,
      callback: callback,
      fireAt: this.nowMs + step,
      intervalMs: step,
      cancelled: false
    };
    this.timers.push(entry);
    return id;
  }

  public clearInterval(timerId: number): void {
    this.cancelTimer(timerId);
  }

  public now(): number {
    return this.nowMs;
  }

  public random(): number {
    return 0;
  }

  /** Deterministically advances virtual time and fires due timers in chronological order. */
  public async advanceBy(deltaMs: number): Promise<void> {
    const target = this.nowMs + Math.max(0, deltaMs);
    while (true) {
      let earliestIndex = -1;
      for (let i = 0; i < this.timers.length; i++) {
        const t = this.timers[i];
        if (t.cancelled || t.fireAt > target) {
          continue;
        }
        if (earliestIndex === -1 || t.fireAt < this.timers[earliestIndex].fireAt) {
          earliestIndex = i;
        }
      }
      if (earliestIndex === -1) {
        break;
      }
      const due = this.timers[earliestIndex];
      this.nowMs = due.fireAt;
      if (due.intervalMs > 0) {
        due.fireAt += due.intervalMs;
      } else {
        this.timers.splice(earliestIndex, 1);
      }
      due.callback();
      await Promise.resolve();
      await Promise.resolve();
    }
    this.nowMs = target;
  }

  private cancelTimer(timerId: number): void {
    for (let i = 0; i < this.timers.length; i++) {
      if (this.timers[i].id === timerId) {
        this.timers[i].cancelled = true;
        this.timers.splice(i, 1);
        return;
      }
    }
  }
}

class HypiumCaptureLogSink implements ILogSink {
  public readonly entries: Array<string> = [];

  public debug(tag: string, message: string): void {
    this.entries.push(`D:${tag}:${message}`);
  }

  public warn(tag: string, message: string): void {
    this.entries.push(`W:${tag}:${message}`);
  }

  public error(tag: string, message: string): void {
    this.entries.push(`E:${tag}:${message}`);
  }
}

export class HypiumTestHarness {
  private readonly factory: HypiumMockFactory = new HypiumMockFactory();
  public readonly timer: HypiumMockTimer = new HypiumMockTimer();
  public readonly logSink: HypiumCaptureLogSink = new HypiumCaptureLogSink();
  public readonly runtime: PlatformRuntime;

  constructor() {
    this.runtime = {
      webSocketFactory: this.factory,
      codec: new HypiumCodecAdapter(),
      timer: this.timer,
      logSink: this.logSink
    };
  }

  public latestTransport(): HypiumMockTransport {
    return this.factory.transports[this.factory.transports.length - 1];
  }

  public transportCount(): number {
    return this.factory.transports.length;
  }
}
