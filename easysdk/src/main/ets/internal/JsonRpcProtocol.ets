import { WuKongReasonCode } from '../enums/WuKongReasonCode';
import {
  WuKongConfigurationError,
  WuKongInvalidChannelError,
  WuKongProtocolError
} from '../errors/WuKongError';
import { AgentRouting, AgentRoutingOptions } from '../models/AgentRouting';
import { ConnectResult, ConnectResultInit } from '../models/ConnectResult';
import { DisconnectInfo, DisconnectInfoInit } from '../models/DisconnectInfo';
import { EventDataValue, EventNotification, EventNotificationInit } from '../models/EventNotification';
import { Header, HeaderOptions } from '../models/Header';
import { Message, MessageInit } from '../models/Message';
import { MessagePayload, WKPayloadInput } from '../models/MessagePayload';
import { MessageSetting, MessageSettingOptions } from '../models/MessageSetting';
import { SendOptions } from '../models/SendOptions';
import { SendResult, SendResultInit } from '../models/SendResult';
import { WuKongConfig } from '../WuKongConfig';
import { ICodecAdapter } from './platform/PlatformAdapter';

export const JSON_RPC_VERSION: string = '2.0';

export type IncomingEnvelopeKind = 'response' | 'notification' | 'unknown';

export interface ParsedRpcError {
  code: number;
  message: string;
}

export interface ParsedEnvelope {
  kind: IncomingEnvelopeKind;
  id?: string;
  method?: string;
  hasResult: boolean;
  result?: Object | null;
  error?: ParsedRpcError;
  params?: Record<string, Object>;
}

export function hasKey(record: Record<string, Object>, key: string): boolean {
  const keys = Object.keys(record);
  for (let i = 0; i < keys.length; i++) {
    if (keys[i] === key) {
      return true;
    }
  }
  return false;
}

export function isRecordObject(value: Object | null | undefined): boolean {
  return value !== null && value !== undefined && typeof value === 'object' && !Array.isArray(value);
}

function getField(record: Record<string, Object>, primary: string, fallback?: string): Object | null | undefined {
  if (hasKey(record, primary)) {
    return record[primary];
  }
  if (fallback !== undefined && hasKey(record, fallback)) {
    return record[fallback];
  }
  return undefined;
}

function readString(record: Record<string, Object>, primary: string, fallback?: string): string | undefined {
  const value = getField(record, primary, fallback);
  if (typeof value === 'string') {
    return value;
  }
  return undefined;
}

function readIdString(record: Record<string, Object>, primary: string, fallback?: string): string | undefined {
  const value = getField(record, primary, fallback);
  if (typeof value === 'string') {
    return value;
  }
  if (typeof value === 'number' && Number.isFinite(value)) {
    return `${value}`;
  }
  return undefined;
}

function readNumber(record: Record<string, Object>, primary: string, fallback?: string): number | undefined {
  const value = getField(record, primary, fallback);
  if (typeof value === 'number' && Number.isFinite(value)) {
    return value;
  }
  if (typeof value === 'string' && value.trim().length > 0) {
    const parsed = Number(value);
    if (Number.isFinite(parsed)) {
      return parsed;
    }
  }
  return undefined;
}

function readBoolean(record: Record<string, Object>, primary: string, fallback?: string): boolean | undefined {
  const value = getField(record, primary, fallback);
  if (typeof value === 'boolean') {
    return value;
  }
  return undefined;
}

function readRecord(
  record: Record<string, Object>,
  primary: string,
  fallback?: string
): Record<string, Object> | undefined {
  const value = getField(record, primary, fallback);
  if (isRecordObject(value)) {
    return value as Record<string, Object>;
  }
  return undefined;
}

function readStringArray(
  record: Record<string, Object>,
  primary: string,
  fallback?: string
): Array<string> | undefined {
  const value = getField(record, primary, fallback);
  if (!Array.isArray(value)) {
    return undefined;
  }
  const arr = value as Array<Object>;
  const out: Array<string> = [];
  for (let i = 0; i < arr.length; i++) {
    const item = arr[i];
    if (typeof item === 'string') {
      out.push(item);
    }
  }
  return out;
}

function parseJsonRaw(text: string): Object | null {
  return JSON.parse(text) as Object | null;
}

