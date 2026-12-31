import { AgentRouting } from './AgentRouting';
import { Header } from './Header';
import { MessageSetting } from './MessageSetting';

export interface MessageInit {
  header: Header;
  messageId: string;
  messageSeq: number;
  timestamp: number;
  channelId: string;
  channelType: number;
  fromUid: string;
  payload: Record<string, Object> | string;
  clientMsgNo?: string;
  setting?: MessageSetting;
  topic?: string;
  streamNo?: string;
  streamId?: string;
  streamFlag?: number;
  expire?: number;
  agentRouting?: AgentRouting;
}

/**
 * Message received from the WuKongIM server via JSON-RPC `recv` notification.
 */
export class Message {
  public readonly header: Header;
  /** 63-bit Snowflake message ID preserved as decimal string */
  public readonly messageId: string;
  public readonly messageSeq: number;
  public readonly timestamp: number;
  public readonly channelId: string;
  public readonly channelType: number;
  public readonly fromUid: string;
  /** Decoded JSON object payload, or raw UTF-8 string when payload is not a JSON object */
  public readonly payload: Record<string, Object> | string;
  public readonly clientMsgNo?: string;
  public readonly setting?: MessageSetting;
  public readonly topic?: string;
  public readonly streamNo?: string;
  public readonly streamId?: string;
  public readonly streamFlag?: number;
  public readonly expire?: number;
  public readonly agentRouting?: AgentRouting;

  constructor(init: MessageInit) {
    this.header = init.header;
    this.messageId = init.messageId;
    this.messageSeq = init.messageSeq;
    this.timestamp = init.timestamp;
    this.channelId = init.channelId;
    this.channelType = init.channelType;
    this.fromUid = init.fromUid;
    this.payload = init.payload;
    this.clientMsgNo = init.clientMsgNo;
    this.setting = init.setting;
    this.topic = init.topic;
    this.streamNo = init.streamNo;
    this.streamId = init.streamId;
    this.streamFlag = init.streamFlag;
    this.expire = init.expire;
    this.agentRouting = init.agentRouting;
  }

  /**
   * Returns payload as a `Record<string, Object>` when it decoded to a JSON object, or `null` otherwise.
   */
  public payloadAsRecord(): Record<string, Object> | null {
    if (typeof this.payload === 'string') {
      return null;
    }
    return this.payload;
  }

  /**
   * Returns payload serialized as a string (or the original string if non-object).
   */
  public payloadAsString(): string {
    if (typeof this.payload === 'string') {
      return this.payload;
    }
    return JSON.stringify(this.payload);
  }

  public toString(): string {
    return `Message(messageId=[redacted], messageSeq=${this.messageSeq}, channelId=[redacted], channelType=${this.channelType}, fromUid=[redacted], payload=[redacted])`;
  }
}
