import { Header } from './Header';

export interface ConnectResultInit {
  serverKey: string;
  salt: string;
  timeDiff: number;
  reasonCode: number;
  serverVersion: number;
  nodeId: number;
  header?: Header;
}

/**
 * Server response payload for a successful JSON-RPC `connect` handshake.
 */
export class ConnectResult {
  public readonly serverKey: string;
  public readonly salt: string;
  public readonly timeDiff: number;
  public readonly reasonCode: number;
  public readonly serverVersion: number;
  public readonly nodeId: number;
  public readonly header?: Header;

  constructor(init: ConnectResultInit) {
    this.serverKey = init.serverKey;
    this.salt = init.salt;
    this.timeDiff = init.timeDiff;
    this.reasonCode = init.reasonCode;
    this.serverVersion = init.serverVersion;
    this.nodeId = init.nodeId;
    this.header = init.header;
  }

  public toString(): string {
    return `ConnectResult(reasonCode=${this.reasonCode}, serverVersion=${this.serverVersion}, nodeId=${this.nodeId}, timeDiff=${this.timeDiff}, serverKey=[redacted], salt=[redacted])`;
  }
}
