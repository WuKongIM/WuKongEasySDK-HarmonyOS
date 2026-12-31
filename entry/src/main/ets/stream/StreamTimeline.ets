import { EventNotification, Message } from '@wukongim/easysdk';

const MAX_ROWS: number = 40;
const MAX_TEXT_CHARS: number = 16384;
const MAX_SEEN_IDS: number = 2048;

/**
 * Minimal UTF-8 / Base64 codec contract needed by StreamTimeline without depending on SDK internals.
 */
export interface StreamCodec {
  utf8Encode(text: string): Uint8Array;
  utf8Decode(bytes: Uint8Array): string;
  base64Decode(base64: string): Uint8Array;
}

/**
 * Strongly-typed lifecycle state for a projected streaming bubble.
 */
export enum StreamStatus {
  GENERATING = 'generating',
  SENT = 'sent',
  COMPLETED = 'completed',
  CANCELLED = 'cancelled',
  FAILED = 'failed',
  GAP_WAITING_SNAPSHOT = 'gap',
  LIMIT_EXCEEDED = 'limit_exceeded'
}

export function streamStatusLabel(status: StreamStatus): string {
  switch (status) {
    case StreamStatus.SENT:
      return '已发送';
    case StreamStatus.COMPLETED:
      return '完成';
    case StreamStatus.CANCELLED:
      return '已取消';
    case StreamStatus.FAILED:
      return '失败';
    case StreamStatus.GAP_WAITING_SNAPSHOT:
      return '增量中断，等待快照';
    case StreamStatus.LIMIT_EXCEEDED:
      return '回复超出演示上限';
    case StreamStatus.GENERATING:
    default:
      return '生成中';
  }
}

const STREAM_EVENT_TYPES: Set<string> = new Set<string>([
  'stream.open',
  'stream.delta',
  'stream.snapshot',
  'stream.close',
  'stream.cancel',
  'stream.error',
  'stream.finish'
]);

const SNAPSHOT_EVENT_TYPES: Set<string> = new Set<string>([
  'stream.snapshot',
  'stream.close',
  'stream.cancel',
  'stream.error',
  'stream.finish'
]);

export class StreamRow {
  public readonly key: string;
  public sequence: number;
  public readonly user: boolean;
  public text: string;
  public statusCode: StreamStatus;
  public finished: boolean;
  public readonly seenIds: Array<string>;
  public readonly seenSet: Set<string>;

  constructor(key: string, sequence: number, user: boolean) {
    this.key = key;
    this.sequence = sequence;
    this.user = user;
    this.text = '';
    this.statusCode = StreamStatus.GENERATING;
    this.finished = false;
    this.seenIds = [];
    this.seenSet = new Set<string>();
  }

  /** Localized UI display label derived from `statusCode`. */
  public get status(): string {
    return streamStatusLabel(this.statusCode);
  }

  public isTerminalCancelOrError(): boolean {
    return this.statusCode === StreamStatus.CANCELLED || this.statusCode === StreamStatus.FAILED;
  }

  public markSeen(eventId: string): boolean {
    if (this.seenSet.has(eventId)) {
      return false;
    }
    this.seenSet.add(eventId);
    this.seenIds.push(eventId);
    if (this.seenIds.length > MAX_SEEN_IDS) {
      const oldest = this.seenIds.shift();
      if (oldest !== undefined) {
        this.seenSet.delete(oldest);
      }
    }
    return true;
  }
}

function hasRecordKey(rec: Record<string, Object>, key: string): boolean {
  const keys = Object.keys(rec);
  for (let i = 0; i < keys.length; i++) {
    if (keys[i] === key) {
      return true;
    }
  }
  return false;
}

function isRecord(value: Object | null | undefined): boolean {
  return value !== null && value !== undefined && typeof value === 'object' && !Array.isArray(value);
}

function getString(rec: Record<string, Object>, key: string): string {
  if (!hasRecordKey(rec, key)) {
    return '';
  }
  const value = rec[key];
  return typeof value === 'string' ? value : '';
}

