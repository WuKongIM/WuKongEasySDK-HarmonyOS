import { Header } from './Header';

export type EventDataValue = Record<string, Object> | Array<Object> | string | number | boolean | null;

export interface EventNotificationInit {
  id: string;
  type: string;
  timestamp: number;
  data: EventDataValue;
  header?: Header;
}

/**
 * Best-effort online event notification delivered by the server (`method: "event"`).
 * Events have no `recvack` and no offline queue; applications own projection and snapshot recovery.
 */
export class EventNotification {
  public readonly id: string;
  public readonly type: string;
  public readonly timestamp: number;
  /** Decoded JSON data (JSON-string envelopes are decoded once; non-JSON text stays string) */
  public readonly data: EventDataValue;
  public readonly header?: Header;

  constructor(init: EventNotificationInit) {
    this.id = init.id;
    this.type = init.type;
    this.timestamp = init.timestamp;
    this.data = init.data;
    this.header = init.header;
  }

  /**
   * Returns `data` as a JSON object record when applicable, or `null` otherwise.
   */
  public dataAsRecord(): Record<string, Object> | null {
    if (this.data === null || typeof this.data !== 'object' || Array.isArray(this.data)) {
      return null;
    }
    return this.data as Record<string, Object>;
  }

  /**
   * Returns `data` as a string (preserving plain string values or JSON-stringifying structured values).
   */
  public dataAsString(): string {
    if (this.data === null) {
      return '';
    }
    if (typeof this.data === 'string') {
      return this.data;
    }
    return JSON.stringify(this.data);
  }

  public toString(): string {
    return `EventNotification(id=[redacted], type=[redacted], timestamp=${this.timestamp}, data=[redacted])`;
  }
}
