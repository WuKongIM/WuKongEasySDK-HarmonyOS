/**
 * Optional constructor fields for AgentRouting.
 */
export interface AgentRoutingOptions {
  wakeUids?: Array<string>;
  wakeAll?: boolean;
  traceId?: string;
  causationMsgId?: string;
  hopDepth?: number;
}

/**
 * Optional selective-wakeup and causal routing metadata for WuKongIM v3
 * `ChannelType.AGENT_GROUP (12)` and derived `ChannelType.THREAD (13)` channels.
 */
export class AgentRouting {
  public readonly wakeUids: Array<string>;
  public readonly wakeAll: boolean;
  public readonly traceId?: string;
  public readonly causationMsgId?: string;
  public readonly hopDepth: number;

  constructor(options?: AgentRoutingOptions) {
    this.wakeUids = options?.wakeUids ? options.wakeUids.slice() : [];
    this.wakeAll = options?.wakeAll === true;
    this.traceId = options?.traceId;
    this.causationMsgId = options?.causationMsgId;
    this.hopDepth = options?.hopDepth !== undefined ? options.hopDepth : 0;
  }

  public toRecord(): Record<string, Object> {
    const result: Record<string, Object> = {};
    if (this.wakeUids.length > 0) {
      result['wakeUids'] = this.wakeUids.slice();
    }
    if (this.wakeAll) {
      result['wakeAll'] = true;
    }
    if (this.traceId !== undefined && this.traceId.length > 0) {
      result['traceId'] = this.traceId;
    }
    if (this.causationMsgId !== undefined && this.causationMsgId.length > 0) {
      result['causationMsgId'] = this.causationMsgId;
    }
    if (this.hopDepth > 0) {
      result['hopDepth'] = this.hopDepth;
    }
    return result;
  }

  public toString(): string {
    return `AgentRouting(wakeCount=${this.wakeUids.length}, wakeAll=${this.wakeAll}, hopDepth=${this.hopDepth})`;
  }
}