function getNumber(rec: Record<string, Object>, key: string): number {
  if (!hasRecordKey(rec, key)) {
    return 0;
  }
  const value = rec[key];
  if (typeof value === 'number' && Number.isFinite(value)) {
    return value;
  }
  if (typeof value === 'string' && value.length > 0) {
    const num = Number(value);
    return Number.isFinite(num) ? num : 0;
  }
  return 0;
}

function getBoolean(rec: Record<string, Object>, key: string): boolean {
  if (!hasRecordKey(rec, key)) {
    return false;
  }
  const value = rec[key];
  return typeof value === 'boolean' ? value : false;
}

function getRecord(rec: Record<string, Object>, key: string): Record<string, Object> | null {
  if (!hasRecordKey(rec, key)) {
    return null;
  }
  const value = rec[key];
  return isRecord(value) ? (value as Record<string, Object>) : null;
}

function isValidUtf8Bytes(bytes: Uint8Array): boolean {
  let i = 0;
  while (i < bytes.length) {
    const b0 = bytes[i];
    if (b0 <= 0x7F) {
      i += 1;
    } else if (b0 >= 0xC2 && b0 <= 0xDF) {
      if (i + 1 >= bytes.length || (bytes[i + 1] & 0xC0) !== 0x80) {
        return false;
      }
      i += 2;
    } else if (b0 >= 0xE0 && b0 <= 0xEF) {
      if (i + 2 >= bytes.length) {
        return false;
      }
      const b1 = bytes[i + 1];
      const b2 = bytes[i + 2];
      if ((b1 & 0xC0) !== 0x80 || (b2 & 0xC0) !== 0x80) {
        return false;
      }
      if ((b0 === 0xE0 && b1 < 0xA0) || (b0 === 0xED && b1 >= 0xA0)) {
        return false;
      }
      i += 3;
    } else if (b0 >= 0xF0 && b0 <= 0xF4) {
      if (i + 3 >= bytes.length) {
        return false;
      }
      const b1 = bytes[i + 1];
      const b2 = bytes[i + 2];
      const b3 = bytes[i + 3];
      if ((b1 & 0xC0) !== 0x80 || (b2 & 0xC0) !== 0x80 || (b3 & 0xC0) !== 0x80) {
        return false;
      }
      if ((b0 === 0xF0 && b1 < 0x90) || (b0 === 0xF4 && b1 >= 0x90)) {
        return false;
      }
      i += 4;
    } else {
      return false;
    }
  }
  return true;
}

/**
 * Bounded chat timeline projection shared by live SDK events (`onMessage` / `onCustomEvent`)
 * and full history snapshot recovery (`/channel/messagesync` with `event_summary_mode: "full"`).
 */
export class StreamTimeline {
  private readonly channelId: string;
  private readonly channelType: number;
  private readonly codec: StreamCodec;
  private readonly entries: Map<string, StreamRow> = new Map<string, StreamRow>();

  constructor(channelId: string, codec: StreamCodec, channelType: number = 2) {
    this.channelId = channelId;
    this.codec = codec;
    this.channelType = channelType;
  }

  public getRows(): Array<StreamRow> {
    const list = Array.from(this.entries.values());
    list.sort((a: StreamRow, b: StreamRow) => {
      const seqA = a.sequence > 0 ? a.sequence : Number.MAX_SAFE_INTEGER;
      const seqB = b.sequence > 0 ? b.sequence : Number.MAX_SAFE_INTEGER;
      return seqA - seqB;
    });
    return list;
  }

  public clear(): void {
    this.entries.clear();
  }

  public receive(message: Message): void {
    if (
      message.channelId !== this.channelId ||
      message.channelType !== this.channelType ||
      message.clientMsgNo === undefined ||
      message.clientMsgNo.length === 0
    ) {
      return;
    }
    const isStream = message.setting !== undefined && message.setting.stream;
    const row = this.ensureRow(message.clientMsgNo, message.messageSeq, !isStream);
    if (row.user) {
      row.text = this.extractPayloadText(message.payload);
      row.statusCode = StreamStatus.SENT;
      row.finished = true;
      this.boundText(row);
    }
  }

