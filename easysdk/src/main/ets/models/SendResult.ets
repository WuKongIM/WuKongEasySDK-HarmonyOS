import { Header } from './Header';

export interface SendResultInit {
  messageId: string;
  messageSeq: number;
  reasonCode: number;
  header?: Header;
}

/**
 * Server acceptance result for a `send` request.
 * Indicates server quorum acceptance only, not recipient delivery or business completion.
 */
export class SendResult {
  /** 63-bit server Snowflake ID preserved as decimal string to avoid IEEE-754 precision loss */
  public readonly messageId: string;
  public readonly messageSeq: number;
  public readonly reasonCode: number;
  public readonly header?: Header;

  constructor(init: SendResultInit) {
    this.messageId = init.messageId;
    this.messageSeq = init.messageSeq;
    this.reasonCode = init.reasonCode;
    this.header = init.header;
  }

  public toString(): string {
    return `SendResult(messageId=[redacted], messageSeq=${this.messageSeq}, reasonCode=${this.reasonCode})`;
  }
}