function parseJsonObject(text: string): Record<string, Object> | null {
  try {
    const parsed = parseJsonRaw(text);
    if (isRecordObject(parsed)) {
      return parsed as Record<string, Object>;
    }
    return null;
  } catch (_err) {
    return null;
  }
}

function toEventDataValue(value: Object | null | undefined): EventDataValue {
  if (value === null || value === undefined) {
    return null;
  }
  if (typeof value === 'string' || typeof value === 'number' || typeof value === 'boolean') {
    return value;
  }
  if (Array.isArray(value)) {
    return value as Array<Object>;
  }
  if (typeof value === 'object') {
    return value as Record<string, Object>;
  }
  return null;
}

/**
 * JSON-RPC 2.0 wire encoder and decoder aligned with WuKongIM `pkg/protocol/jsonrpc`.
 */
export class JsonRpcProtocol {
  private readonly codec: ICodecAdapter;

  constructor(codec: ICodecAdapter) {
    this.codec = codec;
  }

  /** Serializes a JSON-RPC 2.0 request envelope with a caller-assigned request ID. */
  public buildRequest(method: string, params: Record<string, Object>, id: string): string {
    const request: Record<string, Object> = {};
    request['jsonrpc'] = JSON_RPC_VERSION;
    request['method'] = method;
    request['params'] = params;
    request['id'] = id;
    return JSON.stringify(request);
  }

  /** Serializes a JSON-RPC 2.0 notification envelope without an `id` field. */
  public buildNotification(method: string, params: Record<string, Object>): string {
    const notification: Record<string, Object> = {};
    notification['jsonrpc'] = JSON_RPC_VERSION;
    notification['method'] = method;
    notification['params'] = params;
    return JSON.stringify(notification);
  }

  /** Builds camelCase `connect` RPC parameters from validated SDK configuration. */
  public buildConnectParams(config: WuKongConfig, clientTimestampMs: number): Record<string, Object> {
    const params: Record<string, Object> = {};
    params['uid'] = config.uid;
    params['token'] = config.token;
    params['deviceId'] = config.deviceId;
    params['deviceFlag'] = config.deviceFlag;
    params['clientTimestamp'] = clientTimestampMs;
    return params;
  }

  /** Validates channel, stream constraints, and Base64-encodes UTF-8 JSON payload for `send`. */
  public buildSendParams(
    channelId: string,
    channelType: number,
    payload: WKPayloadInput,
    options?: SendOptions
  ): Record<string, Object> {
    if (channelId.trim().length === 0) {
      throw new WuKongInvalidChannelError('Channel ID cannot be empty');
    }
    if (!Number.isInteger(channelType) || channelType <= 0 || channelType > 255) {
      throw new WuKongInvalidChannelError('Channel type must be an integer between 1 and 255');
    }

    const opts = options !== undefined ? options : new SendOptions();
    if (opts.clientMsgNo !== undefined && opts.clientMsgNo.trim().length === 0) {
      throw new WuKongConfigurationError('clientMsgNo cannot be blank');
    }
    if (opts.setting !== undefined && opts.setting.stream) {
      if (opts.header.noPersist || opts.header.syncOnce) {
        throw new WuKongConfigurationError('Stream base message cannot use noPersist or syncOnce');
      }
    }

    const payloadJson = this.serializePayloadToJson(payload);
    const encodedPayload = this.codec.base64Encode(this.codec.utf8Encode(payloadJson));
    const clientMsgNo = opts.clientMsgNo !== undefined ? opts.clientMsgNo : this.codec.randomUUID();

    const params: Record<string, Object> = {};
    params['clientMsgNo'] = clientMsgNo;
    params['channelId'] = channelId;
    params['channelType'] = channelType;
    params['payload'] = encodedPayload;
    params['header'] = opts.header.toRecord();

    if (opts.setting !== undefined) {
      params['setting'] = opts.setting.toRecord();
    }
    if (opts.topic !== undefined && opts.topic.length > 0) {
      params['topic'] = opts.topic;
    }
    if (opts.streamNo !== undefined && opts.streamNo.length > 0) {
      params['streamNo'] = opts.streamNo;
    }
    if (opts.expire !== undefined && opts.expire > 0) {
      params['expire'] = opts.expire;
    }
    if (opts.agentRouting !== undefined) {
      params['agentRouting'] = opts.agentRouting.toRecord();
    }

    return params;
  }