  public applyEvent(event: EventNotification): void {
    if (!STREAM_EVENT_TYPES.has(event.type)) {
      return;
    }
    const data = event.dataAsRecord();
    if (data === null) {
      return;
    }
    if (getString(data, 'channel_id') !== this.channelId || getNumber(data, 'channel_type') !== this.channelType) {
      return;
    }
    const eventKey = getString(data, 'event_key');
    if (eventKey !== 'main' && event.type !== 'stream.finish') {
      return;
    }
    const key = getString(data, 'client_msg_no');
    if (key.length === 0 || event.id.length === 0) {
      return;
    }

    const row = this.ensureRow(key, getNumber(data, 'message_seq'), false);
    if (!row.markSeen(event.id)) {
      return;
    }
    // Terminal cancelled/failed/completed rows cannot be reopened or overwritten by late events.
    if (row.finished) {
      return;
    }

    const payload = getRecord(data, 'payload');

    if (event.type === 'stream.delta' && payload !== null) {
      const hasOffset = hasRecordKey(data, 'text_offset');
      if (!hasOffset && row.statusCode === StreamStatus.GAP_WAITING_SNAPSHOT) {
        // Do not append blindly across an active gap; wait for an authoritative snapshot/finish.
        return;
      }
      const deltaStr = getString(payload, 'delta');
      const deltaBytes = this.codec.utf8Encode(deltaStr);
      const currentBytes = this.codec.utf8Encode(row.text);
      const offset = hasOffset ? getNumber(data, 'text_offset') : currentBytes.byteLength;

      if (offset < 0 || offset > currentBytes.byteLength) {
        row.statusCode = StreamStatus.GAP_WAITING_SNAPSHOT;
      } else if (offset + deltaBytes.byteLength > currentBytes.byteLength) {
        const start = currentBytes.byteLength - offset;
        const appendSlice = deltaBytes.slice(start);
        if (!isValidUtf8Bytes(appendSlice)) {
          row.statusCode = StreamStatus.GAP_WAITING_SNAPSHOT;
        } else {
          try {
            row.text += this.codec.utf8Decode(appendSlice);
          } catch (_err) {
            row.statusCode = StreamStatus.GAP_WAITING_SNAPSHOT;
          }
        }
      }
    }

    if (SNAPSHOT_EVENT_TYPES.has(event.type) && payload !== null && !row.isTerminalCancelOrError()) {
      const snapshot = getRecord(payload, 'snapshot') ?? payload;
      if (getString(snapshot, 'kind') === 'text' && hasRecordKey(snapshot, 'text')) {
        row.text = getString(snapshot, 'text');
        if (event.type === 'stream.snapshot' && row.statusCode === StreamStatus.GAP_WAITING_SNAPSHOT) {
          row.statusCode = StreamStatus.GENERATING;
        }
      }
    }

    if (event.type === 'stream.cancel') {
      row.statusCode = StreamStatus.CANCELLED;
      row.finished = true;
    } else if (event.type === 'stream.error') {
      row.statusCode = StreamStatus.FAILED;
      row.finished = true;
    } else if (event.type === 'stream.close' || event.type === 'stream.finish') {
      if (!row.isTerminalCancelOrError()) {
        row.statusCode = StreamStatus.COMPLETED;
      }
      row.finished = true;
    }

    this.boundText(row);
  }

