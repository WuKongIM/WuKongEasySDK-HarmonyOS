import { AgentRouting } from './AgentRouting';
import { Header } from './Header';
import { MessageSetting } from './MessageSetting';

/**
 * Optional fields passed to `WuKongEasySDK.send()`.
 */
export interface SendOptionsInit {
  /** Stable application identity reused when correlating stream events or reconciling retries */
  clientMsgNo?: string;
  /** Protocol header flags; defaults to `new Header()` (`redDot: true`) */
  header?: Header;
  /** Protocol message settings (e.g. `new MessageSetting({ stream: true })`) */
  setting?: MessageSetting;
  /** Optional message topic */
  topic?: string;
  /** Optional legacy stream number */
  streamNo?: string;
  /** Optional message expiration in seconds (0 means never expire) */
  expire?: number;
  /** Optional WuKongIM v3 AgentGroup selective-wakeup routing metadata */
  agentRouting?: AgentRouting;
}

/**
 * Typed SEND options. Keep `clientMsgNo` stable when reconciling a retried send
 * or correlating subsequent `/message/event` stream updates.
 */
export class SendOptions {
  public readonly clientMsgNo?: string;
  public readonly header: Header;
  public readonly setting?: MessageSetting;
  public readonly topic?: string;
  public readonly streamNo?: string;
  public readonly expire?: number;
  public readonly agentRouting?: AgentRouting;

  constructor(init?: SendOptionsInit) {
    this.clientMsgNo = init?.clientMsgNo;
    this.header = init?.header !== undefined ? init.header : new Header();
    this.setting = init?.setting;
    this.topic = init?.topic;
    this.streamNo = init?.streamNo;
    this.expire = init?.expire;
    this.agentRouting = init?.agentRouting;
  }

  public toString(): string {
    const settingStr = this.setting !== undefined ? this.setting.toString() : 'none';
    return `SendOptions(clientMsgNo=[redacted], header=${this.header.toString()}, topic=[redacted], setting=${settingStr})`;
  }
}
