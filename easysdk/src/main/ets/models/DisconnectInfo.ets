export interface DisconnectInfoInit {
  code: number;
  reason: string;
  isManual: boolean;
  reasonCode?: number;
}

/**
 * Information accompanying a `WuKongEvent.DISCONNECT` lifecycle event.
 */
export class DisconnectInfo {
  public readonly code: number;
  public readonly reason: string;
  public readonly isManual: boolean;
  /** Optional server-provided WuKongIM reasonCode (e.g., 12 for CONNECT_KICK) */
  public readonly reasonCode?: number;

  constructor(init: DisconnectInfoInit) {
    this.code = init.code;
    this.reason = init.reason;
    this.isManual = init.isManual;
    this.reasonCode = init.reasonCode;
  }

  public toString(): string {
    const rc = this.reasonCode !== undefined ? `, reasonCode=${this.reasonCode}` : '';
    return `DisconnectInfo(code=${this.code}, isManual=${this.isManual}${rc})`;
  }
}