  /**
   * Hydrates the timeline from one authoritative `/channel/messagesync` (`event_summary_mode: "full"`) response.
   */
  public restore(history: Record<string, Object>): void {
    this.entries.clear();
    if (!hasRecordKey(history, 'messages')) {
      return;
    }
    const rawMessages = history['messages'];
    if (!Array.isArray(rawMessages)) {
      return;
    }
    const messages = rawMessages as Array<Object>;
    for (let i = 0; i < messages.length; i++) {
      const rawMsg = messages[i];
      if (!isRecord(rawMsg)) {
        continue;
      }
      const msg = rawMsg as Record<string, Object>;
      const key = getString(msg, 'client_msg_no');
      if (key.length === 0) {
        continue;
      }
      const settingBits = getNumber(msg, 'setting');
      const isStream = (settingBits & 2) !== 0;
      const row = this.ensureRow(key, getNumber(msg, 'message_seq'), !isStream);

      if (!isStream) {
        const rawPayload = hasRecordKey(msg, 'payload') ? (msg['payload'] as Object) : '';
        row.text = this.extractPayloadText(rawPayload);
        row.statusCode = StreamStatus.SENT;
        row.finished = true;
        this.boundText(row);
        continue;
      }

      const meta = getRecord(msg, 'event_meta');
      const mainLane = this.findMainLane(meta);
      if (mainLane !== null) {
        const snapshot = getRecord(mainLane, 'snapshot');
        if (snapshot !== null && getString(snapshot, 'kind') === 'text') {
          row.text = getString(snapshot, 'text');
        }
      }

      const laneStatus = mainLane !== null ? getString(mainLane, 'status') : '';
      const completed = meta !== null && getBoolean(meta, 'completed');
      if (laneStatus === 'cancelled') {
        row.statusCode = StreamStatus.CANCELLED;
      } else if (laneStatus === 'error') {
        row.statusCode = StreamStatus.FAILED;
      } else if (completed || laneStatus === 'closed') {
        row.statusCode = StreamStatus.COMPLETED;
      } else {
        row.statusCode = StreamStatus.GENERATING;
      }
      row.finished = row.statusCode !== StreamStatus.GENERATING;
      this.boundText(row);
    }
  }

  private ensureRow(key: string, sequence: number, user: boolean): StreamRow {
    let row = this.entries.get(key);
    if (row === undefined) {
      row = new StreamRow(key, sequence, user);
      this.entries.set(key, row);
    } else if (sequence > 0) {
      row.sequence = sequence;
    }
    while (this.entries.size > MAX_ROWS) {
      const ordered = this.getRows();
      if (ordered.length === 0) {
        break;
      }
      this.entries.delete(ordered[0].key);
    }
    return row;
  }

  private boundText(row: StreamRow): void {
    if (row.text.length > MAX_TEXT_CHARS) {
      let truncated = row.text.substring(0, MAX_TEXT_CHARS);
      const lastCode = truncated.charCodeAt(truncated.length - 1);
      if (lastCode >= 0xD800 && lastCode <= 0xDBFF) {
        truncated = truncated.substring(0, truncated.length - 1);
      }
      row.text = truncated;
      row.statusCode = StreamStatus.LIMIT_EXCEEDED;
      row.finished = true;
    }
  }

  private findMainLane(meta: Record<string, Object> | null): Record<string, Object> | null {
    if (meta === null || !hasRecordKey(meta, 'events')) {
      return null;
    }
    const rawEvents = meta['events'];
    if (!Array.isArray(rawEvents)) {
      return null;
    }
    const events = rawEvents as Array<Object>;
    for (let i = 0; i < events.length; i++) {
      const item = events[i];
      if (isRecord(item)) {
        const lane = item as Record<string, Object>;
        if (getString(lane, 'event_key') === 'main') {
          return lane;
        }
      }
    }
    return null;
  }

  private extractPayloadText(rawPayload: Object): string {
    if (isRecord(rawPayload)) {
      return getString(rawPayload as Record<string, Object>, 'content').substring(0, MAX_TEXT_CHARS);
    }
    if (typeof rawPayload !== 'string') {
      return '';
    }
    const text = rawPayload;
    const direct = this.tryParseRecord(text);
    if (direct !== null) {
      return getString(direct, 'content').substring(0, MAX_TEXT_CHARS);
    }
    try {
      const decoded = this.codec.utf8Decode(this.codec.base64Decode(text));
      const parsed = this.tryParseRecord(decoded);
      if (parsed !== null) {
        return getString(parsed, 'content').substring(0, MAX_TEXT_CHARS);
      }
    } catch (_err) {
      // Not Base64; return raw text below.
    }
    return text.substring(0, MAX_TEXT_CHARS);
  }

  private tryParseRecord(raw: string): Record<string, Object> | null {
    try {
      const parsed = JSON.parse(raw) as Object | null;
      return isRecord(parsed) ? (parsed as Record<string, Object>) : null;
    } catch (_err) {
      return null;
    }
  }
}