  /** Builds `recvack` notification parameters for an incoming message. */
  public buildRecvAckParams(header: Header, messageId: string, messageSeq: number): Record<string, Object> {
    const params: Record<string, Object> = {};
    params['header'] = header.toRecord();
    params['messageId'] = messageId;
    params['messageSeq'] = messageSeq;
    return params;
  }

  /** Parses and validates an incoming JSON-RPC 2.0 response or notification envelope. */
  public parseEnvelope(rawFrame: string): ParsedEnvelope {
    let parsed: Object | null;
    try {
      parsed = parseJsonRaw(rawFrame);
    } catch (_err) {
      throw new WuKongProtocolError('Invalid JSON frame');
    }

    if (!isRecordObject(parsed)) {
      throw new WuKongProtocolError('Expected JSON-RPC object');
    }
    const envelope = parsed as Record<string, Object>;

    if (hasKey(envelope, 'jsonrpc')) {
      const version = readString(envelope, 'jsonrpc');
      if (version !== JSON_RPC_VERSION) {
        throw new WuKongProtocolError('Unsupported JSON-RPC version');
      }
    }

    const hasId = hasKey(envelope, 'id');
    const hasMethod = hasKey(envelope, 'method');
    const id = readIdString(envelope, 'id');
    const method = readString(envelope, 'method');

    if (hasId && !hasMethod) {
      if (id === undefined || id.length === 0) {
        throw new WuKongProtocolError('Response id must be a non-empty string');
      }
      const hasResultKey = hasKey(envelope, 'result');
      const hasErrorKey = hasKey(envelope, 'error');
      if (!hasResultKey && !hasErrorKey) {
        throw new WuKongProtocolError('Response must contain either result or error');
      }
      if (hasResultKey && hasErrorKey) {
        throw new WuKongProtocolError('Response cannot contain both result and error');
      }
      let rpcError: ParsedRpcError | undefined = undefined;
      if (hasErrorKey) {
        const errorRecord = readRecord(envelope, 'error');
        if (errorRecord === undefined) {
          throw new WuKongProtocolError('Response error must be an object');
        }
        const code = readNumber(errorRecord, 'code');
        if (code === undefined) {
          throw new WuKongProtocolError('Response error is missing numeric code');
        }
        const message = readString(errorRecord, 'message') ?? 'Server error';
        rpcError = { code: code, message: message };
      }
      const respEnv: ParsedEnvelope = {
        kind: 'response',
        id: id,
        hasResult: hasResultKey,
        result: hasResultKey ? (envelope['result'] as Object | null) : undefined,
        error: rpcError
      };
      return respEnv;
    }

    if (hasMethod && !hasId) {
      if (method === undefined || method.length === 0) {
        throw new WuKongProtocolError('Notification method must be a non-empty string');
      }
      const notifEnv: ParsedEnvelope = {
        kind: 'notification',
        method: method,
        hasResult: false,
        params: readRecord(envelope, 'params')
      };
      return notifEnv;
    }

    const unknownEnv: ParsedEnvelope = {
      kind: 'unknown',
      hasResult: false
    };
    return unknownEnv;
  }

  /** Decodes a `connect` RPC result accepting both camelCase and snake_case wire metadata. */
  public decodeConnectResult(resultObj: Object | null | undefined): ConnectResult {
    if (!isRecordObject(resultObj)) {
      throw new WuKongProtocolError('Connect result must be an object');
    }
    const rec = resultObj as Record<string, Object>;
    const reasonCode = readNumber(rec, 'reasonCode', 'reason_code');
    const init: ConnectResultInit = {
      serverKey: readString(rec, 'serverKey', 'server_key') ?? '',
      salt: readString(rec, 'salt') ?? '',
      timeDiff: readNumber(rec, 'timeDiff', 'time_diff') ?? 0,
      reasonCode: reasonCode !== undefined ? reasonCode : WuKongReasonCode.SUCCESS,
      serverVersion: readNumber(rec, 'serverVersion', 'server_version') ?? 0,
      nodeId: readNumber(rec, 'nodeId', 'node_id') ?? 0,
      header: this.decodeOptionalHeader(readRecord(rec, 'header', 'Header'))
    };
    return new ConnectResult(init);
  }

