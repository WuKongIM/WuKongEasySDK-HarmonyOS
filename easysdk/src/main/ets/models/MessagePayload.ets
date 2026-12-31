/**
 * Accepted payload types for `WuKongEasySDK.send()`.
 * - `MessagePayload`: typed helper with `type`, `content`, and optional `extra`
 * - `Record<string, Object>`: arbitrary ArkTS JSON object
 * - `string`: pre-serialized JSON object/array string
 */
export type WKPayloadInput = MessagePayload | Record<string, Object> | string;

/**
 * Convenience payload model matching common WuKongIM JSON payloads
 * such as `{ "type": 1, "content": "Hello" }`.
 */
export class MessagePayload {
  public readonly type: number;
  public readonly content: string;
  public readonly extra?: Record<string, Object>;

  constructor(type: number, content: string, extra?: Record<string, Object>) {
    this.type = type;
    this.content = content;
    this.extra = extra;
  }

  /**
   * Creates a standard text payload (`type: 1`).
   */
  public static text(content: string, extra?: Record<string, Object>): MessagePayload {
    return new MessagePayload(1, content, extra);
  }

  public toRecord(): Record<string, Object> {
    const record: Record<string, Object> = {};
    if (this.extra !== undefined) {
      const keys = Object.keys(this.extra);
      for (let i = 0; i < keys.length; i++) {
        const key = keys[i];
        record[key] = this.extra[key];
      }
    }
    record['type'] = this.type;
    record['content'] = this.content;
    return record;
  }

  public toJsonString(): string {
    return JSON.stringify(this.toRecord());
  }

  public toString(): string {
    return `MessagePayload(type=${this.type}, content=[redacted])`;
  }
}
