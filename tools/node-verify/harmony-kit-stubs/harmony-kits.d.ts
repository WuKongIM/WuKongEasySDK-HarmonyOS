declare module '@kit.BasicServicesKit' {
  export interface BusinessError<T = void> extends Error {
    code: number;
    data?: T;
  }
}

declare module '@kit.NetworkKit' {
  import { BusinessError } from '@kit.BasicServicesKit';

  export namespace webSocket {
    export interface CloseResult {
      code: number;
      reason: string;
    }

    export interface WebSocketCloseOptions {
      code?: number;
      reason?: string;
    }

    export interface WebSocket {
      connect(url: string, callback: (err: BusinessError, value: boolean) => void): void;
      send(data: string | ArrayBuffer, callback: (err: BusinessError, value: boolean) => void): void;
      close(options: WebSocketCloseOptions, callback: (err: BusinessError, value: boolean) => void): void;
      on(type: 'open', callback: (err: BusinessError, value: Object) => void): void;
      on(type: 'message', callback: (err: BusinessError, value: string | ArrayBuffer) => void): void;
      on(type: 'error', callback: (err: BusinessError) => void): void;
      on(type: 'close', callback: (err: BusinessError, value: CloseResult) => void): void;
      off(type: 'open' | 'message' | 'error' | 'close'): void;
    }

    export function createWebSocket(): WebSocket;
  }
}

declare module '@kit.ArkTS' {
  export namespace util {
    export interface TextDecoderOptions {
      fatal?: boolean;
      ignoreBOM?: boolean;
    }

    export interface DecodeToStringOptions {
      stream?: boolean;
    }

    export class Base64Helper {
      encodeToStringSync(src: Uint8Array): string;
      decodeSync(src: string): Uint8Array;
    }

    export class TextEncoder {
      static create(encoding?: string): TextEncoder;
      encodeInto(input?: string): Uint8Array;
    }

    export class TextDecoder {
      static create(encoding?: string, options?: TextDecoderOptions): TextDecoder;
      decodeToString(input: Uint8Array, options?: DecodeToStringOptions): string;
    }

    export function generateRandomUUID(entropyCache?: boolean): string;
  }
}

declare module '@kit.PerformanceAnalysisKit' {
  export namespace hilog {
    export function debug(domain: number, tag: string, format: string, ...args: Array<string | number | boolean>): void;
    export function info(domain: number, tag: string, format: string, ...args: Array<string | number | boolean>): void;
    export function warn(domain: number, tag: string, format: string, ...args: Array<string | number | boolean>): void;
    export function error(domain: number, tag: string, format: string, ...args: Array<string | number | boolean>): void;
  }
}
