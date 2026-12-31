/**
 * Optional constructor fields for MessageSetting.
 */
export interface MessageSettingOptions {
  receipt?: boolean;
  signal?: boolean;
  stream?: boolean;
  topic?: boolean;
}

/**
 * Protocol message setting flags.
 * Set `stream: true` when creating a durable base message for incremental AI streaming replies.
 */
export class MessageSetting {
  public readonly receipt: boolean;
  public readonly signal: boolean;
  public readonly stream: boolean;
  public readonly topic: boolean;

  constructor(options?: MessageSettingOptions) {
    this.receipt = options?.receipt === true;
    this.signal = options?.signal === true;
    this.stream = options?.stream === true;
    this.topic = options?.topic === true;
  }

  public toRecord(): Record<string, Object> {
    const result: Record<string, Object> = {};
    if (this.receipt) {
      result['receipt'] = true;
    }
    if (this.signal) {
      result['signal'] = true;
    }
    if (this.stream) {
      result['stream'] = true;
    }
    if (this.topic) {
      result['topic'] = true;
    }
    return result;
  }

  public toString(): string {
    return `MessageSetting(receipt=${this.receipt}, signal=${this.signal}, stream=${this.stream}, topic=${this.topic})`;
  }
}
