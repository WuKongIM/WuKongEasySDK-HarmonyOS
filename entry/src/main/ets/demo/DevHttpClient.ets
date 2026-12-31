import { http } from '@kit.NetworkKit';
import { util } from '@kit.ArkTS';
import { StreamCodec } from '../stream/StreamTimeline';

/**
 * Target channel and message identity for appending WuKongIM stream events.
 */
export interface StreamEventTarget {
  channelId: string;
  channelType: number;
  fromUid: string;
  clientMsgNo: string;
}

/**
 * Builds a `{ snapshot: { kind: "text", text } }` payload for terminal/snapshot stream events.
 */
export function buildTextSnapshotPayload(text: string): Record<string, Object> {
  const snap: Record<string, Object> = {};
  snap['kind'] = 'text';
  snap['text'] = text;
  const payload: Record<string, Object> = {};
  payload['snapshot'] = snap;
  return payload;
}

/**
 * HarmonyOS codec helper used by Demo StreamTimeline UTF-8 byte-offset projection.
 */
export class DemoHarmonyCodec implements StreamCodec {
  private readonly base64: util.Base64Helper = new util.Base64Helper();
  private readonly encoder: util.TextEncoder = util.TextEncoder.create('utf-8');

  public utf8Encode(text: string): Uint8Array {
    return this.encoder.encodeInto(text);
  }

  public utf8Decode(bytes: Uint8Array): string {
    const decoderOptions: util.TextDecoderOptions = { ignoreBOM: true };
    const decoder = util.TextDecoder.create('utf-8', decoderOptions);
    const decodeOptions: util.DecodeToStringOptions = { stream: false };
    return decoder.decodeToString(bytes, decodeOptions);
  }

  public base64Decode(base64: string): Uint8Array {
    return this.base64.decodeSync(base64);
  }

  public randomUUID(): string {
    return util.generateRandomUUID(true);
  }
}

/**
 * Development-only helper for talking to a local WuKongIM HTTP API during interactive demos.
 * NEVER expose WuKongIM HTTP API directly to production client apps; keep it inside your trusted backend.
 */
export class DevHttpClient {
  private readonly baseUrl: string;

  constructor(baseUrl: string) {
    this.baseUrl = baseUrl.endsWith('/') ? baseUrl.substring(0, baseUrl.length - 1) : baseUrl;
  }

  public async registerToken(uid: string, token: string, deviceFlag: number = 0): Promise<void> {
    const body: Record<string, Object> = {};
    body['uid'] = uid;
    body['token'] = token;
    body['device_flag'] = deviceFlag;
    body['device_level'] = 1;
    await this.postJson('/user/token', body);
  }

  public async createGroup(channelId: string, subscribers: Array<string>): Promise<void> {
    const body: Record<string, Object> = {};
    body['channel_id'] = channelId;
    body['channel_type'] = 2;
    body['subscribers'] = subscribers;
    await this.postJson('/channel', body);
  }

  public async appendStreamEvent(
    target: StreamEventTarget,
    eventId: string,
    eventType: string,
    payload: Record<string, Object>,
    eventKey?: string
  ): Promise<void> {
    const body: Record<string, Object> = {};
    body['channel_id'] = target.channelId;
    body['channel_type'] = target.channelType;
    body['from_uid'] = target.fromUid;
    body['client_msg_no'] = target.clientMsgNo;
    body['event_id'] = eventId;
    body['event_type'] = eventType;
    body['visibility'] = 'public';
    body['payload'] = payload;
    if (eventKey !== undefined && eventKey.length > 0) {
      body['event_key'] = eventKey;
    }
    await this.postJson('/message/event', body);
  }

  public async syncChannelMessages(
    loginUid: string,
    channelId: string,
    channelType: number
  ): Promise<Record<string, Object>> {
    const body: Record<string, Object> = {};
    body['login_uid'] = loginUid;
    body['channel_id'] = channelId;
    body['channel_type'] = channelType;
    body['start_message_seq'] = 0;
    body['end_message_seq'] = 0;
    body['limit'] = 40;
    body['pull_mode'] = 1;
    body['event_summary_mode'] = 'full';
    return this.postJson('/channel/messagesync', body);
  }

  private async postJson(path: string, body: Record<string, Object>): Promise<Record<string, Object>> {
    const client = http.createHttp();
    try {
      const headers: Record<string, string> = {};
      headers['Content-Type'] = 'application/json';
      const options: http.HttpRequestOptions = {
        method: http.RequestMethod.POST,
        header: headers,
        extraData: JSON.stringify(body),
        connectTimeout: 10000,
        readTimeout: 15000,
        expectDataType: http.HttpDataType.STRING
      };
      const resp = await client.request(`${this.baseUrl}${path}`, options);
      if (resp.responseCode < 200 || resp.responseCode >= 300) {
        throw new Error(`HTTP request failed (status=${resp.responseCode})`);
      }
      const text = typeof resp.result === 'string' ? resp.result : '';
      if (text.trim().length === 0) {
        const empty: Record<string, Object> = {};
        return empty;
      }
      try {
        const parsed = JSON.parse(text) as Object | null;
        if (parsed !== null && typeof parsed === 'object' && !Array.isArray(parsed)) {
          return parsed as Record<string, Object>;
        }
      } catch (_parseErr) {
        throw new Error('Invalid JSON response from development HTTP API');
      }
      const fallback: Record<string, Object> = {};
      return fallback;
    } finally {
      client.destroy();
    }
  }
}