  /** Decodes a `send` RPC result preserving 63-bit Snowflake `messageId` as a decimal string. */
  public decodeSendResult(resultObj: Object | null | undefined): SendResult {
    if (!isRecordObject(resultObj)) {
      throw new WuKongProtocolError('Send result must be an object');
    }
    const rec = resultObj as Record<string, Object>;
    const messageId = readIdString(rec, 'messageId', 'message_id') ?? '';
    const messageSeq = readNumber(rec, 'messageSeq', 'message_seq') ?? 0;
    const reasonCode = readNumber(rec, 'reasonCode', 'reason_code');
    const init: SendResultInit = {
      messageId: messageId,
      messageSeq: messageSeq,
      reasonCode: reasonCode !== undefined ? reasonCode : WuKongReasonCode.SUCCESS,
      header: this.decodeOptionalHeader(readRecord(rec, 'header', 'Header'))
    };
    return new SendResult(init);
  }

  /** Decodes a `recv` notification without mutating business payload keys. */
  public decodeRecvMessage(params: Record<string, Object> | undefined): Message {
    if (params === undefined) {
      throw new WuKongProtocolError('Missing recv notification params');
    }
    const messageId = readIdString(params, 'messageId', 'message_id');
    const channelId = readString(params, 'channelId', 'channel_id');
    const channelType = readNumber(params, 'channelType', 'channel_type');
    if (messageId === undefined || messageId.length === 0 || channelId === undefined || channelId.length === 0) {
      throw new WuKongProtocolError('Missing message identity in recv notification');
    }
    if (channelType === undefined) {
      throw new WuKongProtocolError('Missing channelType in recv notification');
    }

    const headerRec = readRecord(params, 'header', 'Header');
    const header = headerRec !== undefined ? this.decodeHeader(headerRec) : Header.empty();
    const settingRec = readRecord(params, 'setting');
    const setting = settingRec !== undefined ? this.decodeMessageSetting(settingRec) : undefined;
    const routingRec = readRecord(params, 'agentRouting', 'agent_routing');
    const agentRouting = routingRec !== undefined ? this.decodeAgentRouting(routingRec) : undefined;

    const rawPayload = getField(params, 'payload', 'Payload');
    const payload = this.decodePayload(rawPayload);

    const init: MessageInit = {
      header: header,
      messageId: messageId,
      messageSeq: readNumber(params, 'messageSeq', 'message_seq') ?? 0,
      timestamp: readNumber(params, 'timestamp', 'Timestamp') ?? 0,
      channelId: channelId,
      channelType: channelType,
      fromUid: readString(params, 'fromUid', 'from_uid') ?? '',
      payload: payload,
      clientMsgNo: readString(params, 'clientMsgNo', 'client_msg_no'),
      setting: setting,
      topic: readString(params, 'topic', 'Topic'),
      streamNo: readString(params, 'streamNo', 'stream_no'),
      streamId: readIdString(params, 'streamId', 'stream_id'),
      streamFlag: readNumber(params, 'streamFlag', 'stream_flag'),
      expire: readNumber(params, 'expire'),
      agentRouting: agentRouting
    };
    return new Message(init);
  }

  /** Validates and decodes an online `event` notification, unwrapping JSON-string `data` once. */
  public decodeEventNotification(params: Record<string, Object> | undefined): EventNotification {
    if (params === undefined) {
      throw new WuKongProtocolError('Invalid event notification: missing params');
    }
    const id = readString(params, 'id');
    const type = readString(params, 'type');
    const timestamp = readNumber(params, 'timestamp');
    if (
      id === undefined ||
      id.trim().length === 0 ||
      type === undefined ||
      type.trim().length === 0 ||
      timestamp === undefined ||
      !Number.isFinite(timestamp) ||
      !hasKey(params, 'data')
    ) {
      throw new WuKongProtocolError('Invalid event notification: missing required fields');
    }

    const rawData = params['data'] as Object | null;
    let decodedData: EventDataValue = toEventDataValue(rawData);
    if (typeof rawData === 'string') {
      try {
        const parsed = parseJsonRaw(rawData);
        decodedData = toEventDataValue(parsed);
      } catch (_err) {
        decodedData = rawData;
      }
    }

    const headerRec = readRecord(params, 'header', 'Header');
    const init: EventNotificationInit = {
      id: id,
      type: type,
      timestamp: timestamp,
      data: decodedData,
      header: this.decodeOptionalHeader(headerRec)
    };
    return new EventNotification(init);
  }

