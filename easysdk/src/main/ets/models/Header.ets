/**
 * Optional constructor fields for Header.
 */
export interface HeaderOptions {
  noPersist?: boolean;
  redDot?: boolean;
  syncOnce?: boolean;
  dup?: boolean;
  end?: boolean;
}

/**
 * Protocol frame header flags.
 * For outgoing SEND frames, redDot defaults to true unless explicitly set to false.
 */
export class Header {
  public readonly noPersist: boolean;
  public readonly redDot: boolean;
  public readonly syncOnce: boolean;
  public readonly dup: boolean;
  public readonly end: boolean;

  constructor(options?: HeaderOptions) {
    this.noPersist = options?.noPersist === true;
    this.redDot = options?.redDot === undefined ? true : options.redDot;
    this.syncOnce = options?.syncOnce === true;
    this.dup = options?.dup === true;
    this.end = options?.end === true;
  }

  public static empty(): Header {
    const opts: HeaderOptions = {
      noPersist: false,
      redDot: false,
      syncOnce: false,
      dup: false,
      end: false
    };
    return new Header(opts);
  }

  public toRecord(): Record<string, Object> {
    const result: Record<string, Object> = {};
    result['noPersist'] = this.noPersist;
    result['redDot'] = this.redDot;
    result['syncOnce'] = this.syncOnce;
    result['dup'] = this.dup;
    if (this.end) {
      result['end'] = true;
    }
    return result;
  }

  public toString(): string {
    return `Header(noPersist=${this.noPersist}, redDot=${this.redDot}, syncOnce=${this.syncOnce}, dup=${this.dup})`;
  }
}
