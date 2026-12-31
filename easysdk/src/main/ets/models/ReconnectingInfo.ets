/**
 * Information accompanying a `WuKongEvent.RECONNECTING` lifecycle event.
 */
export class ReconnectingInfo {
  /** 1-based attempt number */
  public readonly attempt: number;
  /** Scheduled backoff delay in milliseconds */
  public readonly delay: number;

  constructor(attempt: number, delay: number) {
    this.attempt = attempt;
    this.delay = delay;
  }

  public toString(): string {
    return `ReconnectingInfo(attempt=${this.attempt}, delay=${this.delay})`;
  }
}