  public decodeDisconnectNotification(params: Record<string, Object> | undefined): DisconnectInfo {
    const reasonCode = params !== undefined ? readNumber(params, 'reasonCode', 'reason_code') : undefined;
    const reason =
      params !== undefined ? (readString(params, 'reason') ?? 'Server initiated disconnect') : 'Server initiated disconnect';
    const init: DisconnectInfoInit = {
      code: reasonCode !== undefined ? reasonCode : 1000,
      reason: reason,
      isManual: false,
      reasonCode: reasonCode
    };
    return new DisconnectInfo(init);
  }

  public utf8ByteLength(text: string): number {
    return this.codec.utf8Encode(text).byteLength;
  }

  private serializePayloadToJson(payload: WKPayloadInput): string {
    if (payload instanceof MessagePayload) {
      return payload.toJsonString();
    }
    if (typeof payload === 'string') {
      const trimmed = payload.trim();
      if (trimmed.length === 0) {
        throw new WuKongConfigurationError('Payload string cannot be empty');
      }
      let parsed: Object | null;
      try {
        parsed = parseJsonRaw(trimmed);
      } catch (_err) {
        throw new WuKongConfigurationError('String payload must be valid JSON');
      }
      if (parsed === null || typeof parsed !== 'object') {
        throw new WuKongConfigurationError('Payload must be a JSON object or array');
      }
      return trimmed;
    }
    if (isRecordObject(payload)) {
      return JSON.stringify(payload);
    }
    throw new WuKongConfigurationError('Payload must be a MessagePayload, Record<string, Object>, or JSON string');
  }

  private decodePayload(rawPayload: Object | null | undefined): Record<string, Object> | string {
    if (rawPayload === null || rawPayload === undefined) {
      const empty: Record<string, Object> = {};
      return empty;
    }
    if (isRecordObject(rawPayload)) {
      return rawPayload as Record<string, Object>;
    }
    if (typeof rawPayload === 'string') {
      // Try Base64 decoding first (standard WuKongIM wire encoding for []byte payloads),
      // then fall back to raw JSON text or plain string.
      const directObj = parseJsonObject(rawPayload);
      if (directObj !== null) {
        return directObj;
      }
      try {
        const bytes = this.codec.base64Decode(rawPayload);
        const decodedText = this.codec.utf8Decode(bytes);
        const decodedObj = parseJsonObject(decodedText);
        if (decodedObj !== null) {
          return decodedObj;
        }
        return decodedText;
      } catch (_err) {
        return rawPayload;
      }
    }
    return JSON.stringify(rawPayload);
  }

  private decodeOptionalHeader(record: Record<string, Object> | undefined): Header | undefined {
    if (record === undefined) {
      return undefined;
    }
    return this.decodeHeader(record);
  }

  private decodeHeader(record: Record<string, Object>): Header {
    const opts: HeaderOptions = {
      noPersist: readBoolean(record, 'noPersist', 'no_persist') ?? false,
      redDot: readBoolean(record, 'redDot', 'red_dot') ?? false,
      syncOnce: readBoolean(record, 'syncOnce', 'sync_once') ?? false,
      dup: readBoolean(record, 'dup', 'DUP') ?? false,
      end: readBoolean(record, 'end') ?? false
    };
    return new Header(opts);
  }

  private decodeMessageSetting(record: Record<string, Object>): MessageSetting {
    const opts: MessageSettingOptions = {
      receipt: readBoolean(record, 'receipt') ?? false,
      signal: readBoolean(record, 'signal') ?? false,
      stream: readBoolean(record, 'stream') ?? false,
      topic: readBoolean(record, 'topic') ?? false
    };
    return new MessageSetting(opts);
  }

  private decodeAgentRouting(record: Record<string, Object>): AgentRouting {
    const opts: AgentRoutingOptions = {
      wakeUids: readStringArray(record, 'wakeUids', 'wake_uids'),
      wakeAll: readBoolean(record, 'wakeAll', 'wake_all') ?? false,
      traceId: readString(record, 'traceId', 'trace_id'),
      causationMsgId: readIdString(record, 'causationMsgId', 'causation_msg_id'),
      hopDepth: readNumber(record, 'hopDepth', 'hop_depth') ?? 0
    };
    return new AgentRouting(opts);
  }
}
